import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../core_models/models.dart';

part 'database.g.dart';

@DataClassName('NodeRow')
@TableIndex(name: 'nodes_parent_id', columns: {#parentId})
@TableIndex(name: 'nodes_name', columns: {#name})
class Nodes extends Table {
  TextColumn get id => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get name => text()();
  IntColumn get kind => integer()();
  IntColumn get createdPhysical => integer()();
  IntColumn get createdCounter => integer()();
  TextColumn get createdDevice => text()();
  IntColumn get updatedPhysical => integer()();
  IntColumn get updatedCounter => integer()();
  TextColumn get updatedDevice => text()();
  IntColumn get deletedPhysical => integer().nullable()();
  IntColumn get deletedCounter => integer().nullable()();
  TextColumn get deletedDevice => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('FileVersionRow')
class FileVersions extends Table {
  TextColumn get id => text()();
  TextColumn get nodeId => text()();
  IntColumn get size => integer()();
  IntColumn get blockSize => integer()();
  IntColumn get partBlockCount => integer()();
  IntColumn get totalBlocks => integer()();
  BlobColumn get wrappedFileKey => blob()();
  TextColumn get dedupHash => text()();
  IntColumn get createdPhysical => integer()();
  IntColumn get createdCounter => integer()();
  TextColumn get createdDevice => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PartRow')
class Parts extends Table {
  TextColumn get id => text()();
  TextColumn get versionId => text()();
  IntColumn get partNumber => integer()();
  TextColumn get chatId => text()();
  IntColumn get messageId => integer()();
  TextColumn get remoteFileId => text()();
  TextColumn get remoteUniqueId => text()();
  IntColumn get offset => integer()();
  IntColumn get size => integer()();
  IntColumn get blockCount => integer()();
  TextColumn get bundleId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BundleRow')
class Bundles extends Table {
  TextColumn get id => text()();
  IntColumn get size => integer()();
  IntColumn get blockSize => integer()();
  IntColumn get totalBlocks => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BundleEntryRow')
class BundleEntries extends Table {
  TextColumn get versionId => text()();
  TextColumn get bundleId => text()();
  IntColumn get bundleOffset => integer()();
  IntColumn get length => integer()();

  @override
  Set<Column> get primaryKey => {versionId, bundleId};
}

@DataClassName('OpRow')
class Ops extends Table {
  TextColumn get id => text()();
  IntColumn get physical => integer()();
  IntColumn get counter => integer()();
  TextColumn get deviceId => text()();
  IntColumn get kind => integer()();
  BlobColumn get payload => blob()();
  IntColumn get appliedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('JobRow')
class Jobs extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  IntColumn get state => integer()();
  TextColumn get payload => text()();
  IntColumn get attempts => integer()();
  IntColumn get nextRunAt => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CacheBlockRow')
class CacheBlocks extends Table {
  TextColumn get partId => text()();
  IntColumn get blockIndex => integer()();
  TextColumn get filePath => text()();
  IntColumn get size => integer()();
  IntColumn get lastAccessedAt => integer()();

  @override
  Set<Column> get primaryKey => {partId, blockIndex};
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

class VersionWithParts {
  const VersionWithParts({required this.version, required this.parts});

  final FileVersion version;
  final List<PartRef> parts;
}

@DriftDatabase(
  tables: [
    Nodes,
    FileVersions,
    Parts,
    Bundles,
    BundleEntries,
    Ops,
    Jobs,
    CacheBlocks,
    Settings,
  ],
)
class OrbitDatabase extends _$OrbitDatabase {
  OrbitDatabase(super.executor);

  factory OrbitDatabase.memory() => OrbitDatabase(NativeDatabase.memory());

  factory OrbitDatabase.at(File file) => OrbitDatabase(NativeDatabase(file));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final statement in _ftsStatements) {
            await customStatement(statement);
          }
        },
      );

  Future<List<NodeRow>> childrenOf(String? parentId) {
    final filter = parentId == null ? 'parent_id IS NULL' : 'parent_id = ?';
    return customSelect(
      'SELECT * FROM nodes WHERE $filter AND deleted_physical IS NULL '
      'ORDER BY kind ASC, name COLLATE NOCASE ASC, id ASC',
      variables: parentId == null ? const [] : [Variable.withString(parentId)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
  }

  Stream<List<NodeRow>> watchChildrenOf(String? parentId) {
    final filter = parentId == null ? 'parent_id IS NULL' : 'parent_id = ?';
    return customSelect(
      'SELECT * FROM nodes WHERE $filter AND deleted_physical IS NULL '
      'ORDER BY kind ASC, name COLLATE NOCASE ASC, id ASC',
      variables: parentId == null ? const [] : [Variable.withString(parentId)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).watch();
  }

  /// Every visible file, newest first. Feeds the Recent tab without a second
  /// per-row query. Files under a trashed folder stay out, matching the walk
  /// that export uses.
  Stream<List<NodeRow>> watchRecentFiles() {
    return customSelect(
      'WITH RECURSIVE live(id) AS ('
      'SELECT id FROM nodes WHERE parent_id IS NULL '
      'AND deleted_physical IS NULL '
      'UNION SELECT n.id FROM nodes n JOIN live l ON n.parent_id = l.id '
      'WHERE n.deleted_physical IS NULL) '
      'SELECT * FROM nodes WHERE kind = ? AND deleted_physical IS NULL '
      'AND id IN (SELECT id FROM live) '
      'ORDER BY updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC',
      variables: [Variable.withInt(NodeKind.fileNode.index)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).watch();
  }

  /// Live child counts for the given folders in one grouped query.
  Stream<Map<String, int>> watchChildCountsOf(List<String> parentIds) {
    if (parentIds.isEmpty) {
      return Stream<Map<String, int>>.value(const <String, int>{});
    }
    final placeholders = List.filled(parentIds.length, '?').join(', ');
    return customSelect(
      'SELECT parent_id, COUNT(*) AS child_count FROM nodes '
      'WHERE parent_id IN ($placeholders) AND deleted_physical IS NULL '
      'GROUP BY parent_id',
      variables: [for (final id in parentIds) Variable.withString(id)],
      readsFrom: {nodes},
    ).watch().map((rows) {
      final counts = {for (final id in parentIds) id: 0};
      for (final row in rows) {
        counts[row.read<String>('parent_id')] = row.read<int>('child_count');
      }
      return counts;
    });
  }

  /// Size of the newest stored version per node, in one query.
  Stream<Map<String, int>> watchLatestSizesOf(List<String> nodeIds) {
    if (nodeIds.isEmpty) {
      return Stream<Map<String, int>>.value(const <String, int>{});
    }
    final placeholders = List.filled(nodeIds.length, '?').join(', ');
    return customSelect(
      'SELECT fv.node_id AS node_id, fv.size AS size FROM file_versions fv '
      'JOIN (SELECT node_id, MAX(created_physical) AS newest '
      'FROM file_versions GROUP BY node_id) latest '
      'ON latest.node_id = fv.node_id AND latest.newest = fv.created_physical '
      'WHERE fv.node_id IN ($placeholders)',
      variables: [for (final id in nodeIds) Variable.withString(id)],
      readsFrom: {nodes, fileVersions},
    ).watch().map((rows) {
      return {
        for (final row in rows)
          row.read<String>('node_id'): row.read<int>('size'),
      };
    });
  }

  /// FTS5 prefix search. Embedded quotes are doubled so user input cannot
  /// change the query grammar; the trailing star makes the last token a prefix.
  Future<List<NodeRow>> searchByName(String prefix) async {
    final term = prefix.trim();
    if (term.isEmpty) return const <NodeRow>[];
    final query = '"${term.replaceAll('"', '""')}"*';
    return customSelect(
      'SELECT n.* FROM nodes n '
      'JOIN nodes_fts f ON f.rowid = n.rowid '
      'WHERE nodes_fts MATCH ? AND n.deleted_physical IS NULL '
      'ORDER BY n.kind ASC, n.name COLLATE NOCASE ASC, n.id ASC',
      variables: [Variable.withString(query)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
  }

  Future<void> saveNode(OrbitNode node) =>
      into(nodes).insertOnConflictUpdate(_nodeCompanion(node));

  Future<void> deleteNode(String id) =>
      (delete(nodes)..where((row) => row.id.equals(id))).go();

  Future<void> saveVersion(FileVersion version, List<PartRef> refs) {
    return transaction(() async {
      await into(fileVersions)
          .insertOnConflictUpdate(_versionCompanion(version));
      await (delete(parts)..where((row) => row.versionId.equals(version.id)))
          .go();
      await batch((b) {
        for (final ref in refs) {
          b.insert(
            parts,
            _partCompanion(version.id, ref),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
    });
  }

  Future<VersionWithParts?> versionWithParts(String versionId) async {
    final row = await (select(fileVersions)
          ..where((table) => table.id.equals(versionId)))
        .getSingleOrNull();
    if (row == null) return null;
    return VersionWithParts(
      version: _toVersion(row),
      parts: await _partsForVersion(versionId),
    );
  }

  Future<List<VersionWithParts>> allVersionsWithParts() async {
    final rows = await select(fileVersions).get();
    return [
      for (final row in rows)
        VersionWithParts(
          version: _toVersion(row),
          parts: await _partsForVersion(row.id),
        ),
    ];
  }

  Future<List<OrbitNode>> allNodes() async =>
      (await select(nodes).get()).map(_toNode).toList();

  Future<void> saveSnapshotState({
    required Iterable<OrbitNode> snapshotNodes,
    required Iterable<VersionWithParts> versions,
  }) {
    return transaction(() async {
      for (final node in snapshotNodes) {
        await saveNode(node);
      }
      for (final entry in versions) {
        await saveVersion(entry.version, entry.parts);
      }
    });
  }

  Future<void> saveNodes(Iterable<OrbitNode> values) async {
    await batch((b) {
      for (final node in values) {
        b.insertAllOnConflictUpdate(nodes, [_nodeCompanion(node)]);
      }
    });
  }

  Future<List<PartRef>> _partsForVersion(String versionId) async {
    final rows = await (select(parts)
          ..where((table) => table.versionId.equals(versionId))
          ..orderBy([(table) => OrderingTerm.asc(table.partNumber)]))
        .get();
    return rows.map(_toPart).toList();
  }

  /// Persists a transfer job. Its state column holds [JobState.index].
  Future<void> saveJob(JobRow job) => into(jobs).insertOnConflictUpdate(job);

  Future<void> updateJob(JobRow job) => into(jobs).insertOnConflictUpdate(job);

  Future<void> deleteJob(String id) =>
      (delete(jobs)..where((row) => row.id.equals(id))).go();

  Future<List<JobRow>> jobsNow() => _orderedJobs().get();

  Stream<List<JobRow>> watchJobs() => _orderedJobs().watch();

  SimpleSelectStatement<$JobsTable, JobRow> _orderedJobs() => select(jobs)
    ..orderBy([
      (row) => OrderingTerm.asc(row.createdAt),
      (row) => OrderingTerm.asc(row.id),
    ]);
}

NodesCompanion _nodeCompanion(OrbitNode node) => NodesCompanion.insert(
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
      deletedPhysical: Value(node.deletedClock?.physicalMillis),
      deletedCounter: Value(node.deletedClock?.counter),
      deletedDevice: Value(node.deletedClock?.deviceId),
    );

FileVersionsCompanion _versionCompanion(FileVersion version) =>
    FileVersionsCompanion.insert(
      id: version.id,
      nodeId: version.nodeId,
      size: version.size,
      blockSize: version.blockSize,
      partBlockCount: version.partBlockCount,
      totalBlocks: version.totalBlocks,
      wrappedFileKey: version.wrappedFileKey,
      dedupHash: version.dedupHash,
      createdPhysical: version.createdClock.physicalMillis,
      createdCounter: version.createdClock.counter,
      createdDevice: version.createdClock.deviceId,
    );

PartsCompanion _partCompanion(String versionId, PartRef part) =>
    PartsCompanion.insert(
      id: '$versionId:${part.partNumber}',
      versionId: versionId,
      partNumber: part.partNumber,
      chatId: part.chatId,
      messageId: part.messageId,
      remoteFileId: part.remoteFileId,
      remoteUniqueId: part.remoteUniqueId,
      offset: part.offset,
      size: part.size,
      blockCount: part.blockCount,
    );

OrbitNode _toNode(NodeRow row) {
  final deletedPhysical = row.deletedPhysical;
  return OrbitNode(
    id: row.id,
    parentId: row.parentId,
    name: row.name,
    kind: NodeKind.values[row.kind],
    createdClock: HybridClock(
      physicalMillis: row.createdPhysical,
      counter: row.createdCounter,
      deviceId: row.createdDevice,
    ),
    updatedClock: HybridClock(
      physicalMillis: row.updatedPhysical,
      counter: row.updatedCounter,
      deviceId: row.updatedDevice,
    ),
    deletedClock: deletedPhysical == null
        ? null
        : HybridClock(
            physicalMillis: deletedPhysical,
            counter: row.deletedCounter!,
            deviceId: row.deletedDevice!,
          ),
  );
}

FileVersion _toVersion(FileVersionRow row) => FileVersion(
      id: row.id,
      nodeId: row.nodeId,
      size: row.size,
      blockSize: row.blockSize,
      partBlockCount: row.partBlockCount,
      totalBlocks: row.totalBlocks,
      wrappedFileKey: row.wrappedFileKey,
      dedupHash: row.dedupHash,
      createdClock: HybridClock(
        physicalMillis: row.createdPhysical,
        counter: row.createdCounter,
        deviceId: row.createdDevice,
      ),
    );

PartRef _toPart(PartRow row) => PartRef(
      versionId: row.versionId,
      partNumber: row.partNumber,
      chatId: row.chatId,
      messageId: row.messageId,
      remoteFileId: row.remoteFileId,
      remoteUniqueId: row.remoteUniqueId,
      offset: row.offset,
      size: row.size,
      blockCount: row.blockCount,
    );

const _ftsStatements = <String>[
  "CREATE VIRTUAL TABLE IF NOT EXISTS nodes_fts USING fts5("
      "name, content='nodes', content_rowid='rowid')",
  'CREATE TRIGGER IF NOT EXISTS nodes_ai AFTER INSERT ON nodes BEGIN '
      'INSERT INTO nodes_fts(rowid, name) VALUES (new.rowid, new.name); END',
  'CREATE TRIGGER IF NOT EXISTS nodes_ad AFTER DELETE ON nodes BEGIN '
      'INSERT INTO nodes_fts(nodes_fts, rowid, name) '
      "VALUES ('delete', old.rowid, old.name); END",
  'CREATE TRIGGER IF NOT EXISTS nodes_au AFTER UPDATE ON nodes BEGIN '
      'INSERT INTO nodes_fts(nodes_fts, rowid, name) '
      "VALUES ('delete', old.rowid, old.name); "
      'INSERT INTO nodes_fts(rowid, name) VALUES (new.rowid, new.name); END',
];
