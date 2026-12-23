import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:path/path.dart' as p;

void _zeroBytes(Uint8List bytes) {
  bytes.fillRange(0, bytes.length, 0);
}

// secret_store.dart holds VaultSession and deriveVaultId, but it imports
// flutter_secure_storage, which reaches dart:ui and cannot load on the Dart
// VM. The labels below copy that file exactly so derived keys and the vault
// id match the app.
String _deriveVaultId(List<int> masterKey) {
  final derived = deriveOrbitKey(masterKey, 'vaultid').sublist(0, 16);
  return derived.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

const _helpText = '''
orbit-recover - offline Orbit vault recovery CLI

Usage:
  orbit-recover --phrase-file <path> --data <dir> --out <dir> [--overwrite]

Options:
  --phrase-file <path>  File holding the 24 word recovery phrase.
                        The phrase is read only from this file, never from argv.
  --data <dir>          Vault root directory. See the layout below.
  --out <dir>           Directory for decrypted files. Must be outside --data.
  --overwrite           Overwrite existing files in --out.
  --help, -h            Show this help.

Expected --data layout:
  <data>/
    gateway/
      index.json
      parts/<remoteFileId>.part
    metadata/
      <sequence>.bin

<data> is the vault root VaultEnvironment produces on a device, such as
support/orbit/<vaultId>/ on the app support path. LocalGateway.open(root)
expects root/gateway underneath it, and LocalMetadataGateway(root) expects
root/metadata.

This version reads only the local gateway layout on disk. It makes no
Telegram network calls in this version, and it never prints the phrase,
keys, or file contents.

Exit codes:
  0  Success. Some files may still be listed as failed in manifest.txt.
  2  Bad phrase or arguments.
  3  Restore authentication failure.
  4  IO failure.
''';

class _Args {
  String? phraseFile;
  String? dataDir;
  String? outDir;
  bool overwrite = false;
  bool help = false;
}

class _ArgError implements Exception {
  const _ArgError(this.message);
  final String message;
}

_Args _parseArgs(List<String> args) {
  final parsed = _Args();
  var i = 0;
  while (i < args.length) {
    final arg = args[i];
    String inlineValue(String flag) {
      final prefix = '$flag=';
      return arg.startsWith(prefix) ? arg.substring(prefix.length) : '';
    }

    String takeValue(String flag) {
      final inline = inlineValue(flag);
      if (inline.isNotEmpty) return inline;
      if (arg.contains('=')) {
        throw _ArgError('$flag requires a value');
      }
      if (i + 1 >= args.length) {
        throw _ArgError('$flag requires a value');
      }
      i++;
      return args[i];
    }

    if (arg == '--help' || arg == '-h') {
      parsed.help = true;
    } else if (arg == '--overwrite') {
      parsed.overwrite = true;
    } else if (arg == '--phrase-file' || arg.startsWith('--phrase-file=')) {
      parsed.phraseFile = takeValue('--phrase-file');
    } else if (arg == '--data' || arg.startsWith('--data=')) {
      parsed.dataDir = takeValue('--data');
    } else if (arg == '--out' || arg.startsWith('--out=')) {
      parsed.outDir = takeValue('--out');
    } else {
      throw const _ArgError('unknown argument');
    }
    i++;
  }
  return parsed;
}

bool _isSymlink(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) ==
    FileSystemEntityType.link;

/// Resolves symlinks along [path], walking up to the nearest existing ancestor
/// when the leaf (or intermediate directories) do not exist yet.
String _canonicalize(String path) {
  final abs = p.normalize(Directory(path).absolute.path);
  final suffix = <String>[];
  var current = abs;
  while (true) {
    final type = FileSystemEntity.typeSync(current, followLinks: false);
    if (type != FileSystemEntityType.notFound) {
      final resolved = File(current).resolveSymbolicLinksSync();
      return suffix.isEmpty
          ? p.normalize(resolved)
          : p.normalize(p.joinAll([resolved, ...suffix.reversed]));
    }
    final parent = p.dirname(current);
    if (parent == current) return abs;
    suffix.add(p.basename(current));
    current = parent;
  }
}

bool _isInsideOrEqual(String parent, String child) {
  final parentCanon = _canonicalize(parent);
  final childCanon = _canonicalize(child);
  return p.equals(parentCanon, childCanon) ||
      p.isWithin(parentCanon, childCanon);
}

// Same rules as VaultService export in app/lib/vault/vault_service.dart.
String _safeName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[/\\\x00]'), '_').trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'untitled';
  return cleaned;
}

String _uniqueName(String name, Set<String> used) {
  if (used.add(name)) return name;
  final extension = p.extension(name);
  final base = p.basenameWithoutExtension(name);
  var suffix = 2;
  var candidate = '$base ($suffix)$extension';
  while (!used.add(candidate)) {
    suffix++;
    candidate = '$base ($suffix)$extension';
  }
  return candidate;
}

class _Exporter {
  _Exporter({
    required this.db,
    required this.gateway,
    required this.versionsByNode,
    required this.versionsById,
    required this.bundleIds,
    required this.bundleEntriesByVersion,
    required this.filewrapKey,
    required this.overwrite,
  });

  final OrbitDatabase db;
  final LocalGateway gateway;
  final Map<String, VersionWithParts> versionsByNode;
  final Map<String, VersionWithParts> versionsById;
  final Set<String> bundleIds;
  final Map<String, BundleEntryRow> bundleEntriesByVersion;
  final Uint8List filewrapKey;
  final bool overwrite;
  final _random = Random.secure();

  final exported = <String>[];
  final failed = <String>[];
  final visitedNodeIds = <String>{};
  var totalBytes = 0;

  Future<void> exportChildren(
    String? parentId,
    Directory directory,
    String prefix,
    Set<String> ancestors, {
    Set<String>? reserved,
  }) async {
    final used = <String>{...?reserved};
    for (final row in await db.childrenOf(parentId)) {
      visitedNodeIds.add(row.id);
      final name = _uniqueName(_safeName(row.name), used);
      final relative = prefix.isEmpty ? name : p.join(prefix, name);
      if (row.kind == NodeKind.folder.index) {
        if (ancestors.contains(row.id)) {
          failed.add(relative);
          continue;
        }
        final childPath = p.join(directory.path, name);
        if (_isSymlink(childPath)) {
          failed.add(relative);
          continue;
        }
        final childDirectory = Directory(childPath);
        try {
          childDirectory.createSync(recursive: true);
        } on FileSystemException {
          failed.add(relative);
          continue;
        }
        await exportChildren(
          row.id,
          childDirectory,
          relative,
          {...ancestors, row.id},
        );
      } else {
        await _exportFile(row.id, relative, File(p.join(directory.path, name)));
      }
    }
  }

  File _createTempFile(Directory parent) {
    for (var attempt = 0; attempt < 16; attempt++) {
      final token = List<int>.generate(8, (_) => _random.nextInt(256))
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final candidate = File(p.join(parent.path, '.orbit-tmp-$token.part'));
      if (FileSystemEntity.typeSync(candidate.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        return candidate;
      }
    }
    throw const FileSystemException('cannot allocate temp output file');
  }

  PartRef _partContaining(List<PartRef> parts, int cipherOffset) {
    for (final part in parts) {
      if (cipherOffset >= part.offset &&
          cipherOffset < part.offset + part.size) {
        return part;
      }
    }
    throw GatewayFailure('no part contains cipher offset $cipherOffset');
  }

  Future<Uint8List> _fetchCipherBlock({
    required List<PartRef> parts,
    required FileVersion version,
    required int blockIndex,
  }) async {
    final cipherOffset = blockIndex * (version.blockSize + cipherBlockOverhead);
    final plainLength =
        plainBlockLengthFor(version.size, version.blockSize, blockIndex);
    final cipherLength = plainLength + cipherBlockOverhead;
    final part = _partContaining(parts, cipherOffset);
    final intraOffset = cipherOffset - part.offset;
    if (intraOffset < 0 || intraOffset + cipherLength > part.size) {
      throw GatewayFailure('block $blockIndex exceeds part bounds');
    }
    final cipher = await gateway.downloadRange(
      part.remoteFileId,
      intraOffset,
      cipherLength,
    );
    if (cipher.length != cipherLength) {
      throw GatewayFailure('short read for block $blockIndex');
    }
    return cipher;
  }

  Future<int> _streamUnbundled(
    VersionWithParts entry,
    RandomAccessFile raf,
  ) async {
    final version = entry.version;
    if (version.blockSize <= 0 ||
        version.size < 0 ||
        version.totalBlocks !=
            totalBlocksFor(version.size, version.blockSize)) {
      throw const FormatException('invalid version block geometry');
    }
    final fileKey = unwrapFileKey(filewrapKey, version.wrappedFileKey);
    var written = 0;
    try {
      if (version.size == 0) return 0;
      for (final blockIndex in blockIndicesOverlapping(
        0,
        version.size,
        version.blockSize,
        version.size,
      )) {
        final cipher = await _fetchCipherBlock(
          parts: entry.parts,
          version: version,
          blockIndex: blockIndex,
        );
        final plain = decryptBlock(
          fileKey,
          blockIndex,
          version.totalBlocks,
          cipher,
        );
        raf.writeFromSync(plain);
        written += plain.length;
      }
      return written;
    } finally {
      _zeroBytes(fileKey);
    }
  }

  Future<int> _streamBundled(
    BundleEntryRow row,
    RandomAccessFile raf,
  ) async {
    if (!bundleIds.contains(row.bundleId)) {
      throw StateError('bundle metadata missing');
    }
    final bundle = versionsById[row.bundleId];
    if (bundle == null) {
      throw StateError('bundle version missing');
    }
    final bundleVersion = bundle.version;
    if (bundleVersion.blockSize <= 0 ||
        bundleVersion.size < 0 ||
        bundleVersion.totalBlocks !=
            totalBlocksFor(bundleVersion.size, bundleVersion.blockSize)) {
      throw const FormatException('invalid bundle block geometry');
    }
    if (row.bundleOffset < 0 ||
        row.length < 0 ||
        row.bundleOffset + row.length > bundleVersion.size) {
      throw RangeError('bundle entry out of bounds');
    }
    final bundleKey = unwrapFileKey(filewrapKey, bundleVersion.wrappedFileKey);
    final entry = BundleEntry(
      versionId: row.versionId,
      bundleOffset: row.bundleOffset,
      length: row.length,
    );
    var written = 0;
    try {
      if (row.length == 0) return 0;
      final entryEnd = row.bundleOffset + row.length;
      for (final blockIndex in blockIndicesOverlapping(
        row.bundleOffset,
        row.length,
        bundleVersion.blockSize,
        bundleVersion.size,
      )) {
        final blockStart = blockIndex * bundleVersion.blockSize;
        final blockEnd =
            blockStart + bundleVersion.blockSize > bundleVersion.size
                ? bundleVersion.size
                : blockStart + bundleVersion.blockSize;
        final sliceStart =
            (row.bundleOffset > blockStart ? row.bundleOffset : blockStart) -
                row.bundleOffset;
        final sliceEnd =
            (entryEnd < blockEnd ? entryEnd : blockEnd) - row.bundleOffset;
        final cipher = await _fetchCipherBlock(
          parts: bundle.parts,
          version: bundleVersion,
          blockIndex: blockIndex,
        );
        final plain = decryptBundleRange(
          getCipherBlock: (index) {
            if (index != blockIndex) {
              throw StateError('unexpected bundle block index $index');
            }
            return cipher;
          },
          fileKey: bundleKey,
          entry: entry,
          start: sliceStart,
          length: sliceEnd - sliceStart,
          blockSize: bundleVersion.blockSize,
          totalPlainSize: bundleVersion.size,
        );
        raf.writeFromSync(plain);
        written += plain.length;
      }
      return written;
    } finally {
      _zeroBytes(bundleKey);
    }
  }

  Future<void> _exportFile(String nodeId, String relative, File file) async {
    File? tempFile;
    RandomAccessFile? raf;
    try {
      final entry = versionsByNode[nodeId];
      if (entry == null) {
        throw StateError('no version for node');
      }
      if (_isSymlink(file.path)) {
        throw const FileSystemException('refusing to write to symlink');
      }
      if (file.existsSync() && !overwrite) {
        throw const FileSystemException('output file already exists');
      }
      tempFile = _createTempFile(file.parent);
      raf = tempFile.openSync(mode: FileMode.writeOnly);
      final bundleRow = bundleEntriesByVersion[entry.version.id];
      final written = bundleRow != null
          ? await _streamBundled(bundleRow, raf)
          : await _streamUnbundled(entry, raf);
      raf.flushSync();
      raf.closeSync();
      raf = null;
      if (_isSymlink(file.path)) {
        throw const FileSystemException('refusing to write to symlink');
      }
      tempFile.renameSync(file.path);
      tempFile = null;
      exported.add(relative);
      totalBytes += written;
    } on Object {
      if (raf != null) {
        try {
          raf.closeSync();
        } on FileSystemException {
          // Best-effort cleanup after failure.
        }
      }
      if (tempFile != null) {
        try {
          if (tempFile.existsSync()) tempFile.deleteSync();
        } on FileSystemException {
          // Best-effort cleanup after failure.
        }
      }
      failed.add(relative);
    }
  }
}

String _pathOf(OrbitNode node, Map<String, OrbitNode> byId) {
  final names = <String>[_safeName(node.name)];
  final seen = <String>{node.id};
  var parentId = node.parentId;
  while (parentId != null && seen.add(parentId)) {
    final parent = byId[parentId];
    if (parent == null) break;
    names.add(_safeName(parent.name));
    parentId = parent.parentId;
  }
  return p.joinAll(names.reversed.toList());
}

bool _hasDeletedAncestor(OrbitNode node, Map<String, OrbitNode> byId) {
  final seen = <String>{node.id};
  var parentId = node.parentId;
  while (parentId != null && seen.add(parentId)) {
    final parent = byId[parentId];
    if (parent == null) return false;
    if (parent.isDeleted) return true;
    parentId = parent.parentId;
  }
  return false;
}

List<String> _skippedPaths(
  List<OrbitNode> nodes,
  Set<String> visitedNodeIds,
) {
  final byId = {for (final node in nodes) node.id: node};
  final skipped = <String>{};
  for (final node in nodes) {
    if (node.isDeleted) {
      if (!_hasDeletedAncestor(node, byId)) {
        skipped.add(_pathOf(node, byId));
      }
      continue;
    }
    if (_hasDeletedAncestor(node, byId)) {
      if (node.kind == NodeKind.fileNode) {
        skipped.add(_pathOf(node, byId));
      }
      continue;
    }
    if (node.kind == NodeKind.fileNode && !visitedNodeIds.contains(node.id)) {
      skipped.add(_pathOf(node, byId));
    }
  }
  return skipped.toList()..sort();
}

String _manifestText(
    List<String> exported, List<String> skipped, List<String> failed) {
  final buffer = StringBuffer()
    ..writeln('exported:')
    ..writeAll(exported.map((path) => '$path\n'))
    ..writeln()
    ..writeln('skipped:')
    ..writeAll(skipped.map((path) => '$path\n'))
    ..writeln()
    ..writeln('failed:')
    ..writeAll(failed.map((path) => '$path\n'));
  return buffer.toString();
}

Future<int> _run(List<String> args) async {
  final _Args parsed;
  try {
    parsed = _parseArgs(args);
  } on _ArgError catch (error) {
    stderr.writeln('error: ${error.message}');
    return 2;
  }
  if (parsed.help) {
    stdout.write(_helpText);
    return 0;
  }
  final phraseFile = parsed.phraseFile;
  final dataDir = parsed.dataDir;
  final outDir = parsed.outDir;
  if (phraseFile == null ||
      phraseFile.isEmpty ||
      dataDir == null ||
      dataDir.isEmpty ||
      outDir == null ||
      outDir.isEmpty) {
    stderr.writeln('error: --phrase-file, --data and --out are all required');
    return 2;
  }
  if (_isSymlink(outDir)) {
    stderr.writeln('error: --out must not be a symlink');
    return 2;
  }
  final bool insideData;
  try {
    insideData = _isInsideOrEqual(dataDir, outDir);
  } on FileSystemException {
    stderr.writeln('error: cannot resolve output path');
    return 2;
  }
  if (insideData) {
    stderr.writeln('error: --out must be outside --data');
    return 2;
  }

  final String phraseText;
  try {
    phraseText = File(phraseFile).readAsStringSync().trim();
  } on FileSystemException {
    stderr.writeln('error: cannot read phrase file');
    return 2;
  }
  final Uint8List masterKey;
  try {
    masterKey = decodePhrase(phraseText);
  } on RecoveryPhraseError catch (error) {
    stderr.writeln('error: invalid recovery phrase (${error.message})');
    return 2;
  }

  final dataDirectory = Directory(dataDir);
  if (!dataDirectory.existsSync()) {
    _zeroBytes(masterKey);
    stderr.writeln('error: data directory does not exist');
    return 2;
  }
  final hasGateway = Directory(p.join(dataDir, 'gateway')).existsSync();
  final hasMetadata = Directory(p.join(dataDir, 'metadata')).existsSync();
  if (!hasGateway && !hasMetadata) {
    _zeroBytes(masterKey);
    stderr.writeln(
      'error: data directory has no gateway or metadata layout',
    );
    return 4;
  }

  final db = OrbitDatabase.memory();
  Uint8List? metadataKey;
  Uint8List? snapshotKey;
  Uint8List? filewrapKey;
  try {
    final LocalGateway gateway;
    try {
      gateway = await LocalGateway.open(dataDirectory);
    } on FileSystemException {
      stderr.writeln('error: cannot open local gateway');
      return 4;
    } on GatewayFailure {
      stderr.writeln('error: cannot open local gateway');
      return 4;
    }

    metadataKey = deriveOrbitKey(masterKey, 'metadata');
    snapshotKey = deriveOrbitKey(masterKey, 'snapshot');
    filewrapKey = deriveOrbitKey(masterKey, 'filewrap');

    final sync = MetadataSync(
      gateway: LocalMetadataGateway(dataDirectory),
      metadataKey: metadataKey,
      snapshotKey: snapshotKey,
      vaultId: _deriveVaultId(masterKey),
    );
    final RestoreResult restored;
    try {
      restored = await sync.restoreInto(db);
    } on MetadataFormatError catch (error) {
      stderr.writeln('error: vault restore failed (${error.message})');
      return 3;
    } on FileSystemException {
      stderr.writeln('error: cannot read vault metadata');
      return 4;
    } on GatewayFailure {
      stderr.writeln('error: cannot read vault data');
      return 4;
    }

    final List<VersionWithParts> versions;
    final List<OrbitNode> nodes;
    final List<BundleRow> bundles;
    final List<BundleEntryRow> bundleEntries;
    try {
      versions = await db.allVersionsWithParts();
      nodes = await db.allNodes();
      bundles = await db.allBundles();
      bundleEntries = await db.allBundleEntries();
    } on FileSystemException {
      stderr.writeln('error: cannot read restored vault');
      return 4;
    }

    final versionsById = <String, VersionWithParts>{
      for (final entry in versions) entry.version.id: entry,
    };
    final bundleIds = <String>{for (final bundle in bundles) bundle.id};
    final bundleEntriesByVersion = <String, BundleEntryRow>{
      for (final entry in bundleEntries) entry.versionId: entry,
    };
    final versionsByNode = <String, VersionWithParts>{};
    for (final entry in versions) {
      final current = versionsByNode[entry.version.nodeId];
      if (current == null ||
          entry.version.createdClock.compareTo(current.version.createdClock) >
              0 ||
          (entry.version.createdClock.compareTo(current.version.createdClock) ==
                  0 &&
              entry.version.id.compareTo(current.version.id) > 0)) {
        versionsByNode[entry.version.nodeId] = entry;
      }
    }

    final outDirectory = Directory(outDir);
    try {
      outDirectory.createSync(recursive: true);
    } on FileSystemException {
      stderr.writeln('error: cannot create output directory');
      return 4;
    }

    final exporter = _Exporter(
      db: db,
      gateway: gateway,
      versionsByNode: versionsByNode,
      versionsById: versionsById,
      bundleIds: bundleIds,
      bundleEntriesByVersion: bundleEntriesByVersion,
      filewrapKey: filewrapKey,
      overwrite: parsed.overwrite,
    );
    await exporter.exportChildren(
      null,
      outDirectory,
      '',
      const <String>{},
      reserved: const {'manifest.txt'},
    );

    final skipped = _skippedPaths(nodes, exporter.visitedNodeIds);
    final manifestPath = p.join(outDir, 'manifest.txt');
    if (_isSymlink(manifestPath)) {
      stderr.writeln('error: refusing to write manifest symlink');
      return 4;
    }
    final manifestFile = File(manifestPath);
    try {
      manifestFile.writeAsStringSync(
        _manifestText(exporter.exported, skipped, exporter.failed),
        flush: true,
      );
    } on FileSystemException {
      stderr.writeln('error: cannot write manifest');
      return 4;
    }

    stdout
      ..writeln('Nodes restored: ${restored.nodes}')
      ..writeln('Files exported: ${exporter.exported.length}')
      ..writeln('Skipped: ${skipped.length}')
      ..writeln('Failed: ${exporter.failed.length}')
      ..writeln('Total bytes: ${exporter.totalBytes}');
    return 0;
  } finally {
    _zeroBytes(masterKey);
    if (metadataKey != null) _zeroBytes(metadataKey);
    if (snapshotKey != null) _zeroBytes(snapshotKey);
    if (filewrapKey != null) _zeroBytes(filewrapKey);
    await db.close();
  }
}

Future<void> main(List<String> args) async {
  exitCode = await _run(args);
}
