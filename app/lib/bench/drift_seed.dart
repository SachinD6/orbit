import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:sqlite3/open.dart' show OperatingSystem, open;

import '../core_models/file_kinds.dart';
import '../core_models/models.dart';
import '../db/database.dart';
import 'synthetic_index.dart';

const String benchRootId = 'n0';
const String benchWideFolderId = 'wide-folder';
const int benchSeedChunkSize = 5000;

/// Direct children of the deep wide folder for a [nodeCount] tree. Scales
/// with the tree and caps at the 100,000 child folder the 1M target names.
int wideChildrenFor(int nodeCount) => min(100000, max(0, nodeCount ~/ 10));

class DriftSeedResult {
  const DriftSeedResult({
    required this.inserted,
    required this.fanOut,
    required this.wideChildren,
    required this.seed,
    required this.elapsedMs,
    required this.batchSize,
    required this.wideFolderId,
    required this.sampleNames,
  });

  final int inserted;
  final int fanOut;
  final int wideChildren;
  final int seed;
  final double elapsedMs;
  final int batchSize;
  final String wideFolderId;

  /// Names of seeded wide-folder children, spread across the child range.
  /// Benchmarks derive search prefixes from these so hits are guaranteed.
  final List<String> sampleNames;
}

/// Writes a deterministic tree of [nodeCount] nodes into [db] with batched
/// inserts. FTS triggers fire per row, as they do for app writes. Nodes are
/// generated lazily in chunks, so seeding 1M rows does not retain the tree.
Future<DriftSeedResult> seedDriftDatabase(
  OrbitDatabase db, {
  required int nodeCount,
  required int fanOut,
  int seed = 42,
  int? wideChildren,
  int chunkSize = benchSeedChunkSize,
}) async {
  if (nodeCount < 4) {
    throw ArgumentError.value(nodeCount, 'nodeCount', 'at least 4');
  }
  if (fanOut <= 0) throw ArgumentError.value(fanOut, 'fanOut');
  if (chunkSize <= 0) throw ArgumentError.value(chunkSize, 'chunkSize');
  final wide =
      (wideChildren ?? wideChildrenFor(nodeCount)).clamp(0, nodeCount - 4);
  final samples = <String>[];
  final stopwatch = Stopwatch()..start();
  var inserted = 0;
  final chunk = <NodesCompanion>[];
  Future<void> flush() async {
    if (chunk.isEmpty) return;
    final rows = List<NodesCompanion>.of(chunk);
    chunk.clear();
    await db.batch((batch) {
      for (final row in rows) {
        batch.insert(db.nodes, row);
      }
    });
    inserted += rows.length;
  }

  for (final node in _benchTree(
    nodeCount: nodeCount,
    fanOut: fanOut,
    seed: seed,
    wideChildren: wide,
    samples: samples,
  )) {
    chunk.add(_nodeCompanion(node));
    if (chunk.length >= chunkSize) await flush();
  }
  await flush();
  stopwatch.stop();
  return DriftSeedResult(
    inserted: inserted,
    fanOut: fanOut,
    wideChildren: wide,
    seed: seed,
    elapsedMs: stopwatch.elapsedMicroseconds / 1000,
    batchSize: chunkSize,
    wideFolderId: benchWideFolderId,
    sampleNames: List<String>.unmodifiable(samples),
  );
}

NodesCompanion _nodeCompanion(OrbitNode node) {
  final ext = indexedExtensionFor(node.name, node.kind.index);
  return NodesCompanion.insert(
    id: node.id,
    parentId: Value(node.parentId),
    name: node.name,
    kind: node.kind.index,
    createdPhysical: node.createdClock.physicalMillis,
    createdCounter: node.createdClock.counter,
    createdDevice: node.createdClock.deviceId,
    updatedPhysical: node.updatedClock.physicalMillis,
    updatedCounter: node.updatedClock.counter,
    updatedDevice: node.updatedClock.deviceId,
    ext: Value(ext),
    category: Value(categoryIndexForNode(ext, node.kind.index)),
  );
}

Iterable<OrbitNode> _benchTree({
  required int nodeCount,
  required int fanOut,
  required int seed,
  required int wideChildren,
  required List<String> samples,
}) sync* {
  final builder = _TreeBuilder(XorShift32(seed));
  yield* builder.chain();
  yield* builder.wideChildren(wideChildren, samples);
  yield* builder.remainder(
    count: nodeCount - 4 - wideChildren,
    fanOut: fanOut,
  );
}

class _TreeBuilder {
  _TreeBuilder(this._random);

  final XorShift32 _random;
  int _ordinal = 0;

  OrbitNode make({
    required String id,
    required String? parentId,
    required String name,
    required NodeKind kind,
  }) {
    final clock = HybridClock(
      physicalMillis: 1700000000000 + _ordinal,
      counter: _ordinal,
      deviceId: 'bench-drift',
    );
    _ordinal++;
    return OrbitNode(
      id: id,
      parentId: parentId,
      name: name,
      kind: kind,
      createdClock: clock,
      updatedClock: clock,
    );
  }

  String word() =>
      syntheticNameWords[_random.nextInt(syntheticNameWords.length)];

  Iterable<OrbitNode> chain() sync* {
    yield make(
      id: benchRootId,
      parentId: null,
      name: 'root',
      kind: NodeKind.folder,
    );
    yield make(
      id: 'deep-1',
      parentId: benchRootId,
      name: 'deep-1',
      kind: NodeKind.folder,
    );
    yield make(
      id: 'deep-2',
      parentId: 'deep-1',
      name: 'deep-2',
      kind: NodeKind.folder,
    );
    yield make(
      id: benchWideFolderId,
      parentId: 'deep-2',
      name: 'wide-folder',
      kind: NodeKind.folder,
    );
  }

  Iterable<OrbitNode> wideChildren(int count, List<String> samples) sync* {
    if (count == 0) {
      samples.addAll(const ['root', 'deep-1', 'wide-folder']);
      return;
    }
    // Indexes at or past 1000 keep a drop-last-character prefix selective:
    // the sampled node always matches itself, and hit counts stay small.
    final sampleIndexes = <int>{
      for (final index in [1000, 12345, count ~/ 2, count - 1])
        if (index >= 0 && index < count) index,
    };
    for (var i = 0; i < count; i++) {
      final name = '${word()}-$i';
      if (sampleIndexes.contains(i)) samples.add(name);
      yield make(
        id: 'w$i',
        parentId: benchWideFolderId,
        name: name,
        kind: i % 5 == 0 ? NodeKind.folder : NodeKind.fileNode,
      );
    }
  }

  Iterable<OrbitNode> remainder({
    required int count,
    required int fanOut,
  }) sync* {
    var remaining = count;
    var seq = 1;
    final queue = <String>[benchRootId, 'deep-1', 'deep-2'];
    var head = 0;
    while (remaining > 0 && head < queue.length) {
      final parentId = queue[head++];
      for (var child = 0; child < fanOut && remaining > 0; child++) {
        final idNumber = seq++;
        final kind = _childKind(child);
        final node = make(
          id: 'n$idNumber',
          parentId: parentId,
          name: '${word()}-$idNumber',
          kind: kind,
        );
        if (kind == NodeKind.folder) queue.add(node.id);
        remaining--;
        yield node;
      }
    }
  }

  NodeKind _childKind(int childIndex) {
    if (childIndex == 0) return NodeKind.folder;
    return _random.nextInt(5) == 0 ? NodeKind.fileNode : NodeKind.folder;
  }
}

bool _benchCipherInstalled = false;

String? _hostLibraryPath() {
  final fromEnv = Platform.environment['ORBIT_SQLCIPHER_LIB'];
  if (fromEnv != null && File(fromEnv).existsSync()) return fromEnv;
  const candidates = [
    'build/sqlcipher_host/libsqlcipher.so',
    '/usr/lib/libsqlcipher.so',
    '/usr/local/lib/libsqlcipher.so',
    '/usr/lib/x86_64-linux-gnu/libsqlcipher.so',
    '/usr/lib/x86_64-linux-gnu/libsqlcipher.so.0',
    '/usr/lib/aarch64-linux-gnu/libsqlcipher.so',
    '/usr/lib/aarch64-linux-gnu/libsqlcipher.so.0',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

/// Loads a host SQLCipher library for the file-backed benchmark on Linux,
/// mirroring test/sqlcipher_host.dart. Must run before the first sqlite3
/// call in the process. Returns false when no library is found, so the
/// caller can skip the file lines instead of measuring plain SQLite.
bool ensureBenchSqlCipher() {
  if (_benchCipherInstalled) return true;
  if (!Platform.isLinux) return false;
  final path = _hostLibraryPath();
  if (path == null) return false;
  try {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open(path),
    );
    _benchCipherInstalled = true;
    return true;
  } on Object {
    return false;
  }
}
