import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../core_crypto/block_cipher.dart';
import '../core_crypto/crypto_worker.dart';
import '../core_models/models.dart';
import '../core_sync/op_log.dart';
import '../db/database.dart';

const int metadataFormatVersion = 1;
const int metadataNonceLength = 24;
const int metadataMacLength = 16;

class MetadataFormatError implements Exception {
  const MetadataFormatError(this.message);

  final String message;

  @override
  String toString() => 'MetadataFormatError: $message';
}

/// Metadata transport. A live implementation would post to the vault channel;
/// [InMemoryMetadataGateway] stands in for it in tests.
abstract class MetadataGateway {
  Future<void> postMessage(List<int> bytes);

  Future<List<Uint8List>> loadMessages();
}

/// One stored metadata message with an opaque gateway id that can be
/// passed back to [MutableMetadataGateway.deleteMessages].
class StoredMetadataMessage {
  const StoredMetadataMessage({required this.id, required this.bytes});

  final String? id;
  final Uint8List bytes;
}

/// A [MetadataGateway] that can list stable ids and delete messages, which
/// lets [MetadataSync.compact] prune logs after a snapshot.
abstract interface class MutableMetadataGateway implements MetadataGateway {
  Future<List<StoredMetadataMessage>> loadStoredMessages();

  Future<void> deleteMessages(Iterable<String> ids);
}

class InMemoryMetadataGateway
    implements MetadataGateway, MutableMetadataGateway {
  final List<StoredMetadataMessage> _messages = [];
  var _nextId = 0;

  int get messageCount => _messages.length;

  @override
  Future<void> postMessage(List<int> bytes) async {
    _messages.add(
      StoredMetadataMessage(
        id: 'memory-${_nextId++}',
        bytes: Uint8List.fromList(bytes),
      ),
    );
  }

  @override
  Future<List<Uint8List>> loadMessages() async =>
      [for (final message in _messages) Uint8List.fromList(message.bytes)];

  @override
  Future<List<StoredMetadataMessage>> loadStoredMessages() async => [
        for (final message in _messages)
          StoredMetadataMessage(
            id: message.id,
            bytes: Uint8List.fromList(message.bytes),
          ),
      ];

  @override
  Future<void> deleteMessages(Iterable<String> ids) async {
    final remove = ids.toSet();
    _messages.removeWhere((message) => remove.contains(message.id));
  }
}

class VaultSnapshot {
  const VaultSnapshot({
    required this.nodes,
    required this.versions,
    required this.opCount,
    this.bundles = const <BundleRow>[],
    this.entries = const <BundleEntryRow>[],
    this.appliedOpIds = const <String>[],
  });

  final List<OrbitNode> nodes;
  final List<VersionWithParts> versions;
  final int opCount;

  /// Bundle stream rows and member entries. Empty in snapshots written
  /// before bundling shipped, and parsed as empty for those files.
  final List<BundleRow> bundles;
  final List<BundleEntryRow> entries;

  /// Op ids reflected in this snapshot. Compaction deletes exactly these
  /// ops from a mutable gateway, never a concurrent op it might not have
  /// seen.
  final List<String> appliedOpIds;
}

class RestoreResult {
  const RestoreResult({
    required this.nodes,
    required this.versions,
    required this.ops,
    required this.hasSnapshot,
  });

  final int nodes;
  final int versions;
  final int ops;
  final bool hasSnapshot;

  bool get foundNothing => ops == 0 && !hasSnapshot;
}

/// Append-only encrypted metadata log plus compacted snapshots.
///
/// Ops use the metadata key, snapshots use the snapshot key, and both bind the
/// vault id and format version as AAD. One message per op, one per snapshot.
/// Snapshot chunking is deliberately out of scope for Phase 1.
class MetadataSync {
  MetadataSync({
    required MetadataGateway gateway,
    required List<int> metadataKey,
    required List<int> snapshotKey,
    required String vaultId,
    Random? random,
  })  : _gateway = gateway,
        _metadataKey = Uint8List.fromList(metadataKey),
        _snapshotKey = Uint8List.fromList(snapshotKey),
        _vaultId = vaultId,
        _random = random ?? Random.secure() {
    if (metadataKey.length != 32 || snapshotKey.length != 32) {
      throw ArgumentError('metadata and snapshot keys must be 32 bytes');
    }
  }

  final MetadataGateway _gateway;
  final Uint8List _metadataKey;
  final Uint8List _snapshotKey;
  final String _vaultId;
  final Random _random;

  late final Uint8List _aad = Uint8List.fromList([
    ...utf8.encode(_vaultId),
    metadataFormatVersion,
  ]);

  Future<void> appendOp(OrbitOp op) async {
    final message = _encrypt(_opToJson(op), _metadataKey);
    await _gateway.postMessage(message);
  }

  Future<List<OrbitOp>> loadOps() async =>
      (await _loadAll(parseSnapshots: false)).ops;

  Future<void> saveSnapshot(VaultSnapshot snapshot) async {
    final nonce = _nextNonce();
    final plaintext =
        Uint8List.fromList(utf8.encode(jsonEncode(_snapshotToJson(snapshot))));
    final message = await CryptoWorker.instance.sealMetadataPayload(
      key: _snapshotKey,
      nonce: nonce,
      aad: _aad,
      plaintext: plaintext,
    );
    await _gateway.postMessage(message);
  }

  Future<VaultSnapshot?> loadLatestSnapshot() async =>
      (await _loadAll(parseOps: false)).latestSnapshot;

  Future<({List<OrbitOp> ops, VaultSnapshot? latestSnapshot})>
      loadSummary() async {
    final loaded = await _loadAll();
    return (ops: loaded.ops, latestSnapshot: loaded.latestSnapshot);
  }

  /// Deletes ops listed in the latest snapshot and every older snapshot.
  /// Returns the number of stored messages removed. Gateways without stable
  /// message ids are left untouched.
  Future<int> compact() async => (await _compactMessages()).removed;

  /// Compacts in a single decrypt pass only when every stored op id is already
  /// present in [appliedOpIds]. Returns the count removed and the remaining op
  /// ids (or null when the gateway is immutable).
  Future<({int removed, Set<String>? remainingOpIds})> compactIfApplied(
    Set<String> appliedOpIds,
  ) =>
      _compactMessages(requireAllOpsIn: appliedOpIds);

  Future<({int removed, Set<String>? remainingOpIds})> _compactMessages({
    Set<String>? requireAllOpsIn,
  }) async {
    final gateway = _gateway;
    if (gateway is! MutableMetadataGateway) {
      return (removed: 0, remainingOpIds: null);
    }
    final stored = await gateway.loadStoredMessages();
    final ops = <({StoredMetadataMessage message, OrbitOp op})>[];
    final snapshots = <({StoredMetadataMessage message, VaultSnapshot snap})>[];
    for (final message in stored) {
      final metadata = _tryDecrypt(message.bytes, _metadataKey);
      if (metadata != null) {
        if (metadata['t'] != 'op') {
          throw const MetadataFormatError('metadata key carried a non-op');
        }
        ops.add((message: message, op: _opFromJson(metadata)));
        continue;
      }
      final snapshot = _tryDecrypt(message.bytes, _snapshotKey);
      if (snapshot == null) {
        throw const MetadataFormatError('message failed authentication');
      }
      if (snapshot['t'] != 'snapshot') {
        throw const MetadataFormatError('snapshot key carried a non-snapshot');
      }
      snapshots.add((message: message, snap: _snapshotFromJson(snapshot)));
    }
    final allOpIds = {for (final entry in ops) entry.op.id};
    if (requireAllOpsIn != null &&
        !ops.every((entry) => requireAllOpsIn.contains(entry.op.id))) {
      return (removed: 0, remainingOpIds: allOpIds);
    }
    if (snapshots.isEmpty) {
      return (removed: 0, remainingOpIds: allOpIds);
    }
    final latest = snapshots.last;
    final applied = latest.snap.appliedOpIds.toSet();
    final unseenOpIds = {
      for (final entry in ops)
        if (!applied.contains(entry.op.id)) entry.op.id,
    };
    final remove = <String>{
      for (final entry in ops)
        if (applied.contains(entry.op.id) && entry.message.id != null)
          entry.message.id!,
      for (final entry in snapshots)
        if (!identical(entry.message, latest.message) &&
            entry.message.id != null &&
            !entry.snap.appliedOpIds.any(unseenOpIds.contains) &&
            !(unseenOpIds.isNotEmpty && entry.snap.appliedOpIds.isEmpty))
          entry.message.id!,
    };
    if (remove.isEmpty) {
      return (removed: 0, remainingOpIds: allOpIds);
    }
    await gateway.deleteMessages(remove);
    final remainingOpIds = {
      for (final entry in ops)
        if (entry.message.id == null || !remove.contains(entry.message.id))
          entry.op.id,
    };
    return (removed: remove.length, remainingOpIds: remainingOpIds);
  }

  /// Writes the latest snapshot and then replays the whole op log through
  /// [OpReducer]. The full log is still on the channel in Phase 1, so replaying
  /// from the start keeps field clocks correct without compacting history.
  Future<RestoreResult> restoreInto(OrbitDatabase db) async {
    final loaded = await _loadAll();
    final snapshot = loaded.latestSnapshot;
    if (snapshot != null) {
      await db.saveSnapshotState(
        snapshotNodes: snapshot.nodes,
        versions: snapshot.versions,
        bundles: snapshot.bundles,
        entries: snapshot.entries,
      );
    }
    final reducer = OpReducer();
    if (snapshot != null) reducer.seed(snapshot.nodes);
    final ordered = [...loaded.ops]..sort((a, b) => a.clock.compareTo(b.clock));
    for (final op in ordered) {
      reducer.apply(op);
    }
    await db.saveNodes(reducer.nodes.values);
    return RestoreResult(
      nodes: reducer.nodes.length,
      versions: snapshot?.versions.length ?? 0,
      ops: loaded.ops.length,
      hasSnapshot: snapshot != null,
    );
  }

  Future<_LoadedMetadata> _loadAll({
    bool parseOps = true,
    bool parseSnapshots = true,
  }) async {
    final messages = await _gateway.loadMessages();
    final ops = <OrbitOp>[];
    final snapshots = <VaultSnapshot>[];
    for (final message in messages) {
      final metadata = _tryDecrypt(message, _metadataKey);
      if (metadata != null) {
        if (metadata['t'] != 'op') {
          throw const MetadataFormatError('metadata key carried a non-op');
        }
        if (parseOps) ops.add(_opFromJson(metadata));
        continue;
      }
      final snapshot = _tryDecrypt(message, _snapshotKey);
      if (snapshot == null) {
        throw const MetadataFormatError('message failed authentication');
      }
      if (snapshot['t'] != 'snapshot') {
        throw const MetadataFormatError('snapshot key carried a non-snapshot');
      }
      if (parseSnapshots) snapshots.add(_snapshotFromJson(snapshot));
    }
    // Gateways return messages oldest first, so the last posted snapshot is
    // the newest even after compaction resets opCount to the smaller
    // remaining-log length.
    return _LoadedMetadata(
      ops: ops,
      latestSnapshot: snapshots.isEmpty ? null : snapshots.last,
    );
  }

  Uint8List _nextNonce() {
    final nonce = Uint8List(metadataNonceLength);
    for (var i = 0; i < metadataNonceLength; i++) {
      nonce[i] = _random.nextInt(256);
    }
    return nonce;
  }

  Uint8List _encrypt(Map<String, Object?> payload, Uint8List key) {
    final nonce = _nextNonce();
    return defaultBlockCipher.seal(
      key: key,
      nonce: nonce,
      aad: _aad,
      plaintext: utf8.encode(jsonEncode(payload)),
      prefix: nonce,
    );
  }

  Map<String, Object?>? _tryDecrypt(Uint8List message, Uint8List key) {
    if (message.length < metadataNonceLength + metadataMacLength) {
      return null;
    }
    final Uint8List plain;
    try {
      plain = defaultBlockCipher.open(
        key: key,
        nonce: Uint8List.sublistView(message, 0, metadataNonceLength),
        aad: _aad,
        ciphertext: Uint8List.sublistView(message, metadataNonceLength),
      );
    } on CryptoFailure {
      return null;
    } on ArgumentError {
      return null;
    }
    try {
      final decoded = jsonDecode(utf8.decode(plain));
      if (decoded is Map<String, dynamic>) return decoded;
      throw const MetadataFormatError('payload is not a JSON object');
    } on FormatException {
      throw const MetadataFormatError('payload is not valid JSON');
    }
  }
}

class _LoadedMetadata {
  const _LoadedMetadata({required this.ops, this.latestSnapshot});

  final List<OrbitOp> ops;
  final VaultSnapshot? latestSnapshot;
}

Map<String, Object?> _opToJson(OrbitOp op) => {
      't': 'op',
      'id': op.id,
      'k': op.kind.index,
      'node': op.nodeId,
      'device': op.deviceId,
      'clock': _clockToJson(op.clock),
      if (op.name != null) 'name': op.name,
      if (op.parentId != null) 'parent': op.parentId,
      if (op.versionId != null) 'version': op.versionId,
    };

OrbitOp _opFromJson(Map<String, Object?> json) {
  final kindIndex = _int(json, 'k');
  if (kindIndex < 0 || kindIndex >= OpKind.values.length) {
    throw const MetadataFormatError('unknown op kind');
  }
  return OrbitOp(
    id: _string(json, 'id'),
    clock: _clockFromJson(json['clock']),
    deviceId: _string(json, 'device'),
    kind: OpKind.values[kindIndex],
    nodeId: _string(json, 'node'),
    name: _optionalString(json, 'name'),
    parentId: _optionalString(json, 'parent'),
    versionId: _optionalString(json, 'version'),
  );
}

Map<String, Object?> _snapshotToJson(VaultSnapshot snapshot) => {
      't': 'snapshot',
      'opCount': snapshot.opCount,
      'nodes': [for (final node in snapshot.nodes) _nodeToJson(node)],
      'versions': [
        for (final entry in snapshot.versions) _versionToJson(entry),
      ],
      if (snapshot.bundles.isNotEmpty)
        'bundles': [
          for (final bundle in snapshot.bundles) _bundleToJson(bundle)
        ],
      if (snapshot.entries.isNotEmpty)
        'entries': [for (final entry in snapshot.entries) _entryToJson(entry)],
      if (snapshot.appliedOpIds.isNotEmpty) 'appliedOps': snapshot.appliedOpIds,
    };

VaultSnapshot _snapshotFromJson(Map<String, Object?> json) => VaultSnapshot(
      opCount: _nonNegativeInt(json, 'opCount'),
      nodes: [
        for (final raw in _list(json, 'nodes'))
          _nodeFromJson(_object(raw, 'node')),
      ],
      versions: [
        for (final raw in _list(json, 'versions'))
          _versionFromJson(_object(raw, 'version')),
      ],
      bundles: [
        for (final raw in _optionalList(json, 'bundles'))
          _bundleFromJson(_object(raw, 'bundle')),
      ],
      entries: [
        for (final raw in _optionalList(json, 'entries'))
          _entryFromJson(_object(raw, 'entry')),
      ],
      appliedOpIds: [
        for (final raw in _optionalList(json, 'appliedOps'))
          raw is String
              ? raw
              : throw const MetadataFormatError('applied op id is not text'),
      ],
    );

Map<String, Object?> _bundleToJson(BundleRow bundle) => {
      'id': bundle.id,
      'size': bundle.size,
      'block': bundle.blockSize,
      'total': bundle.totalBlocks,
    };

BundleRow _bundleFromJson(Map<String, Object?> json) => BundleRow(
      id: _string(json, 'id'),
      size: _nonNegativeInt(json, 'size'),
      blockSize: _positiveInt(json, 'block'),
      totalBlocks: _positiveInt(json, 'total'),
    );

Map<String, Object?> _entryToJson(BundleEntryRow entry) => {
      'version': entry.versionId,
      'bundle': entry.bundleId,
      'off': entry.bundleOffset,
      'length': entry.length,
    };

BundleEntryRow _entryFromJson(Map<String, Object?> json) => BundleEntryRow(
      versionId: _string(json, 'version'),
      bundleId: _string(json, 'bundle'),
      bundleOffset: _nonNegativeInt(json, 'off'),
      length: _nonNegativeInt(json, 'length'),
    );

List<Object?> _optionalList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return const <Object?>[];
  if (value is List<Object?>) return value;
  throw MetadataFormatError('missing list "$key"');
}

Map<String, Object?> _nodeToJson(OrbitNode node) => {
      'id': node.id,
      'parent': node.parentId,
      'name': node.name,
      'kind': node.kind.index,
      'created': _clockToJson(node.createdClock),
      'updated': _clockToJson(node.updatedClock),
      if (node.deletedClock != null)
        'deleted': _clockToJson(node.deletedClock!),
    };

OrbitNode _nodeFromJson(Map<String, Object?> json) {
  final kindIndex = _int(json, 'kind');
  if (kindIndex < 0 || kindIndex >= NodeKind.values.length) {
    throw const MetadataFormatError('unknown node kind');
  }
  final deleted = json['deleted'];
  return OrbitNode(
    id: _string(json, 'id'),
    parentId: _optionalString(json, 'parent'),
    name: _string(json, 'name'),
    kind: NodeKind.values[kindIndex],
    createdClock: _clockFromJson(json['created']),
    updatedClock: _clockFromJson(json['updated']),
    deletedClock: deleted == null ? null : _clockFromJson(deleted),
  );
}

Map<String, Object?> _versionToJson(VersionWithParts entry) {
  final version = entry.version;
  return {
    'id': version.id,
    'node': version.nodeId,
    'size': version.size,
    'block': version.blockSize,
    'partBlock': version.partBlockCount,
    'total': version.totalBlocks,
    'key': base64Encode(version.wrappedFileKey),
    'dedup': version.dedupHash,
    'clock': _clockToJson(version.createdClock),
    'parts': [
      for (final part in entry.parts)
        {
          'n': part.partNumber,
          'chat': part.chatId,
          'msg': part.messageId,
          'rfile': part.remoteFileId,
          'runique': part.remoteUniqueId,
          'off': part.offset,
          'size': part.size,
          'blocks': part.blockCount,
        },
    ],
  };
}

VersionWithParts _versionFromJson(Map<String, Object?> json) {
  final wrappedKey = _base64(json, 'key');
  // XChaCha20-Poly1305 wrapped 32-byte key: nonce (24) + key (32) + tag (16).
  if (wrappedKey.length != 72) {
    throw const MetadataFormatError('wrappedFileKey must be 72 bytes');
  }
  final version = FileVersion(
    id: _string(json, 'id'),
    nodeId: _string(json, 'node'),
    size: _nonNegativeInt(json, 'size'),
    blockSize: _positiveInt(json, 'block'),
    partBlockCount: _positiveInt(json, 'partBlock'),
    totalBlocks: _positiveInt(json, 'total'),
    wrappedFileKey: wrappedKey,
    dedupHash: _string(json, 'dedup'),
    createdClock: _clockFromJson(json['clock']),
  );
  return VersionWithParts(
    version: version,
    parts: [
      for (final raw in _list(json, 'parts'))
        _partFromJson(version.id, _object(raw, 'part')),
    ],
  );
}

PartRef _partFromJson(String versionId, Map<String, Object?> json) => PartRef(
      versionId: versionId,
      partNumber: _positiveInt(json, 'n'),
      chatId: _string(json, 'chat'),
      messageId: _int(json, 'msg'),
      remoteFileId: _string(json, 'rfile'),
      remoteUniqueId: _string(json, 'runique'),
      offset: _nonNegativeInt(json, 'off'),
      size: _nonNegativeInt(json, 'size'),
      blockCount: _nonNegativeInt(json, 'blocks'),
    );

List<Object> _clockToJson(HybridClock clock) => [
      clock.physicalMillis,
      clock.counter,
      clock.deviceId,
    ];

HybridClock _clockFromJson(Object? raw) {
  if (raw is! List || raw.length != 3) {
    throw const MetadataFormatError('clock must be three items');
  }
  final physical = raw[0];
  final counter = raw[1];
  final device = raw[2];
  if (physical is! int || counter is! int || device is! String) {
    throw const MetadataFormatError('clock items are not typed');
  }
  if (physical < 0 || counter < 0) {
    throw const MetadataFormatError('clock values must not be negative');
  }
  return HybridClock(
    physicalMillis: physical,
    counter: counter,
    deviceId: device,
  );
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw MetadataFormatError('missing string "$key"');
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null || value is String) return value as String?;
  throw MetadataFormatError('"$key" is not a string');
}

int _int(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw MetadataFormatError('missing int "$key"');
}

int _nonNegativeInt(Map<String, Object?> json, String key) {
  final value = _int(json, key);
  if (value < 0) {
    throw MetadataFormatError('"$key" must not be negative');
  }
  return value;
}

int _positiveInt(Map<String, Object?> json, String key) {
  final value = _int(json, key);
  if (value <= 0) {
    throw MetadataFormatError('"$key" must be positive');
  }
  return value;
}

List<Object?> _list(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is List<Object?>) return value;
  throw MetadataFormatError('missing list "$key"');
}

Map<String, Object?> _object(Object? raw, String label) {
  if (raw is Map<String, dynamic>) return raw;
  throw MetadataFormatError('$label is not an object');
}

Uint8List _base64(Map<String, Object?> json, String key) {
  try {
    return Uint8List.fromList(base64Decode(_string(json, key)));
  } on FormatException {
    throw MetadataFormatError('"$key" is not valid base64');
  }
}
