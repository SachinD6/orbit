import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'cipher_loader_stub.dart'
    if (dart.library.ui) 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart'
    show openCipherOnAndroid;
import 'package:sqlite3/open.dart' show OperatingSystem, open;
import 'package:sqlite3/sqlite3.dart' show Database, sqlite3;

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';

part 'database.g.dart';

/// Opening or converting the local database failed in a way the bootstrap
/// failure screen can show. Messages never contain key material.
class DatabaseEncryptionError implements Exception {
  const DatabaseEncryptionError(this.message);

  final String message;

  @override
  String toString() => 'DatabaseEncryptionError: $message';
}

/// The SQLCipher key for [masterKey], as 64 lowercase hex characters.
///
/// Derivation is [deriveOrbitKey] with the label `database`, so the database
/// key differs from the master key and from every other derived key.
/// SQLCipher accepts a passphrase, which it stretches with PBKDF2, or a raw
/// key written as a hex blob literal, `x'<hex>'`. The raw form is used (see
/// [_keySetup]) because the derived bytes already are a full entropy 32 byte
/// key, which removes passphrase and PBKDF2 ambiguity between platforms.
/// Only this derived hex reaches the cipher. The master key itself is never
/// written to disk or logs.
String databaseKeyFor(List<int> masterKey) {
  if (masterKey.length != 32) {
    throw ArgumentError.value(masterKey.length, 'masterKey');
  }
  final derived = deriveOrbitKey(masterKey, 'database');
  return derived.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

@DataClassName('NodeRow')
@TableIndex(name: 'nodes_parent_id', columns: {#parentId})
@TableIndex(name: 'nodes_name', columns: {#name})
@TableIndex(
  name: 'nodes_parent_kind_name',
  columns: {#parentId, #kind, #name},
)
@TableIndex(
  name: 'nodes_kind_updated',
  columns: {#kind, #updatedPhysical, #updatedCounter},
)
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

@DataClassName('ParitySetRow')
class ParitySets extends Table {
  TextColumn get versionId => text()();
  IntColumn get k => integer()();
  IntColumn get parityCount => integer()();
  IntColumn get shardSize => integer()();
  IntColumn get totalSize => integer()();

  @override
  Set<Column> get primaryKey => {versionId};
}

@DataClassName('ParityShardRow')
class ParityShards extends Table {
  TextColumn get versionId => text()();
  IntColumn get shardIndex => integer()();
  TextColumn get path => text()();

  @override
  Set<Column> get primaryKey => {versionId, shardIndex};
}

/// Live node counts across the whole vault for the Library home.
class LibrarySummary {
  const LibrarySummary({
    required this.files,
    required this.folders,
    required this.images,
    required this.videos,
    required this.audio,
    required this.documents,
  });

  final int files;
  final int folders;
  final int images;
  final int videos;
  final int audio;
  final int documents;

  int get other {
    final rest = files - images - videos - audio - documents;
    return rest < 0 ? 0 : rest;
  }
}

class VersionWithParts {
  const VersionWithParts({required this.version, required this.parts});

  final FileVersion version;
  final List<PartRef> parts;
}

/// One member of a bundle stream. [version] is the member file's own
/// version row with no parts of its own. [entry] maps that version id to
/// its offset and length inside the bundle plaintext.
class BundleMember {
  const BundleMember({required this.version, required this.entry});

  final FileVersion version;
  final BundleEntry entry;
}

class VersionParity {
  const VersionParity({required this.set, required this.shardPaths});

  final ParitySetRow set;
  final List<String> shardPaths;
}

const _cursorSep = '\u001f';

/// Encodes [row]'s (kind, name, id) tuple as the cursor for the next
/// [OrbitDatabase.childrenPage] call.
String childrenPageCursorOf(NodeRow row) =>
    '${row.kind}$_cursorSep${row.name}$_cursorSep${row.id}';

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
    ParitySets,
    ParityShards,
  ],
)
class OrbitDatabase extends _$OrbitDatabase {
  OrbitDatabase(super.executor);

  factory OrbitDatabase.memory() {
    _ensureCipherLoader();
    return OrbitDatabase(NativeDatabase.memory());
  }

  /// Opens [file] encrypted with SQLCipher under [databaseKeyHex].
  ///
  /// A plaintext file left by an older build is converted in place first
  /// (see [_migratePlaintext]). A file that is neither empty, plaintext
  /// SQLite, nor a readable SQLCipher database fails through the cipher on
  /// first use.
  factory OrbitDatabase.at(File file, {required String databaseKeyHex}) {
    _checkDatabaseKeyHex(databaseKeyHex);
    _ensureCipherLoader();
    _migratePlaintextFileIfNeeded(file, databaseKeyHex);
    return OrbitDatabase(
      NativeDatabase(file, setup: _keySetup(databaseKeyHex)),
    );
  }

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final statement in _ftsStatements) {
            await customStatement(statement);
          }
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(paritySets);
            await m.createTable(parityShards);
          }
          if (from < 3) {
            await m.createIndex(nodesParentKindName);
            await m.createIndex(nodesKindUpdated);
          }
        },
      );

  Future<List<NodeRow>> childrenOf(String? parentId) {
    final filter = parentId == null ? 'parent_id IS NULL' : 'parent_id = ?';
    return customSelect(
      'SELECT * FROM nodes WHERE $filter AND deleted_physical IS NULL '
      'ORDER BY kind ASC, name ASC, id ASC',
      variables: parentId == null ? const [] : [Variable.withString(parentId)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
  }

  Stream<List<NodeRow>> watchChildrenOf(String? parentId) {
    final filter = parentId == null ? 'parent_id IS NULL' : 'parent_id = ?';
    return customSelect(
      'SELECT * FROM nodes WHERE $filter AND deleted_physical IS NULL '
      'ORDER BY kind ASC, name ASC, id ASC',
      variables: parentId == null ? const [] : [Variable.withString(parentId)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).watch();
  }

  /// One page of children ordered like [childrenOf], after the cursor tuple
  /// in [afterKindNameId] (see [childrenPageCursorOf]; a plain row id also
  /// works and is resolved to its tuple). Cursor paging on (kind, name, id)
  /// rather than OFFSET, so inserts before the cursor do not shift later
  /// pages, and the nodes_parent_kind_name index serves the order.
  Future<List<NodeRow>> childrenPage(
    String? parentId, {
    required int limit,
    required String? afterKindNameId,
  }) async {
    _checkPageLimit(limit);
    final cursor = await _resolveChildrenCursor(afterKindNameId);
    final query = _childrenPageQuery(parentId, limit, cursor);
    return customSelect(
      query.sql,
      variables: query.variables,
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
  }

  /// [childrenPage] as a stream, for the first page plus reloads when the
  /// nodes table changes.
  Stream<List<NodeRow>> watchChildrenPage(
    String? parentId, {
    required int limit,
    String? afterKindNameId,
  }) async* {
    _checkPageLimit(limit);
    final cursor = await _resolveChildrenCursor(afterKindNameId);
    final query = _childrenPageQuery(parentId, limit, cursor);
    yield* customSelect(
      query.sql,
      variables: query.variables,
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).watch();
  }

  void _checkPageLimit(int limit) {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit');
  }

  Future<({int kind, String name, String id})?> _resolveChildrenCursor(
    String? cursor,
  ) async {
    if (cursor == null) return null;
    final firstSep = cursor.indexOf(_cursorSep);
    if (firstSep < 0) {
      final row = await (select(nodes)..where((t) => t.id.equals(cursor)))
          .getSingleOrNull();
      if (row == null) {
        throw ArgumentError.value(cursor, 'afterKindNameId', 'unknown cursor');
      }
      return (kind: row.kind, name: row.name, id: row.id);
    }
    final lastSep = cursor.lastIndexOf(_cursorSep);
    final kind = int.tryParse(cursor.substring(0, firstSep));
    if (lastSep <= firstSep || kind == null) {
      throw ArgumentError.value(cursor, 'afterKindNameId', 'malformed cursor');
    }
    return (
      kind: kind,
      name: cursor.substring(firstSep + 1, lastSep),
      id: cursor.substring(lastSep + 1),
    );
  }

  ({String sql, List<Variable<Object>> variables}) _childrenPageQuery(
    String? parentId,
    int limit,
    ({int kind, String name, String id})? cursor,
  ) {
    final parentFilter =
        parentId == null ? 'parent_id IS NULL' : 'parent_id = ?';
    final variables = <Variable<Object>>[
      if (parentId != null) Variable.withString(parentId),
    ];
    var where = '$parentFilter AND deleted_physical IS NULL';
    if (cursor != null) {
      where += ' AND (kind, name, id) > (?, ?, ?)';
      variables.addAll([
        Variable.withInt(cursor.kind),
        Variable.withString(cursor.name),
        Variable.withString(cursor.id),
      ]);
    }
    variables.add(Variable.withInt(limit));
    return (
      sql: 'SELECT * FROM nodes WHERE $where '
          'ORDER BY kind ASC, name ASC, id ASC LIMIT ?',
      variables: variables,
    );
  }

  /// The newest visible files, newest first, capped at 200. The index on
  /// (kind, updated) serves the order, then each row walks its own parent
  /// chain so files under a trashed folder stay out. The old recursive CTE
  /// walked the whole tree per emission and measured seconds at 1M nodes.
  Stream<List<NodeRow>> watchRecentFiles() {
    final rows = customSelect(
      'SELECT * FROM nodes WHERE kind = ? AND deleted_physical IS NULL '
      'ORDER BY updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC LIMIT 1000',
      variables: [Variable.withInt(NodeKind.fileNode.index)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).watch();
    return rows.asyncMap(_visibleRecent);
  }

  Future<List<NodeRow>> _visibleRecent(List<NodeRow> rows) async {
    final visible = <NodeRow>[];
    for (final row in rows) {
      if (await _hasLiveAncestors(row)) visible.add(row);
      if (visible.length >= 200) break;
    }
    return visible;
  }

  Future<bool> _hasLiveAncestors(NodeRow row) async {
    var parentId = row.parentId;
    final seen = <String>{row.id};
    var depth = 0;
    while (parentId != null && depth < 32) {
      final currentId = parentId;
      if (!seen.add(currentId)) return false;
      final parent = await (select(nodes)
            ..where((table) => table.id.equals(currentId)))
          .getSingleOrNull();
      if (parent == null || parent.deletedPhysical != null) return false;
      parentId = parent.parentId;
      depth++;
    }
    return parentId == null;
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

  /// One-shot live file and folder counts for the Library home. Files under
  /// a trashed folder are excluded through the live ancestor chain.
  Future<LibrarySummary> librarySummary() async {
    String anyOf(String column, Iterable<String> suffixes) => suffixes
        .map((suffix) => "lower($column) LIKE '%$suffix'")
        .join(' OR ');
    String countMatching(Iterable<String> suffixes) =>
        'COALESCE(SUM(CASE WHEN kind = 1 AND (${anyOf('name', suffixes)}) '
        'THEN 1 ELSE 0 END), 0) AS ';
    final row = await customSelect(
      'WITH RECURSIVE live(id) AS ('
      'SELECT id FROM nodes WHERE parent_id IS NULL '
      'AND deleted_physical IS NULL '
      'UNION ALL '
      'SELECT n.id FROM nodes n JOIN live l ON n.parent_id = l.id '
      'WHERE n.deleted_physical IS NULL'
      ') '
      'SELECT '
      'COALESCE(SUM(CASE WHEN kind = 1 THEN 1 ELSE 0 END), 0) AS files, '
      'COALESCE(SUM(CASE WHEN kind = 0 THEN 1 ELSE 0 END), 0) AS folders, '
      '${countMatching(const ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.heic', '.heif'])}images, '
      '${countMatching(const ['.mp4', '.mov', '.mkv', '.webm', '.avi', '.m4v', '.3gp', '.mpg', '.mpeg'])}videos, '
      '${countMatching(const ['.mp3', '.m4a', '.wav', '.aac', '.ogg', '.flac', '.opus', '.amr'])}audio, '
      '${countMatching(const ['.txt', '.md', '.markdown', '.log', '.csv', '.json', '.yaml', '.yml', '.xml', '.pdf', '.doc', '.docx'])}documents '
      'FROM nodes WHERE id IN (SELECT id FROM live)',
    ).getSingle();
    return LibrarySummary(
      files: row.read<int>('files'),
      folders: row.read<int>('folders'),
      images: row.read<int>('images'),
      videos: row.read<int>('videos'),
      audio: row.read<int>('audio'),
      documents: row.read<int>('documents'),
    );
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

  Future<void> saveVersion(FileVersion version, List<PartRef> refs) =>
      _saveVersionRows(version, refs);

  Future<void> _saveVersionRows(
    FileVersion version,
    List<PartRef> refs, {
    String? bundleId,
  }) {
    return transaction(() async {
      await into(fileVersions)
          .insertOnConflictUpdate(_versionCompanion(version));
      await (delete(parts)..where((row) => row.versionId.equals(version.id)))
          .go();
      await batch((b) {
        for (final ref in refs) {
          b.insert(
            parts,
            _partCompanion(version.id, ref, bundleId: bundleId),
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

  /// Saves one bundle stream and every member version in one transaction.
  ///
  /// The bundles row id is the bundle FileVersion id, so bundle_entries and
  /// the bundle part rows all key off that one id. Member versions are
  /// saved with no parts. Their bytes live only in the bundle parts.
  Future<void> saveBundle({
    required FileVersion bundleVersion,
    required List<PartRef> bundleParts,
    required List<BundleMember> members,
  }) {
    return transaction(() async {
      await _saveVersionRows(
        bundleVersion,
        bundleParts,
        bundleId: bundleVersion.id,
      );
      await into(bundles).insertOnConflictUpdate(
        BundlesCompanion.insert(
          id: bundleVersion.id,
          size: bundleVersion.size,
          blockSize: bundleVersion.blockSize,
          totalBlocks: bundleVersion.totalBlocks,
        ),
      );
      for (final member in members) {
        await _saveVersionRows(member.version, const <PartRef>[]);
      }
      await batch((b) {
        for (final member in members) {
          b.insert(
            bundleEntries,
            BundleEntriesCompanion.insert(
              versionId: member.entry.versionId,
              bundleId: bundleVersion.id,
              bundleOffset: member.entry.bundleOffset,
              length: member.entry.length,
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
    });
  }

  /// The bundle entry for one member version, or null when that version is
  /// stored as a plain file.
  Future<BundleEntryRow?> bundleEntryForVersion(String versionId) {
    return (select(bundleEntries)
          ..where((table) => table.versionId.equals(versionId)))
        .getSingleOrNull();
  }

  /// Every member entry of one bundle, in bundle offset order.
  Future<List<BundleEntryRow>> bundleEntriesForBundle(String bundleId) {
    return (select(bundleEntries)
          ..where((table) => table.bundleId.equals(bundleId))
          ..orderBy([(table) => OrderingTerm.asc(table.bundleOffset)]))
        .get();
  }

  /// The bundle FileVersion and its parts, keyed by the bundles row id.
  Future<VersionWithParts?> bundleVersionWithParts(String bundleId) async {
    final row = await (select(bundles)
          ..where((table) => table.id.equals(bundleId)))
        .getSingleOrNull();
    if (row == null) return null;
    return versionWithParts(bundleId);
  }

  /// Replaces the parity set and shard rows for one version. Paths are
  /// stored relative to the vault root that holds the parity files.
  Future<void> saveParitySet({
    required String versionId,
    required int k,
    required int parityCount,
    required int shardSize,
    required int totalSize,
    required List<String> shardPaths,
  }) {
    return transaction(() async {
      await into(paritySets).insertOnConflictUpdate(
        ParitySetsCompanion.insert(
          versionId: versionId,
          k: k,
          parityCount: parityCount,
          shardSize: shardSize,
          totalSize: totalSize,
        ),
      );
      await (delete(parityShards)
            ..where((row) => row.versionId.equals(versionId)))
          .go();
      await batch((b) {
        for (var i = 0; i < shardPaths.length; i++) {
          b.insert(
            parityShards,
            ParityShardsCompanion.insert(
              versionId: versionId,
              shardIndex: i,
              path: shardPaths[i],
            ),
          );
        }
      });
    });
  }

  Future<VersionParity?> parityFor(String versionId) async {
    final set = await (select(paritySets)
          ..where((table) => table.versionId.equals(versionId)))
        .getSingleOrNull();
    if (set == null) return null;
    final rows = await (select(parityShards)
          ..where((table) => table.versionId.equals(versionId))
          ..orderBy([(table) => OrderingTerm.asc(table.shardIndex)]))
        .get();
    return VersionParity(
      set: set,
      shardPaths: [for (final row in rows) row.path],
    );
  }

  Future<List<OrbitNode>> allNodes() async =>
      (await select(nodes).get()).map(_toNode).toList();

  Future<List<BundleRow>> allBundles() => select(bundles).get();

  Future<List<BundleEntryRow>> allBundleEntries() =>
      select(bundleEntries).get();

  Future<void> saveSnapshotState({
    required Iterable<OrbitNode> snapshotNodes,
    required Iterable<VersionWithParts> versions,
    Iterable<BundleRow> bundles = const <BundleRow>[],
    Iterable<BundleEntryRow> entries = const <BundleEntryRow>[],
  }) {
    return transaction(() async {
      for (final node in snapshotNodes) {
        await saveNode(node);
      }
      for (final entry in versions) {
        await saveVersion(entry.version, entry.parts);
      }
      for (final bundle in bundles) {
        await into(this.bundles).insertOnConflictUpdate(
          BundlesCompanion.insert(
            id: bundle.id,
            size: bundle.size,
            blockSize: bundle.blockSize,
            totalBlocks: bundle.totalBlocks,
          ),
        );
      }
      for (final entry in entries) {
        await into(bundleEntries).insertOnConflictUpdate(
          BundleEntriesCompanion.insert(
            versionId: entry.versionId,
            bundleId: entry.bundleId,
            bundleOffset: entry.bundleOffset,
            length: entry.length,
          ),
        );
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

PartsCompanion _partCompanion(
  String versionId,
  PartRef part, {
  String? bundleId,
}) =>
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
      bundleId: Value(bundleId),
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

final _databaseKeyHexPattern = RegExp(r'^[0-9a-f]+$');

void _checkDatabaseKeyHex(String databaseKeyHex) {
  if (databaseKeyHex.length != 64 ||
      !_databaseKeyHexPattern.hasMatch(databaseKeyHex)) {
    throw ArgumentError('databaseKeyHex must be 64 lowercase hex characters');
  }
}

bool _cipherLoaderInstalled = false;

/// Points the sqlite3 loader at SQLCipher on Android, where the default
/// `libsqlite3.so` name does not exist in an APK built with
/// `sqlcipher_flutter_libs`. Other platforms load the bundled cipher through
/// the sqlite3 package defaults. Runs before any database is opened here,
/// and drift opens lazily, so the override always lands first.
void _ensureCipherLoader() {
  if (_cipherLoaderInstalled) return;
  _cipherLoaderInstalled = true;
  if (Platform.isAndroid) {
    open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
  }
}

/// Sets the raw SQLCipher key on every open. Throws when the loaded library
/// has no cipher at all, because plain SQLite silently ignores `PRAGMA key`
/// and would otherwise leave a readable database behind.
DatabaseSetup _keySetup(String databaseKeyHex) {
  return (db) {
    db.execute('PRAGMA key = "x\'$databaseKeyHex\'"');
    if (db.select('PRAGMA cipher_version').isEmpty) {
      throw const DatabaseEncryptionError(
        'SQLCipher is not available on this device',
      );
    }
  };
}

void _migratePlaintextFileIfNeeded(File file, String databaseKeyHex) {
  if (!file.existsSync()) return;
  final length = file.lengthSync();
  if (length == 0) return;
  if (length < 16) {
    throw const DatabaseEncryptionError('The local database file is damaged');
  }
  final raf = file.openSync();
  final List<int> header;
  try {
    header = raf.readSync(16);
  } finally {
    raf.closeSync();
  }
  if (!_isPlaintextSqliteHeader(header)) return;
  _migratePlaintext(file, databaseKeyHex);
}

bool _isPlaintextSqliteHeader(List<int> header) {
  const magic = 'SQLite format 3';
  if (header.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (header[i] != magic.codeUnitAt(i)) return false;
  }
  return true;
}

class _PlainSchema {
  const _PlainSchema({
    required this.tables,
    required this.indexes,
    required this.virtualTables,
    required this.triggers,
    required this.columnsByTable,
    required this.rowidByTable,
    required this.countsByTable,
    required this.userVersion,
  });

  final List<({String name, String sql})> tables;
  final List<({String name, String sql})> indexes;
  final List<({String name, String sql})> virtualTables;
  final List<({String name, String sql})> triggers;
  final Map<String, List<String>> columnsByTable;
  final Map<String, bool> rowidByTable;
  final Map<String, int> countsByTable;
  final int userVersion;
}

_PlainSchema _readPlainSchema(String path) {
  final db = sqlite3.open(path);
  try {
    final virtualNames = <String>{};
    final tables = <({String name, String sql})>[];
    final indexes = <({String name, String sql})>[];
    final virtualTables = <({String name, String sql})>[];
    final triggers = <({String name, String sql})>[];
    final rows = db.select(
      'SELECT type, name, sql FROM sqlite_master '
      'WHERE sql IS NOT NULL ORDER BY rowid',
    );
    for (final row in rows) {
      final entry = (name: row['name'] as String, sql: row['sql'] as String);
      final type = row['type'] as String;
      if (entry.sql.toUpperCase().startsWith('CREATE VIRTUAL TABLE')) {
        virtualTables.add(entry);
        virtualNames.add(entry.name);
      } else if (type == 'table') {
        tables.add(entry);
      } else if (type == 'index') {
        indexes.add(entry);
      } else if (type == 'trigger') {
        triggers.add(entry);
      }
    }
    bool isShadow(String name) =>
        virtualNames.any((v) => name != v && name.startsWith('${v}_'));
    final regular = [
      for (final table in tables)
        if (!isShadow(table.name)) table,
    ];
    final withoutRowid = {
      for (final row in db.select('PRAGMA table_list'))
        if (row['wr'] == 1) row['name'] as String,
    };
    final columnsByTable = <String, List<String>>{};
    final rowidByTable = <String, bool>{};
    final countsByTable = <String, int>{};
    for (final table in regular) {
      columnsByTable[table.name] = [
        for (final row in db.select(
          'PRAGMA table_info(${_quoteLiteral(table.name)})',
        ))
          row['name'] as String,
      ];
      rowidByTable[table.name] = !withoutRowid.contains(table.name);
      countsByTable[table.name] = db
          .select('SELECT COUNT(*) AS c FROM ${_quoteIdent(table.name)}')
          .single
          .values
          .first as int;
    }
    final userVersion =
        db.select('PRAGMA user_version').single.values.first as int;
    return _PlainSchema(
      tables: regular,
      indexes: indexes,
      virtualTables: virtualTables,
      triggers: triggers,
      columnsByTable: columnsByTable,
      rowidByTable: rowidByTable,
      countsByTable: countsByTable,
      userVersion: userVersion,
    );
  } finally {
    db.dispose();
  }
}

/// Converts a plaintext database to SQLCipher in place.
///
/// The plaintext file is attached as `plain_db` (with an empty key, so the
/// cipher does not try to decrypt it with the main key) to a fresh encrypted
/// file, every regular table is copied with its rowids, indexes, FTS virtual
/// tables, and triggers are recreated, and FTS indexes are rebuilt from
/// their content tables. Shadow tables of virtual tables are never copied,
/// since creating the virtual table recreates them. The encrypted file is
/// verified by row count, then replaces the original. Zeroing the plaintext
/// file before the rename is best effort only. On any failure the original
/// file is left untouched and a [DatabaseEncryptionError] is thrown.
void _migratePlaintext(File file, String databaseKeyHex) {
  final tempFile = File('${file.path}.migrating');
  _deleteDatabaseFiles(tempFile);
  Database? encDb;
  try {
    final schema = _readPlainSchema(file.path);
    encDb = sqlite3.open(tempFile.path);
    encDb.execute('PRAGMA key = "x\'$databaseKeyHex\'"');
    if (encDb.select('PRAGMA cipher_version').isEmpty) {
      throw const DatabaseEncryptionError(
        'SQLCipher is not available on this device',
      );
    }
    encDb.execute(
      'ATTACH DATABASE ${_quoteLiteral(file.path)} AS plain_db KEY \'\'',
    );
    for (final table in schema.tables) {
      encDb.execute(table.sql);
    }
    for (final table in schema.tables) {
      encDb.execute(
        _copyStatement(
          table.name,
          schema.columnsByTable[table.name]!,
          schema.rowidByTable[table.name]!,
        ),
      );
    }
    for (final virtual in schema.virtualTables) {
      encDb.execute(virtual.sql);
      if (_isExternalContentFts(virtual.sql)) {
        encDb.execute(
          "INSERT INTO ${_quoteIdent(virtual.name)}"
          "(${_quoteIdent(virtual.name)}) VALUES('rebuild')",
        );
      }
    }
    for (final index in schema.indexes) {
      encDb.execute(index.sql);
    }
    for (final trigger in schema.triggers) {
      encDb.execute(trigger.sql);
    }
    encDb.execute('PRAGMA user_version = ${schema.userVersion}');
    for (final entry in schema.countsByTable.entries) {
      final count = encDb
          .select('SELECT COUNT(*) AS c FROM ${_quoteIdent(entry.key)}')
          .single
          .values
          .first as int;
      if (count != entry.value) {
        throw const DatabaseEncryptionError(
          'The local database could not be encrypted',
        );
      }
    }
    encDb.execute('DETACH DATABASE plain_db');
    encDb.dispose();
    encDb = null;
    _overwriteWithZeros(file);
    _deleteSidecars(file);
    tempFile.renameSync(file.path);
    _deleteSidecars(tempFile);
  } on Object catch (error) {
    encDb?.dispose();
    _deleteDatabaseFiles(tempFile);
    if (error is DatabaseEncryptionError) rethrow;
    throw const DatabaseEncryptionError(
      'The local database could not be encrypted',
    );
  }
}

String _copyStatement(String table, List<String> columns, bool withRowid) {
  final names = [
    if (withRowid) 'rowid',
    ...columns.map(_quoteIdent),
  ].join(', ');
  final selected = [
    if (withRowid) 'rowid',
    ...columns.map(_quoteIdent),
  ].join(', ');
  return 'INSERT INTO main.${_quoteIdent(table)}($names) '
      'SELECT $selected FROM plain_db.${_quoteIdent(table)}';
}

bool _isExternalContentFts(String sql) {
  final upper = sql.toUpperCase();
  return upper.contains('FTS5') && upper.contains('CONTENT=');
}

String _quoteIdent(String name) => '"${name.replaceAll('"', '""')}"';

String _quoteLiteral(String value) => "'${value.replaceAll("'", "''")}'";

const _sidecarSuffixes = ['-journal', '-wal', '-shm'];

void _deleteSidecars(File file) {
  for (final suffix in _sidecarSuffixes) {
    final sidecar = File('${file.path}$suffix');
    if (sidecar.existsSync()) sidecar.deleteSync();
  }
}

void _deleteDatabaseFiles(File file) {
  _deleteSidecars(file);
  if (file.existsSync()) file.deleteSync();
}

/// Best effort scrub of a plaintext database about to be replaced.
void _overwriteWithZeros(File file) {
  try {
    final length = file.lengthSync();
    if (length == 0) return;
    final zeros = List<int>.filled(8192, 0);
    final raf = file.openSync(mode: FileMode.write);
    try {
      var remaining = length;
      while (remaining > 0) {
        final chunk = remaining > zeros.length ? zeros.length : remaining;
        raf.writeFromSync(zeros, 0, chunk);
        remaining -= chunk;
      }
      raf.flushSync();
    } finally {
      raf.closeSync();
    }
  } on Object {
    // Best effort only. The rename below replaces the file either way.
  }
}
