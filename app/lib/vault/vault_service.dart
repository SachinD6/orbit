import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../core_transfer/transfer.dart';
import '../db/database.dart';
import '../streaming_server/block_source.dart';
import '../streaming_server/stream_server.dart';
import '../telegram_gateway/gateway.dart';
import '../telegram_gateway/local_gateway.dart';
import 'metadata_sync.dart';
import 'parity.dart';
import 'secret_store.dart';
import 'thumbnail_cache.dart';

/// One file version is grouped into parts of 16 blocks of 256 KiB.
const int importBlockSize = 256 * 1024;
const int importPartBlockCount = 16;

/// The demo imports the whole file into memory, so it caps the size.
const int maxImportBytes = 32 * 1024 * 1024;

/// Thumbnails decode the whole source image, so larger files keep the icon.
const int maxThumbnailSourceBytes = 16 * 1024 * 1024;

const Map<String, String> _mediaContentTypes = {
  '.mp4': 'video/mp4',
  '.m4v': 'video/mp4',
  '.mov': 'video/quicktime',
  '.webm': 'video/webm',
  '.mkv': 'video/x-matroska',
  '.mp3': 'audio/mpeg',
  '.m4a': 'audio/mp4',
  '.aac': 'audio/aac',
  '.wav': 'audio/wav',
  '.ogg': 'audio/ogg',
  '.opus': 'audio/ogg',
  '.flac': 'audio/flac',
};

/// MIME type for a playable audio or video file name, or null otherwise.
String? mediaContentTypeFor(String name) =>
    _mediaContentTypes[p.extension(name).toLowerCase()];

/// A running loopback stream for one file. [stop] ends the server; the file
/// key stays inside the service and is never exposed here.
class MediaStreamHandle {
  MediaStreamHandle({
    required this.url,
    required this.contentType,
    required Future<void> Function() stop,
  }) : _stop = stop;

  final String url;
  final String contentType;
  final Future<void> Function() _stop;

  Future<void> stop() => _stop();
}

class VaultServiceException implements Exception {
  const VaultServiceException(this.message);

  final String message;

  @override
  String toString() => 'VaultServiceException: $message';
}

class ExportManifest {
  const ExportManifest({
    required this.target,
    required this.exported,
    required this.skipped,
    required this.failed,
  });

  final Directory target;
  final List<String> exported;
  final List<String> skipped;
  final List<String> failed;
}

/// Owns the app data flow on top of the database, the storage gateway, and
/// the encrypted metadata channel. Every stored byte stays ciphertext until
/// [exportAll] writes plaintext into a folder the user picked.
class VaultService {
  VaultService({
    required OrbitDatabase db,
    required TelegramGateway gateway,
    required MetadataGateway metadataGateway,
    required VaultSession session,
    required HybridClock Function() clockFactory,
    Directory? appDirectory,
    Directory? vaultRoot,
  })  : _db = db,
        _gateway = gateway,
        _session = session,
        _clock = clockFactory,
        _appDirectory = appDirectory,
        _vaultRoot = vaultRoot ?? _vaultRootFor(session, appDirectory),
        _sync = _syncFor(session, metadataGateway),
        _thumbnailCache = _thumbnailCacheFor(session, appDirectory);

  final OrbitDatabase _db;
  final TelegramGateway _gateway;
  final VaultSession _session;
  final HybridClock Function() _clock;
  final Directory? _appDirectory;
  final Directory? _vaultRoot;
  final MetadataSync _sync;
  final ThumbnailCache? _thumbnailCache;
  final Random _random = Random.secure();
  int? _knownOpCount;

  static MetadataSync _syncFor(
    VaultSession session,
    MetadataGateway metadataGateway,
  ) =>
      MetadataSync(
        gateway: metadataGateway,
        metadataKey: session.metadataKey,
        snapshotKey: session.snapshotKey,
        vaultId: session.vaultId,
      );

  static ThumbnailCache? _thumbnailCacheFor(
    VaultSession session,
    Directory? appDirectory,
  ) {
    if (appDirectory == null) return null;
    return ThumbnailCache(
      Directory(p.join(appDirectory.path, 'orbit', session.vaultId)),
      deriveOrbitKey(session.masterKey, 'thumb'),
    );
  }

  static Directory? _vaultRootFor(
    VaultSession session,
    Directory? appDirectory,
  ) {
    if (appDirectory == null) return null;
    return Directory(p.join(appDirectory.path, 'orbit', session.vaultId));
  }

  /// Vault root holding gateway parts and parity files, when known.
  Directory? get vaultRoot => _vaultRoot;

  /// Encrypted thumbnail cache under the vault folder, or null when this
  /// service has no app directory to store it in.
  ThumbnailCache? get thumbnailCache => _thumbnailCache;

  /// Rebuilds the local database from the encrypted metadata channel.
  static Future<RestoreResult> restore(
    OrbitDatabase db,
    VaultSession session,
    TelegramGateway gateway,
    MetadataGateway metadataGateway,
  ) {
    return _syncFor(session, metadataGateway).restoreInto(db);
  }

  Future<String> createFolder(String? parentId, String name) async {
    final folderName = _checkedName(name);
    final clock = _clock();
    final id = _randomHex(16);
    await _db.saveNode(
      OrbitNode(
        id: id,
        parentId: parentId,
        name: folderName,
        kind: NodeKind.folder,
        createdClock: clock,
        updatedClock: clock,
      ),
    );
    await _appendOp(
      clock,
      OpKind.createFolder,
      nodeId: id,
      name: folderName,
      parentId: parentId,
    );
    await _saveSnapshot();
    return id;
  }

  Future<String> importFile(
    String? parentId,
    String name,
    List<int> bytes,
  ) async {
    if (bytes.length > maxImportBytes) {
      throw const VaultServiceException(
        'That file is larger than the '
        '${maxImportBytes ~/ (1024 * 1024)} MiB demo limit.',
      );
    }
    final fileName = _checkedName(name);
    final clock = _clock();
    final nodeId = _randomHex(16);
    final upload = await uploadFile(
      plaintext: bytes,
      fileKey: _randomBytes(32),
      wrappingKey: _session.filewrapKey,
      dedupSecret: _session.dedupKey,
      blockSize: importBlockSize,
      partBlockCount: importPartBlockCount,
      uploadId: _randomHex(16),
      nodeId: nodeId,
      gateway: _gateway,
      clockFactory: () => clock,
    );
    await _db.saveNode(
      OrbitNode(
        id: nodeId,
        parentId: parentId,
        name: fileName,
        kind: NodeKind.fileNode,
        createdClock: clock,
        updatedClock: clock,
      ),
    );
    await _db.saveVersion(upload.version, upload.parts);
    await _generateParity(upload.version, upload.parts);
    await _appendOp(
      clock,
      OpKind.putVersion,
      nodeId: nodeId,
      name: fileName,
      parentId: parentId,
      versionId: upload.version.id,
    );
    await _saveSnapshot();
    return nodeId;
  }

  /// Finalizes an already uploaded version as a live file node, mirroring
  /// [importFile]'s node, version, op, and snapshot writes.
  Future<String> finalizeImport({
    required String? parentId,
    required String name,
    required FileVersion version,
    required List<PartRef> parts,
    required HybridClock clock,
  }) async {
    final fileName = _checkedName(name);
    final nodeId = version.nodeId;
    await _db.saveNode(
      OrbitNode(
        id: nodeId,
        parentId: parentId,
        name: fileName,
        kind: NodeKind.fileNode,
        createdClock: clock,
        updatedClock: clock,
      ),
    );
    await _db.saveVersion(version, parts);
    await _generateParity(version, parts);
    await _appendOp(
      clock,
      OpKind.putVersion,
      nodeId: nodeId,
      name: fileName,
      parentId: parentId,
      versionId: version.id,
    );
    await _saveSnapshot();
    return nodeId;
  }

  /// Writes Reed-Solomon parity for a saved version. Each part is one
  /// data shard, padded with zeros to the largest part size, and parts
  /// are grouped into stripes of [parityGroupSize] with
  /// [parityShardCount] parity shards each. A lost part is then one
  /// lost shard in its stripe. Single part versions get no parity.
  /// Parity is local segment storage for now, under
  /// `<vaultRoot>/parity/<versionId>/parity-<i>.bin`. Any failure is
  /// swallowed: the import already landed, and a version without a
  /// parity row simply reports honestly at repair time.
  Future<void> _generateParity(FileVersion version, List<PartRef> parts) async {
    final root = _vaultRoot;
    if (root == null || parts.length < 2) return;
    if (version.id.isEmpty ||
        version.id.contains('/') ||
        version.id.contains('\\') ||
        version.id == '.' ||
        version.id == '..') {
      return;
    }
    try {
      final sorted = [...parts]
        ..sort((a, b) => a.partNumber.compareTo(b.partNumber));
      var shardSize = 0;
      var totalSize = 0;
      for (final part in sorted) {
        shardSize = max(shardSize, part.size);
        totalSize += part.size;
      }
      if (shardSize <= 0) return;
      const codec = ReedSolomon();
      final directory = Directory(p.join(root.path, 'parity', version.id));
      await directory.create(recursive: true);
      final paths = <String>[];
      var fileIndex = 0;
      for (final stripe in parityStripes(sorted.length, parityGroupSize)) {
        // One stripe in memory at a time, so a streamed import bounds
        // parity memory by the stripe size, not by the file size.
        final shards = <Uint8List>[];
        for (final position in stripe) {
          final part = sorted[position];
          final bytes = await _gateway.downloadRange(
            part.remoteFileId,
            0,
            part.size,
          );
          if (bytes.length != part.size) {
            throw StateError('short part read');
          }
          shards.add(
            bytes.length == shardSize
                ? bytes
                : padToShardSize(bytes, shardSize),
          );
        }
        final parity = codec.encode(shards, parityShardCount);
        for (final shard in parity) {
          final relative = p.join(
            'parity',
            version.id,
            'parity-$fileIndex.bin',
          );
          await File(p.join(root.path, relative))
              .writeAsBytes(shard, flush: true);
          paths.add(relative);
          fileIndex++;
        }
      }
      await _db.saveParitySet(
        versionId: version.id,
        k: parityGroupSize,
        parityCount: parityShardCount,
        shardSize: shardSize,
        totalSize: totalSize,
        shardPaths: paths,
      );
    } on Object {
      // Best effort. No row was saved unless every file landed, so the
      // version reads as unprotected instead of half protected.
    }
  }

  Future<List<NodeRow>> childrenOf(String? parentId) =>
      _db.childrenOf(parentId);

  /// Every decrypted op, in log order. Rewind replays this without a local
  /// history table.
  Future<List<OrbitOp>> operations() => _sync.loadOps();

  Future<void> rename(String nodeId, String name) async {
    final node = await _nodeById(nodeId);
    if (node == null) {
      throw const VaultServiceException('That item no longer exists.');
    }
    final newName = _checkedName(name);
    if (node.name == newName) return;
    final clock = _clock();
    node.name = newName;
    node.updatedClock = clock;
    await _db.saveNode(node);
    await _appendOp(clock, OpKind.rename, nodeId: nodeId, name: newName);
    await _saveSnapshot();
  }

  /// Deleted nodes that are the root of a deleted subtree. Purging a root
  /// removes its whole subtree, so nested tombstones are not listed.
  Future<List<OrbitNode>> trash([String? parentId]) async {
    final nodes = await _db.allNodes();
    final byId = {for (final node in nodes) node.id: node};
    final roots = <OrbitNode>[];
    for (final node in nodes) {
      if (!node.isDeleted) continue;
      if (parentId != null && node.parentId != parentId) continue;
      var ancestor = _nearestAncestor(node, byId);
      var hasDeletedAncestor = false;
      while (ancestor != null) {
        if (ancestor.isDeleted) {
          hasDeletedAncestor = true;
          break;
        }
        ancestor = _nearestAncestor(ancestor, byId);
      }
      if (!hasDeletedAncestor) roots.add(node);
    }
    roots.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return roots;
  }

  Future<void> delete(String nodeId) async {
    final node = await _nodeById(nodeId);
    if (node == null) {
      throw const VaultServiceException('That item no longer exists.');
    }
    if (node.isDeleted) return;
    final clock = _clock();
    node.deletedClock = clock;
    node.updatedClock = clock;
    await _db.saveNode(node);
    await _appendOp(clock, OpKind.deleteTombstone, nodeId: nodeId);
    await _saveSnapshot();
    await _deleteThumbnail(nodeId);
  }

  Future<void> restoreNode(String nodeId) async {
    final node = await _nodeById(nodeId);
    if (node == null) {
      throw const VaultServiceException('That item no longer exists.');
    }
    if (!node.isDeleted) return;
    final clock = _clock();
    node.deletedClock = null;
    node.updatedClock = clock;
    await _db.saveNode(node);
    await _appendOp(clock, OpKind.restore, nodeId: nodeId);
    await _saveSnapshot();
  }

  /// Deletes a trashed subtree and its local ciphertext. A part stays while
  /// any other version in the database still points at it, including one in
  /// Trash, so restoring that item cannot yield a broken file.
  Future<void> purge(String nodeId) async {
    final node = await _nodeById(nodeId);
    if (node == null) {
      throw const VaultServiceException('That item no longer exists.');
    }
    if (!node.isDeleted) {
      throw const VaultServiceException('Only trashed items can be purged.');
    }
    final clock = _clock();
    final nodes = await _db.allNodes();
    final subtree = _subtreeIds(nodeId, nodes);
    final versions = await _db.allVersionsWithParts();
    final purgedVersions =
        versions.where((entry) => subtree.contains(entry.version.nodeId));
    final purgedVersionIds = {
      for (final entry in purgedVersions) entry.version.id,
    };
    final remainingNodes = {
      for (final other in nodes)
        if (!subtree.contains(other.id)) other.id,
    };
    final stillReferenced = <String>{
      for (final entry in versions)
        if (!purgedVersionIds.contains(entry.version.id) &&
            remainingNodes.contains(entry.version.nodeId))
          for (final part in entry.parts) part.remoteFileId,
    };
    final candidates = <String>{
      for (final entry in purgedVersions)
        for (final part in entry.parts) part.remoteFileId,
    };

    for (final id in subtree) {
      await _appendOp(clock, OpKind.purge, nodeId: id);
    }
    await _db.transaction(() async {
      for (final entry in purgedVersions) {
        await (_db.delete(_db.parts)
              ..where((row) => row.versionId.equals(entry.version.id)))
            .go();
        await (_db.delete(_db.parityShards)
              ..where((row) => row.versionId.equals(entry.version.id)))
            .go();
        await (_db.delete(_db.paritySets)
              ..where((row) => row.versionId.equals(entry.version.id)))
            .go();
        await (_db.delete(_db.fileVersions)
              ..where((row) => row.id.equals(entry.version.id)))
            .go();
      }
      for (final id in subtree) {
        await _db.deleteNode(id);
      }
    });
    final gateway = _gateway;
    if (gateway is LocalGateway) {
      await gateway.deleteStoredParts(candidates.difference(stillReferenced));
    }
    await _deleteParityFiles(purgedVersionIds);
    for (final id in subtree) {
      await _deleteThumbnail(id);
    }
    await _saveSnapshot();
  }

  /// Serves one live file over a loopback range server. The player seeks by
  /// requesting byte ranges, and only overlapping blocks are decrypted.
  Future<MediaStreamHandle> openMediaStream(String nodeId) async {
    final node = await _nodeById(nodeId);
    final contentType = node == null ? null : mediaContentTypeFor(node.name);
    if (contentType == null) {
      throw const VaultServiceException('This file type cannot be played.');
    }
    final entry = await _currentVersion(nodeId);
    if (entry == null) {
      throw const VaultServiceException('This file has no stored content.');
    }
    final fileKey = unwrapFileKey(
      _session.filewrapKey,
      entry.version.wrappedFileKey,
    );
    final server = LocalStreamServer(
      contentTypeOverrides: <String, String>{
        entry.version.id: contentType,
      },
    );
    await server.start();
    server.registerVersion(
      entry.version,
      GatewayBlockSource(
        parts: entry.parts,
        version: entry.version,
        fileKey: fileKey,
        gateway: _gateway,
      ),
    );
    final versionId = entry.version.id;
    return MediaStreamHandle(
      url: server.streamUrl(versionId),
      contentType: contentType,
      stop: () async {
        server.unregisterVersion(versionId);
        await server.stop();
      },
    );
  }

  Future<Uint8List> readFileBytes(String nodeId) async {
    final entry = await _currentVersion(nodeId);
    if (entry == null) {
      throw const VaultServiceException('This file has no stored content.');
    }
    final fileKey = unwrapFileKey(
      _session.filewrapKey,
      entry.version.wrappedFileKey,
    );
    return reassemble(
      parts: entry.parts,
      version: entry.version,
      fileKey: fileKey,
      gateway: _gateway,
    );
  }

  /// JPEG thumbnail bytes for [nodeId], or null when none can be made.
  /// A cache hit never touches the stored file, so a broken gateway part
  /// cannot blank a row that already has a thumbnail.
  Future<Uint8List?> thumbnailFor(String nodeId) async {
    final entry = await thumbnailEntryFor(nodeId);
    return entry?.jpegBytes;
  }

  /// The cached thumbnail with its average color, or null on any failure.
  /// Nothing is deleted here, so a miss or a decode error leaves the
  /// stored file and the cache untouched for the next attempt.
  Future<ThumbnailEntry?> thumbnailEntryFor(String nodeId) async {
    final cache = _thumbnailCache;
    if (cache == null) return null;
    try {
      final hit = await cache.get(nodeId);
      if (hit != null) return hit;
      final node = await _nodeById(nodeId);
      if (node == null || node.kind != NodeKind.fileNode) return null;
      if (!isThumbnailImageName(node.name)) return null;
      final current = await _currentVersion(nodeId);
      if (current == null || current.version.size > maxThumbnailSourceBytes) {
        return null;
      }
      final bytes = await readFileBytes(nodeId);
      final entry = await _decodeThumbnail(bytes);
      if (entry == null) return null;
      await cache.put(nodeId, entry.jpegBytes, entry.color);
      return entry;
    } on Object {
      return null;
    }
  }

  Future<ThumbnailEntry?> _decodeThumbnail(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 400);
    ui.Image? image;
    try {
      final frame = await codec.getNextFrame();
      image = frame.image;
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgba == null) return null;
      // dart:ui in this Flutter version encodes only PNG, so the JPEG
      // bytes come from the image package at the requested quality.
      final decoded = img.Image.fromBytes(
        width: image.width,
        height: image.height,
        bytes: rgba.buffer,
        bytesOffset: rgba.offsetInBytes,
        numChannels: 4,
      );
      return ThumbnailEntry(
        color: averageColorOf(
          rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
          image.width,
          image.height,
        ),
        jpegBytes: img.encodeJpg(decoded, quality: 75),
      );
    } finally {
      image?.dispose();
      codec.dispose();
    }
  }

  Future<void> _deleteParityFiles(Set<String> versionIds) async {
    final root = _vaultRoot;
    if (root == null) return;
    for (final versionId in versionIds) {
      if (versionId.contains('/') ||
          versionId.contains('\\') ||
          versionId == '.' ||
          versionId == '..') {
        continue;
      }
      try {
        final directory = Directory(p.join(root.path, 'parity', versionId));
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      } on Object {
        // Best effort. The version rows are already gone.
      }
    }
  }

  Future<void> _deleteThumbnail(String nodeId) async {
    final cache = _thumbnailCache;
    if (cache == null) return;
    try {
      await cache.delete(nodeId);
    } on Object {
      // Best effort. The tombstone already landed without the thumbnail.
    }
  }

  /// Writes the decrypted current version to a private temp file with an
  /// unguessable name. The caller owns the file and must delete it with
  /// [deleteTempFile] when done.
  Future<File> decryptToTempFile(
    String nodeId, {
    Directory? directory,
  }) async {
    final bytes = await readFileBytes(nodeId);
    final dir = directory ?? Directory.systemTemp;
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, '${_randomHex(16)}.pdf'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Deletes a temp file from [decryptToTempFile], ignoring failures.
  Future<void> deleteTempFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // Best effort. A leftover temp file is swept with the system temp dir.
    }
  }

  /// Writes every live file as plaintext under [target], mirroring folder
  /// names. Existing files may be overwritten; nothing is ever deleted.
  Future<ExportManifest> exportAll(Directory target) async {
    _refuseAppDirectory(target);
    target.createSync(recursive: true);
    final manifest = ExportManifest(
      target: target,
      exported: [],
      skipped: await _hiddenPaths(),
      failed: [],
    );
    await _exportChildren(null, target, '', manifest);
    return manifest;
  }

  Future<void> _exportChildren(
    String? parentId,
    Directory directory,
    String prefix,
    ExportManifest manifest,
  ) async {
    final used = <String>{};
    for (final row in await _db.childrenOf(parentId)) {
      final name = _uniqueName(_safeName(row.name), used);
      final relative = prefix.isEmpty ? name : p.join(prefix, name);
      if (row.kind == NodeKind.folder.index) {
        final childDirectory = Directory(p.join(directory.path, name));
        try {
          childDirectory.createSync(recursive: true);
        } on FileSystemException {
          manifest.failed.add(relative);
          continue;
        }
        await _exportChildren(row.id, childDirectory, relative, manifest);
      } else {
        try {
          final bytes = await readFileBytes(row.id);
          File(p.join(directory.path, name))
              .writeAsBytesSync(bytes, flush: true);
          manifest.exported.add(relative);
        } on Object {
          manifest.failed.add(relative);
        }
      }
    }
  }

  /// Live nodes hidden under a trashed ancestor never enter the walk, so
  /// report them instead of dropping them silently.
  Future<List<String>> _hiddenPaths() async {
    final nodes = await _db.allNodes();
    final byId = {for (final node in nodes) node.id: node};
    final hidden = <String>[];
    for (final node in nodes) {
      if (node.isDeleted || node.kind != NodeKind.fileNode) continue;
      var ancestor = _nearestAncestor(node, byId);
      while (ancestor != null && !ancestor.isDeleted) {
        ancestor = _nearestAncestor(ancestor, byId);
      }
      if (ancestor != null) hidden.add(_pathOf(node, byId));
    }
    hidden.sort();
    return hidden;
  }

  void _refuseAppDirectory(Directory target) {
    final appDirectory = _appDirectory;
    if (appDirectory == null) return;
    final appPath = p.normalize(appDirectory.absolute.path);
    final targetPath = p.normalize(target.absolute.path);
    if (p.equals(appPath, targetPath) || p.isWithin(appPath, targetPath)) {
      throw const VaultServiceException(
        'Choose an export folder outside the Orbit app data.',
      );
    }
  }

  Future<VersionWithParts?> _currentVersion(String nodeId) async {
    final versions = (await _db.allVersionsWithParts())
        .where((entry) => entry.version.nodeId == nodeId)
        .toList();
    if (versions.isEmpty) return null;
    versions.sort(
      (a, b) => a.version.createdClock.compareTo(b.version.createdClock),
    );
    return versions.last;
  }

  Future<OrbitNode?> _nodeById(String nodeId) async {
    for (final node in await _db.allNodes()) {
      if (node.id == nodeId) return node;
    }
    return null;
  }

  Future<void> _appendOp(
    HybridClock clock,
    OpKind kind, {
    required String nodeId,
    String? name,
    String? parentId,
    String? versionId,
  }) async {
    await _sync.appendOp(
      OrbitOp(
        id: _randomHex(16),
        clock: clock,
        deviceId: clock.deviceId,
        kind: kind,
        nodeId: nodeId,
        name: name,
        parentId: parentId,
        versionId: versionId,
      ),
    );
    final known = _knownOpCount;
    if (known != null) _knownOpCount = known + 1;
  }

  Future<void> _saveSnapshot() async {
    await _sync.saveSnapshot(
      VaultSnapshot(
        nodes: await _db.allNodes(),
        versions: await _db.allVersionsWithParts(),
        opCount: await _opCount(),
      ),
    );
  }

  /// Counting ops means decrypting every metadata message. Do it once per
  /// service, then track appends, or every mutation is quadratic.
  Future<int> _opCount() async {
    final known = _knownOpCount;
    if (known != null) return known;
    final count = (await _sync.loadOps()).length;
    _knownOpCount = count;
    return count;
  }

  OrbitNode? _nearestAncestor(OrbitNode node, Map<String, OrbitNode> byId) {
    final parentId = node.parentId;
    return parentId == null ? null : byId[parentId];
  }

  Set<String> _subtreeIds(String rootId, List<OrbitNode> nodes) {
    final children = <String, List<String>>{};
    for (final node in nodes) {
      final parentId = node.parentId;
      if (parentId != null) {
        children.putIfAbsent(parentId, () => []).add(node.id);
      }
    }
    final ids = <String>{rootId};
    final queue = <String>[rootId];
    while (queue.isNotEmpty) {
      for (final child in children[queue.removeLast()] ?? const <String>[]) {
        if (ids.add(child)) queue.add(child);
      }
    }
    return ids;
  }

  String _pathOf(OrbitNode node, Map<String, OrbitNode> byId) {
    final names = <String>[_safeName(node.name)];
    var parent = _nearestAncestor(node, byId);
    while (parent != null) {
      names.add(_safeName(parent.name));
      parent = _nearestAncestor(parent, byId);
    }
    return p.joinAll(names.reversed.toList());
  }

  String _checkedName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const VaultServiceException('Enter a name.');
    }
    return trimmed;
  }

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

  String _randomHex(int byteCount) {
    final buffer = StringBuffer();
    for (var i = 0; i < byteCount; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  Uint8List _randomBytes(int count) => Uint8List.fromList(
        [for (var i = 0; i < count; i++) _random.nextInt(256)],
      );
}
