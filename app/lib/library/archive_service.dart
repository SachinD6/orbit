import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../vault/vault_service.dart';

const int maxArchiveInputBytes = 512 * 1024 * 1024;
const int maxArchiveEntryCount = 10000;
const int maxArchiveTotalUncompressedBytes = 2 * 1024 * 1024 * 1024;
const int maxArchiveSingleEntryBytes = 512 * 1024 * 1024;

/// True when [name] has a ZIP extension, ignoring case.
bool isZipName(String name) => name.trim().toLowerCase().endsWith('.zip');

/// Supported archive extension for [name], or null when it is not a ZIP.
String? archiveExtensionFor(String name) => isZipName(name) ? '.zip' : null;

class ArchiveEntryInfo {
  const ArchiveEntryInfo({
    required this.path,
    required this.size,
    required this.compressedSize,
    required this.isDirectory,
  });

  final String path;
  final int size;
  final int compressedSize;
  final bool isDirectory;
}

class ArchiveExtractResult {
  const ArchiveExtractResult({
    required this.extractedFiles,
    required this.extractedFolders,
    required this.skippedEntries,
    required this.errors,
  });

  final int extractedFiles;
  final int extractedFolders;
  final int skippedEntries;
  final List<String> errors;
}

class ArchiveInput {
  const ArchiveInput({required this.nodeId, required this.name});

  final String nodeId;
  final String name;
}

/// ZIP browsing, extraction, and creation inside the encrypted vault.
/// Extracted bytes never touch the filesystem directly; they are imported
/// through [VaultService].
class ArchiveService {
  ArchiveService({
    required OrbitDatabase db,
    required VaultService vault,
    this.maxArchiveBytes = maxArchiveInputBytes,
    this.maxEntries = maxArchiveEntryCount,
    this.maxTotalUncompressedBytes = maxArchiveTotalUncompressedBytes,
    this.maxEntryBytes = maxArchiveSingleEntryBytes,
  })  : _db = db,
        _vault = vault;

  final OrbitDatabase _db;
  final VaultService _vault;
  final int maxArchiveBytes;
  final int maxEntries;
  final int maxTotalUncompressedBytes;
  final int maxEntryBytes;

  Future<List<ArchiveEntryInfo>> listEntries(
    String nodeId, {
    String? name,
  }) async {
    final bytes = await _readArchiveBytes(nodeId);
    final archive = _decodeArchive(bytes);
    _checkTotalSize(archive);
    for (final file in archive.files) {
      if (!file.isDirectory && file.size > maxEntryBytes) {
        throw FormatException(
          'Entry "${file.name}" is larger than '
          '${_formatByteLimit(maxEntryBytes)}.',
        );
      }
    }
    final entries = <ArchiveEntryInfo>[];
    for (final file in archive.files) {
      final path = _safeEntryPath(file);
      if (path == null) continue;
      entries.add(
        ArchiveEntryInfo(
          path: path,
          size: file.isDirectory ? 0 : file.size,
          compressedSize:
              file.isDirectory ? 0 : (file.rawContent?.length ?? file.size),
          isDirectory: file.isDirectory,
        ),
      );
    }
    entries.sort((a, b) {
      final byPath = a.path.toLowerCase().compareTo(b.path.toLowerCase());
      return byPath != 0 ? byPath : a.path.compareTo(b.path);
    });
    return entries;
  }

  Future<ArchiveExtractResult> extractAll(
    String nodeId, {
    required String? parentId,
    String? name,
    void Function(int done, int total)? onProgress,
  }) async {
    if (parentId != null) await _requireFolder(parentId);
    final bytes = await _readArchiveBytes(nodeId);
    final archive = _decodeArchive(bytes);
    _checkTotalSize(archive);

    final entries = [
      for (final file in archive.files)
        (
          file: file,
          rawName: file.name,
          path: _safeEntryPath(file),
        ),
    ];
    entries.sort((a, b) {
      final aPath = a.path ?? a.rawName;
      final bPath = b.path ?? b.rawName;
      final byPath = aPath.toLowerCase().compareTo(bPath.toLowerCase());
      return byPath != 0 ? byPath : aPath.compareTo(bPath);
    });

    final context = _ExtractionContext(_vault, parentId);
    var extractedFiles = 0;
    var extractedTotalBytes = 0;
    var skippedEntries = 0;
    final errors = <String>[];
    final total = entries.length;
    var done = 0;
    onProgress?.call(0, total);

    for (final entry in entries) {
      final path = entry.path;
      if (path == null) {
        skippedEntries++;
        errors.add('Skipped unsafe path: ${entry.rawName}');
      } else {
        try {
          if (entry.file.isDirectory) {
            await context.ensureFolder(_segmentsOf(path));
          } else {
            final written = await _extractFile(
              context,
              entry.file,
              path,
              remainingTotalBytes:
                  maxTotalUncompressedBytes - extractedTotalBytes,
            );
            extractedTotalBytes += written;
            extractedFiles++;
          }
        } on _TotalArchiveSizeException catch (error) {
          throw FormatException(error.message);
        } on Object catch (error) {
          skippedEntries++;
          errors.add('${entry.rawName}: ${_errorMessage(error)}');
        }
      }
      done++;
      onProgress?.call(done, total);
    }

    return ArchiveExtractResult(
      extractedFiles: extractedFiles,
      extractedFolders: context.createdFolders,
      skippedEntries: skippedEntries,
      errors: List.unmodifiable(errors),
    );
  }

  Future<int> _extractFile(
    _ExtractionContext context,
    ArchiveFile file,
    String path, {
    required int remainingTotalBytes,
  }) async {
    if (_isSymlinkEntry(file)) {
      throw const FormatException('Symbolic link entries are not supported.');
    }
    if (file.size > maxEntryBytes) {
      throw FormatException(
        'Entry is larger than ${_formatByteLimit(maxEntryBytes)}.',
      );
    }
    if (remainingTotalBytes < 0) {
      throw _TotalArchiveSizeException(
        'Archive expands to more than '
        '${_formatByteLimit(maxTotalUncompressedBytes)}.',
      );
    }
    final hitsTotalLimit = remainingTotalBytes < maxEntryBytes;
    final effectiveCap = hitsTotalLimit ? remainingTotalBytes : maxEntryBytes;
    final output = _BoundedOutputStream(
      maxBytes: effectiveCap,
      limitErrorBuilder: () => hitsTotalLimit
          ? _TotalArchiveSizeException(
              'Archive expands to more than '
              '${_formatByteLimit(maxTotalUncompressedBytes)}.',
            )
          : FormatException(
              'Entry is larger than ${_formatByteLimit(maxEntryBytes)}.',
            ),
    );
    file.writeContent(output);
    final bytes = output.getBytes();
    final segments = _segmentsOf(path);
    final folderId = await context.ensureFolder(
      segments.sublist(0, segments.length - 1),
    );
    final fileName = await context.names.allocate(folderId, segments.last);
    await _vault.importFile(folderId, fileName, bytes);
    return bytes.length;
  }

  Future<String> createZip({
    required String? parentId,
    required List<ArchiveInput> inputs,
    String zipName = 'archive.zip',
  }) async {
    if (parentId != null) await _requireFolder(parentId);
    if (inputs.isEmpty) {
      throw const FormatException('Select at least one item to compress.');
    }
    final builder = _ZipBuilder(
      db: _db,
      vault: _vault,
      maxBytes: maxArchiveBytes,
    );
    final stack = <String>{};
    for (final input in inputs) {
      final normalized = _normalizePath(input.name);
      if (normalized == null) {
        throw FormatException('Invalid archive entry name: ${input.name}');
      }
      final segments = normalized.split('/');
      final leaf = segments.removeLast();
      final parentPrefix = segments.join('/');
      await builder.addNode(
        input.nodeId,
        parentPrefix,
        leaf,
        stack,
      );
    }
    final zipBytes = ZipEncoder().encodeBytes(builder.archive);
    final targetName = _zipFileName(zipName);
    final names = _NameAllocator(_vault);
    final uniqueName = await names.allocate(parentId, targetName);
    return _vault.importFile(parentId, uniqueName, zipBytes);
  }

  Future<String> createZipFromNodes(
    List<String> nodeIds, {
    required String? parentId,
    String zipName = 'archive.zip',
  }) async {
    final inputs = <ArchiveInput>[];
    for (final id in nodeIds) {
      final row = await _db.nodeById(id);
      if (row == null || row.deletedPhysical != null) {
        throw const FormatException('A selected item no longer exists.');
      }
      inputs.add(ArchiveInput(nodeId: id, name: row.name));
    }
    return createZip(parentId: parentId, inputs: inputs, zipName: zipName);
  }

  Future<void> _requireFolder(String parentId) async {
    final row = await _db.nodeById(parentId);
    if (row == null ||
        row.deletedPhysical != null ||
        row.kind != NodeKind.folder.index) {
      throw const VaultServiceException(
        'That destination folder no longer exists.',
      );
    }
  }

  Future<Uint8List> _readArchiveBytes(String nodeId) async {
    final row = await _db.nodeById(nodeId);
    if (row == null || row.deletedPhysical != null) {
      throw const VaultServiceException('That file no longer exists.');
    }
    if (row.kind != NodeKind.fileNode.index) {
      throw const FormatException('That item is not a ZIP archive.');
    }
    final current = await _db.currentVersionWithParts(nodeId);
    if (current != null && current.version.size > maxArchiveBytes) {
      throw FormatException(
        'Archive is larger than ${_formatByteLimit(maxArchiveBytes)}.',
      );
    }
    final bytes = await _vault.readFileBytes(nodeId);
    if (bytes.length > maxArchiveBytes) {
      throw FormatException(
        'Archive is larger than ${_formatByteLimit(maxArchiveBytes)}.',
      );
    }
    return bytes;
  }

  Archive _decodeArchive(Uint8List bytes) {
    if (bytes.length > maxArchiveBytes) {
      throw FormatException(
        'Archive is larger than ${_formatByteLimit(maxArchiveBytes)}.',
      );
    }
    final decoder = ZipDecoder();
    final Archive archive;
    try {
      archive = decoder.decodeBytes(bytes, verify: true);
    } on ArchiveException {
      rethrow;
    } on Object catch (error) {
      throw ArchiveException('Not a valid ZIP archive: $error');
    }
    for (final header in decoder.directory.fileHeaders) {
      if (header.generalPurposeBitFlag & 0x1 != 0 ||
          header.compressionMethod == 99) {
        throw ArchiveException('Encrypted ZIP archives are not supported.');
      }
    }
    if (archive.files.length > maxEntries) {
      throw FormatException(
        'Archive has more than $maxEntries entries.',
      );
    }
    return archive;
  }

  void _checkTotalSize(Archive archive) {
    var total = 0;
    for (final file in archive.files) {
      if (file.isDirectory) continue;
      if (file.size < 0) {
        throw const FormatException('Archive contains an invalid entry size.');
      }
      total += file.size;
      if (total > maxTotalUncompressedBytes) {
        throw FormatException(
          'Archive expands to more than '
          '${_formatByteLimit(maxTotalUncompressedBytes)}.',
        );
      }
    }
  }
}

class _ExtractionContext {
  _ExtractionContext(this._vault, this._rootId)
      : names = _NameAllocator(_vault) {
    _folderIds[''] = _rootId;
  }

  final VaultService _vault;
  final String? _rootId;
  final Map<String, String?> _folderIds = {};
  final _NameAllocator names;
  var createdFolders = 0;

  Future<String?> ensureFolder(List<String> segments) async {
    var current = _rootId;
    var prefix = '';
    for (final segment in segments) {
      prefix = prefix.isEmpty ? segment : '$prefix/$segment';
      final cached = _folderIds[prefix];
      if (cached != null) {
        current = cached;
        continue;
      }
      final unique = await names.allocate(current, segment);
      final id = await _vault.createFolder(current, unique);
      _folderIds[prefix] = id;
      current = id;
      createdFolders++;
    }
    return current;
  }
}

class _NameAllocator {
  _NameAllocator(this._vault);

  final VaultService _vault;
  final Map<String?, Set<String>> _used = {};

  Future<String> allocate(String? parentId, String wanted) async {
    var names = _used[parentId];
    if (names == null) {
      final rows = await _vault.childrenOf(parentId);
      names = {for (final row in rows) row.name};
      _used[parentId] = names;
    }
    return _uniqueName(names, wanted);
  }
}

class _ZipBuilder {
  _ZipBuilder({
    required OrbitDatabase db,
    required VaultService vault,
    required this.maxBytes,
  })  : _db = db,
        _vault = vault;

  final OrbitDatabase _db;
  final VaultService _vault;
  final int maxBytes;
  final Archive archive = Archive();
  final Map<String, Set<String>> _used = {};
  var _totalBytes = 0;

  Future<void> addNode(
    String nodeId,
    String parentPrefix,
    String leafName,
    Set<String> stack,
  ) async {
    final row = await _db.nodeById(nodeId);
    if (row == null || row.deletedPhysical != null) {
      throw const FormatException('A selected item no longer exists.');
    }
    if (row.kind == NodeKind.folder.index) {
      if (!stack.add(nodeId)) return;
      final path = _allocate(parentPrefix, _safeLeaf(leafName));
      archive.add(ArchiveFile.directory('$path/'));
      final children = await _db.childrenOf(nodeId);
      for (final child in children) {
        await addNode(child.id, path, child.name, stack);
      }
      stack.remove(nodeId);
      return;
    }
    if (row.kind != NodeKind.fileNode.index) return;
    final bytes = await _readFile(nodeId);
    final path = _allocate(parentPrefix, _safeLeaf(leafName));
    archive.add(ArchiveFile.bytes(path, bytes));
  }

  String _allocate(String parentPrefix, String wanted) {
    final used = _used.putIfAbsent(parentPrefix, () => <String>{});
    final unique = _uniqueName(used, wanted);
    return parentPrefix.isEmpty ? unique : '$parentPrefix/$unique';
  }

  Future<Uint8List> _readFile(String nodeId) async {
    final current = await _db.currentVersionWithParts(nodeId);
    if (current != null && _totalBytes + current.version.size > maxBytes) {
      throw FormatException(
        'Selected files are larger than ${_formatByteLimit(maxBytes)}.',
      );
    }
    final bytes = await _vault.readFileBytes(nodeId);
    if (_totalBytes + bytes.length > maxBytes) {
      throw FormatException(
        'Selected files are larger than ${_formatByteLimit(maxBytes)}.',
      );
    }
    _totalBytes += bytes.length;
    return bytes;
  }
}

String? _normalizePath(String raw, {bool isDirectory = false}) {
  if (raw.isEmpty || raw.contains('\u0000')) return null;
  var value = raw.replaceAll('\\', '/');
  while (value.startsWith('./')) {
    value = value.substring(2);
  }
  if (value.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(value)) {
    return null;
  }
  final segments = <String>[];
  for (final part in value.split('/')) {
    final segment = part.trim();
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') return null;
    segments.add(segment);
  }
  if (segments.isEmpty) return null;
  final path = segments.join('/');
  return isDirectory ? '$path/' : path;
}

class _TotalArchiveSizeException implements Exception {
  const _TotalArchiveSizeException(this.message);

  final String message;

  @override
  String toString() => 'FormatException: $message';
}

class _BoundedOutputStream extends OutputMemoryStream {
  _BoundedOutputStream({
    required this.maxBytes,
    required this.limitErrorBuilder,
  }) : super(
          size: maxBytes < OutputMemoryStream.defaultBufferSize
              ? (maxBytes < 0 ? 0 : maxBytes)
              : OutputMemoryStream.defaultBufferSize,
        );

  final int maxBytes;
  final Object Function() limitErrorBuilder;

  void _checkLimit(int additional) {
    if (additional < 0 || additional > maxBytes - length) {
      throw limitErrorBuilder();
    }
  }

  @override
  void reserve(int total) {
    super.reserve(total > maxBytes ? maxBytes : total);
  }

  @override
  void writeByte(int value) {
    _checkLimit(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    _checkLimit(count);
    super.writeBytes(bytes, length: count);
  }

  @override
  void writeRange(Uint8List bytes, int start, int end) {
    _checkLimit(end - start);
    super.writeRange(bytes, start, end);
  }

  @override
  void writeStream(InputStream stream) {
    if (stream is InputMemoryStream) {
      _checkLimit(stream.length);
      super.writeStream(stream);
      return;
    }
    while (!stream.isEOS) {
      final remaining = maxBytes - length;
      final chunkSize = remaining < 32768 ? remaining + 1 : 32768;
      final chunk = stream.readBytes(chunkSize).toUint8List();
      if (chunk.isEmpty) break;
      writeBytes(chunk);
    }
  }

  @override
  void writeBackReference(int distance, int count) {
    _checkLimit(count);
    super.writeBackReference(distance, count);
  }
}

bool _isSymlinkEntry(ArchiveFile file) =>
    file.isSymbolicLink || (file.mode & 0xf000) == 0xa000;

String? _safeEntryPath(ArchiveFile file) {
  if (_isSymlinkEntry(file)) return null;
  return _normalizePath(file.name, isDirectory: file.isDirectory);
}

List<String> _segmentsOf(String path) =>
    path.split('/').where((segment) => segment.isNotEmpty).toList();

String _safeLeaf(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[/\\\x00]'), '_').trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'untitled';
  return cleaned;
}

String _zipFileName(String raw) {
  var name = raw.trim().replaceAll(RegExp(r'[/\\\x00]'), '_');
  if (name.isEmpty || name == '.' || name == '..') name = 'archive.zip';
  if (!name.toLowerCase().endsWith('.zip')) name = '$name.zip';
  return name;
}

String _uniqueName(Set<String> used, String wanted) {
  if (used.add(wanted)) return wanted;
  final dot = wanted.lastIndexOf('.');
  final hasExtension = dot > 0 && dot < wanted.length - 1;
  final base = hasExtension ? wanted.substring(0, dot) : wanted;
  final extension = hasExtension ? wanted.substring(dot) : '';
  var suffix = 2;
  var candidate = '$base ($suffix)$extension';
  while (!used.add(candidate)) {
    suffix++;
    candidate = '$base ($suffix)$extension';
  }
  return candidate;
}

String _errorMessage(Object error) {
  if (error is FormatException) return error.message;
  if (error is VaultServiceException) return error.message;
  return error.toString();
}

String _formatByteLimit(int bytes) {
  const mib = 1024 * 1024;
  const gib = 1024 * mib;
  if (bytes >= gib) {
    final value = bytes / gib;
    final digits = bytes % gib == 0 ? 0 : 1;
    return '${value.toStringAsFixed(digits)} GiB';
  }
  if (bytes < mib) return '$bytes B';
  final value = bytes / mib;
  final digits = bytes % mib == 0 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} MiB';
}
