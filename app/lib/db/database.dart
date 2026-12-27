import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'cipher_loader_stub.dart'
    if (dart.library.ui) 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart'
    show openCipherOnAndroid;
import 'package:sqlite3/open.dart' show OperatingSystem, open;
import 'package:sqlite3/sqlite3.dart' show Database, sqlite3;

import '../core_crypto/block_crypto.dart';
import '../core_models/file_kinds.dart';
import '../core_models/models.dart';
import '../ocr/ocr_service.dart' show maxOcrTextChars;
import '../ocr/tagging.dart';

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
  columns: {#parentId, #kind, #name, #id},
)
@TableIndex(
  name: 'nodes_kind_updated',
  columns: {#kind, #updatedPhysical, #updatedCounter, #updatedDevice, #id},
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

  /// Lowercase extension with leading dot for files, empty for folders.
  /// Maintained on every node write so category counts use an index instead
  /// of scanning every row and calling lower(name).
  TextColumn get ext => text().withDefault(const Constant(''))();

  /// Category index for indexed category paging: `-1` for folders, or
  /// [FileCategory.index] (0..4) for files. Nullable so older direct
  /// `NodeRow(...)` constructors in tests stay valid; populated on every write
  /// and backfilled on schema upgrade to v7.
  IntColumn get category => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('FileVersionRow')
@TableIndex(
  name: 'file_versions_node_created',
  columns: {#nodeId, #createdPhysical, #createdCounter, #createdDevice},
)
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
@TableIndex(
  name: 'parts_version_number',
  columns: {#versionId, #partNumber},
)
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

  /// Parsed priority from [payload], stored as a column so queue claiming uses
  /// the `jobs_claim_order` index instead of decoding every job row.
  IntColumn get priority => integer().nullable()();

  /// Whether the job is still staging (`1`) or ready to claim (`0`).
  IntColumn get staging => integer().nullable()();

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

@DataClassName('NodeOcrRow')
class NodeOcr extends Table {
  TextColumn get nodeId => text()();
  TextColumn get versionId => text().nullable()();
  // Named `content` in Dart so the getter does not shadow drift's text()
  // builder; the SQL column stays `text`.
  TextColumn get content => text().named('text')();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {nodeId};
}

extension NodeOcrRowText on NodeOcrRow {
  String get text => content;
}

@DataClassName('NodeTagRow')
@TableIndex(name: 'node_tags_tag', columns: {#tag})
class NodeTags extends Table {
  TextColumn get nodeId => text()();
  TextColumn get tag => text()();
  TextColumn get source => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {nodeId, tag};
}

@DataClassName('FavoriteRow')
class Favorites extends Table {
  TextColumn get nodeId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {nodeId};
}

@DataClassName('HiddenNodeRow')
class HiddenNodes extends Table {
  TextColumn get nodeId => text()();

  @override
  Set<Column> get primaryKey => {nodeId};
}

@DataClassName('RecentSearchRow')
class RecentSearchEntries extends Table {
  @override
  String get tableName => 'recent_searches';

  TextColumn get query => text()();
  IntColumn get usedAt => integer()();

  @override
  Set<Column> get primaryKey => {query};
}

@DataClassName('PlaybackPositionRow')
class PlaybackPositions extends Table {
  TextColumn get nodeId => text()();
  IntColumn get positionMs => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {nodeId};
}

/// One paged folder row with the metadata the Library row shows: child count
/// for folders, newest version size for files. Fetching these with the page
/// removes the separate counts and sizes watchers and their IN lists.
class ChildPageEntry {
  const ChildPageEntry({required this.row, this.childCount, this.size});

  final NodeRow row;
  final int? childCount;
  final int? size;
}

/// One live file row in a category page with its newest version size.
class CategoryFileEntry {
  const CategoryFileEntry({required this.row, this.size});

  final NodeRow row;
  final int? size;
}

/// Monthly count bucket for a category timeline scrollbar/index.
class TimelineMonthBucket {
  const TimelineMonthBucket({
    required this.year,
    required this.month,
    required this.count,
    required this.maxUpdatedPhysical,
    required this.cumulativeOffset,
  });

  final int year;
  final int month;
  final int count;
  final int maxUpdatedPhysical;
  final int cumulativeOffset;
}

/// Live node counts and current-version bytes across the whole vault for
/// the Library home. [apps] and [appsBytes] cover `.apk` files only; they
/// stay part of [other] and [otherBytes], so Apps is an extra lens over
/// that subset rather than its own category.
class LibrarySummary {
  const LibrarySummary({
    required this.files,
    required this.folders,
    required this.images,
    required this.videos,
    required this.audio,
    required this.documents,
    required this.apps,
    required this.imagesBytes,
    required this.videosBytes,
    required this.audioBytes,
    required this.documentsBytes,
    required this.otherBytes,
    required this.appsBytes,
  });

  final int files;
  final int folders;
  final int images;
  final int videos;
  final int audio;
  final int documents;
  final int apps;
  final int imagesBytes;
  final int videosBytes;
  final int audioBytes;
  final int documentsBytes;
  final int otherBytes;
  final int appsBytes;

  int get other {
    final rest = files - images - videos - audio - documents;
    return rest < 0 ? 0 : rest;
  }
}

/// One tag with how many nodes currently carry it.
class TagCount {
  const TagCount({required this.tag, required this.count});

  final String tag;
  final int count;

  int get nodeCount => count;
}

/// One file row with its current version plaintext size.
class StorageFileEntry {
  const StorageFileEntry({required this.row, required this.size});

  final NodeRow row;
  final int size;

  String get id => row.id;
  String get name => row.name;
}

/// Files sharing one dedup hash on their current version.
class DuplicateGroup {
  const DuplicateGroup({
    required this.dedupHash,
    required this.size,
    required this.files,
  });

  final String dedupHash;
  final int size;
  final List<StorageFileEntry> files;

  String get hash => dedupHash;
  int get count => files.length;
  int get wastedBytes => size * (files.length - 1);
  int get reclaimableBytes => wastedBytes;
  List<String> get nodeIds => [for (final file in files) file.row.id];
}

/// Live bytes stored under one top-level folder.
class FolderStorage {
  const FolderStorage({required this.row, required this.bytes});

  final NodeRow row;
  final int bytes;

  String get id => row.id;
  String get name => row.name;
}

/// Storage numbers for the dashboard and duplicate finder. Category and
/// top-level folder bytes cover live files; trash is reported separately.
class StorageSummary {
  const StorageSummary({
    required this.liveBytes,
    required this.trashBytes,
    required this.liveCiphertextBytes,
    required this.trashCiphertextBytes,
    required this.categoryBytes,
    required this.topLevelFolders,
    required this.rootBytes,
    required this.largestFiles,
    required this.duplicateGroups,
  });

  final int liveBytes;
  final int trashBytes;
  final int liveCiphertextBytes;
  final int trashCiphertextBytes;

  /// Live bytes per [FileCategory.name] key, always with all five keys.
  final Map<String, int> categoryBytes;
  final List<FolderStorage> topLevelFolders;
  final int rootBytes;
  final List<StorageFileEntry> largestFiles;
  final List<DuplicateGroup> duplicateGroups;

  int get plaintextBytes => liveBytes + trashBytes;
  int get ciphertextBytes => liveCiphertextBytes + trashCiphertextBytes;
  int get totalBytes => plaintextBytes;
  int get totalPlaintextBytes => plaintextBytes;
  int get totalCiphertextBytes => ciphertextBytes;
  int get livePlaintextBytes => liveBytes;
  int get trashPlaintextBytes => trashBytes;

  int get imagesBytes => categoryBytes['images'] ?? 0;
  int get videosBytes => categoryBytes['videos'] ?? 0;
  int get audioBytes => categoryBytes['audio'] ?? 0;
  int get documentsBytes => categoryBytes['documents'] ?? 0;
  int get otherBytes => categoryBytes['other'] ?? 0;

  Map<String, int> get folderBytes => {
        for (final folder in topLevelFolders) folder.name: folder.bytes,
      };
  Map<String, int> get folderBytesById => {
        for (final folder in topLevelFolders) folder.id: folder.bytes,
      };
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

/// Encodes [row]'s (updatedPhysical, updatedCounter, updatedDevice, id) tuple
/// as a JSON cursor for [OrbitDatabase.categoryFilesPage].
String categoryPageCursorOf(NodeRow row) => jsonEncode([
      row.updatedPhysical,
      row.updatedCounter,
      row.updatedDevice,
      row.id,
    ]);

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
    NodeOcr,
    NodeTags,
    Favorites,
    HiddenNodes,
    RecentSearchEntries,
    PlaybackPositions,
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
    if (Platform.isAndroid) {
      return OrbitDatabase(
        NativeDatabase.createInBackground(
          file,
          setup: _keySetup(databaseKeyHex),
          isolateSetup: _androidCipherIsolateSetup,
        ),
      );
    }
    return OrbitDatabase(
      NativeDatabase(file, setup: _keySetup(databaseKeyHex)),
    );
  }

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final statement in _ftsStatements) {
            await customStatement(statement);
          }
          for (final statement in _partialIndexStatements) {
            await customStatement(statement);
          }
          for (final statement in _performanceIndexStatements) {
            await customStatement(statement);
          }
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(paritySets);
            await m.createTable(parityShards);
          }
          if (from < 4) {
            await m.addColumn(nodes, nodes.ext);
            await _backfillNodeExtensions();
            // v3 indexes lacked trailing tie-break columns. v4 is still
            // unshipped, so replace them in the same step.
            await customStatement(
                'DROP INDEX IF EXISTS nodes_parent_kind_name');
            await customStatement('DROP INDEX IF EXISTS nodes_kind_updated');
            await m.createIndex(nodesParentKindName);
            await m.createIndex(nodesKindUpdated);
            await m.createIndex(fileVersionsNodeCreated);
            await m.createIndex(partsVersionNumber);
            for (final statement in _partialIndexStatements) {
              await customStatement(statement);
            }
          }
          if (from < 5) {
            await m.createTable(nodeOcr);
            await m.createTable(nodeTags);
            await m.createIndex(nodeTagsTag);
          }
          if (from < 6) {
            await m.createTable(favorites);
            await m.createTable(hiddenNodes);
            await m.createTable(recentSearchEntries);
            await m.createTable(playbackPositions);
          }
          if (from < 7) {
            if (!await _tableHasColumn('nodes', 'category')) {
              await m.addColumn(nodes, nodes.category);
            }
            if (!await _tableHasColumn('jobs', 'priority')) {
              await m.addColumn(jobs, jobs.priority);
            }
            if (!await _tableHasColumn('jobs', 'staging')) {
              await m.addColumn(jobs, jobs.staging);
            }
            await _backfillNodeCategories();
            await _backfillJobColumns();
          }
        },
        beforeOpen: (details) async {
          for (final statement in _performanceIndexStatements) {
            await customStatement(statement);
          }
        },
      );

  Future<bool> _tableHasColumn(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    for (final row in rows) {
      if (row.read<String>('name') == column) return true;
    }
    return false;
  }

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

  /// One page of children with folder child counts and file sizes included.
  Future<List<ChildPageEntry>> childrenPageWithMeta(
    String? parentId, {
    required int limit,
    String? afterKindNameId,
    String? beforeKindNameId,
  }) async {
    _checkPageLimit(limit);
    if (afterKindNameId != null && beforeKindNameId != null) {
      throw ArgumentError(
        'cannot combine afterKindNameId and beforeKindNameId',
      );
    }
    final reverse = beforeKindNameId != null;
    final cursor = await _resolveChildrenCursor(
      reverse ? beforeKindNameId : afterKindNameId,
    );
    final query = _childrenPageWithMetaQuery(
      parentId,
      limit,
      cursor,
      reverse: reverse,
    );
    final rows = await customSelect(
      query.sql,
      variables: query.variables,
      readsFrom: {nodes, fileVersions},
    ).get();
    final entries = [for (final row in rows) _childEntryFromRow(row)];
    return reverse ? entries.reversed.toList(growable: false) : entries;
  }

  /// Revalidates live direct children of [parentId] for the given [ids],
  /// returning child counts and file sizes in the same projection as
  /// [childrenPageWithMeta].
  Future<List<ChildPageEntry>> childrenEntriesByIds(
    String? parentId,
    Iterable<String> ids,
  ) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return const <ChildPageEntry>[];
    final parentFilter =
        parentId == null ? 'n.parent_id IS NULL' : 'n.parent_id = ?';
    final out = <ChildPageEntry>[];
    for (var i = 0; i < unique.length; i += _inClauseBatchSize) {
      final end = i + _inClauseBatchSize > unique.length
          ? unique.length
          : i + _inClauseBatchSize;
      final chunk = unique.sublist(i, end);
      final placeholders = List<String>.filled(chunk.length, '?').join(',');
      final variables = <Variable<Object>>[
        if (parentId != null) Variable.withString(parentId),
        for (final id in chunk) Variable.withString(id),
      ];
      final rows = await customSelect(
        'SELECT n.*, '
        'CASE WHEN n.kind = 0 THEN ('
        'SELECT COUNT(*) FROM nodes c '
        'WHERE c.parent_id = n.id AND c.deleted_physical IS NULL'
        ') ELSE NULL END AS child_count, '
        'CASE WHEN n.kind = 1 THEN ('
        'SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
        'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
        'fv.created_device DESC LIMIT 1'
        ') ELSE NULL END AS size '
        'FROM nodes n '
        'WHERE $parentFilter AND n.deleted_physical IS NULL '
        'AND n.id IN ($placeholders)',
        variables: variables,
        readsFrom: {nodes, fileVersions},
      ).get();
      for (final row in rows) {
        out.add(_childEntryFromRow(row));
      }
    }
    return out;
  }

  /// [childrenPageWithMeta] as a stream, for the first page plus reloads when
  /// nodes or file versions change.
  Stream<List<ChildPageEntry>> watchChildrenPageWithMeta(
    String? parentId, {
    required int limit,
    String? afterKindNameId,
  }) async* {
    _checkPageLimit(limit);
    final cursor = await _resolveChildrenCursor(afterKindNameId);
    final query = _childrenPageWithMetaQuery(parentId, limit, cursor);
    yield* customSelect(
      query.sql,
      variables: query.variables,
      readsFrom: {nodes, fileVersions},
    ).map((row) => _childEntryFromRow(row)).watch();
  }

  ChildPageEntry _childEntryFromRow(QueryRow row) => ChildPageEntry(
        row: nodes.map(row.data),
        childCount: row.readNullable<int>('child_count'),
        size: row.readNullable<int>('size'),
      );

  ({String sql, List<Variable<Object>> variables}) _childrenPageWithMetaQuery(
    String? parentId,
    int limit,
    ({int kind, String name, String id})? cursor, {
    bool reverse = false,
  }) {
    final parentFilter =
        parentId == null ? 'n.parent_id IS NULL' : 'n.parent_id = ?';
    final variables = <Variable<Object>>[
      if (parentId != null) Variable.withString(parentId),
    ];
    var where = '$parentFilter AND n.deleted_physical IS NULL';
    if (cursor != null) {
      where += reverse
          ? ' AND (n.kind, n.name, n.id) < (?, ?, ?)'
          : ' AND (n.kind, n.name, n.id) > (?, ?, ?)';
      variables.addAll([
        Variable.withInt(cursor.kind),
        Variable.withString(cursor.name),
        Variable.withString(cursor.id),
      ]);
    }
    variables.add(Variable.withInt(limit));
    final orderBy = reverse
        ? 'n.kind DESC, n.name DESC, n.id DESC'
        : 'n.kind ASC, n.name ASC, n.id ASC';
    return (
      sql: 'SELECT n.*, '
          'CASE WHEN n.kind = 0 THEN ('
          'SELECT COUNT(*) FROM nodes c '
          'WHERE c.parent_id = n.id AND c.deleted_physical IS NULL'
          ') ELSE NULL END AS child_count, '
          'CASE WHEN n.kind = 1 THEN ('
          'SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
          'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
          'fv.created_device DESC LIMIT 1'
          ') ELSE NULL END AS size '
          'FROM nodes n WHERE $where '
          'ORDER BY $orderBy LIMIT ?',
      variables: variables,
    );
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

  static const int _recentPageCandidates = 1000;
  static const int _recentVisibleLimit = 200;
  static const int _recentMaxScan = 10000;

  /// The newest visible files, newest first, capped at 200. Candidates come
  /// from the live (kind, updated) index using keyset cursor continuation;
  /// trashed ancestors are checked in batched levels (a handful of IN queries)
  /// instead of one select per row per level. Extra candidate pages load only
  /// when trashed files hide the first page.
  Stream<List<NodeRow>> watchRecentFiles() {
    final rows = customSelect(
      'SELECT * FROM nodes WHERE kind = ? AND deleted_physical IS NULL '
      'ORDER BY updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC LIMIT $_recentVisibleLimit',
      variables: [Variable.withInt(NodeKind.fileNode.index)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).watch();
    return rows.asyncMap(_visibleRecent);
  }

  Future<List<NodeRow>> _recentCandidatesAfter(
    ({
      int updatedPhysical,
      int updatedCounter,
      String updatedDevice,
      String id,
    }) cursor,
    int limit,
  ) {
    return customSelect(
      'SELECT * FROM nodes WHERE kind = ? AND deleted_physical IS NULL '
      'AND updated_physical <= ? AND ('
      'updated_physical < ? '
      'OR (updated_physical = ? AND updated_counter < ?) '
      'OR (updated_physical = ? AND updated_counter = ? AND updated_device < ?) '
      'OR (updated_physical = ? AND updated_counter = ? AND updated_device = ? AND id > ?)'
      ') '
      'ORDER BY updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC LIMIT ?',
      variables: [
        Variable.withInt(NodeKind.fileNode.index),
        Variable.withInt(cursor.updatedPhysical),
        Variable.withInt(cursor.updatedPhysical),
        Variable.withInt(cursor.updatedPhysical),
        Variable.withInt(cursor.updatedCounter),
        Variable.withInt(cursor.updatedPhysical),
        Variable.withInt(cursor.updatedCounter),
        Variable.withString(cursor.updatedDevice),
        Variable.withInt(cursor.updatedPhysical),
        Variable.withInt(cursor.updatedCounter),
        Variable.withString(cursor.updatedDevice),
        Variable.withString(cursor.id),
        Variable.withInt(limit),
      ],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
  }

  Future<List<NodeRow>> _visibleRecent(List<NodeRow> rows) async {
    final visible = <NodeRow>[];
    var candidates = rows;
    var expectedLimit = _recentVisibleLimit;
    var scanned = 0;
    while (candidates.isNotEmpty) {
      scanned += candidates.length;
      final batch = await _visibleBatch(candidates);
      for (final row in batch) {
        if (visible.length >= _recentVisibleLimit) return visible;
        visible.add(row);
      }
      if (visible.length >= _recentVisibleLimit) return visible;
      if (candidates.length < expectedLimit || scanned >= _recentMaxScan) {
        break;
      }
      final last = candidates.last;
      expectedLimit = _recentPageCandidates;
      candidates = await _recentCandidatesAfter(
        (
          updatedPhysical: last.updatedPhysical,
          updatedCounter: last.updatedCounter,
          updatedDevice: last.updatedDevice,
          id: last.id,
        ),
        expectedLimit,
      );
    }
    return visible;
  }

  Future<List<NodeRow>> _visibleBatch(List<NodeRow> rows) async {
    if (rows.isEmpty) return const <NodeRow>[];
    final alive = List<bool>.filled(rows.length, true);
    final current = [for (final row in rows) row.parentId];
    final seen = [
      for (final row in rows) <String>{row.id}
    ];
    final parents = <String, ({String? parentId, bool deleted})?>{};
    var depth = 0;
    var pending = true;
    while (pending && depth < 32) {
      final missing = <String>{};
      for (var i = 0; i < rows.length; i++) {
        if (!alive[i]) continue;
        final parentId = current[i];
        if (parentId == null) continue;
        if (!seen[i].add(parentId)) {
          alive[i] = false;
          continue;
        }
        if (!parents.containsKey(parentId)) missing.add(parentId);
      }
      if (missing.isNotEmpty) await _loadParents(missing, parents);
      pending = false;
      for (var i = 0; i < rows.length; i++) {
        if (!alive[i]) continue;
        final parentId = current[i];
        if (parentId == null) continue;
        final info = parents[parentId];
        if (info == null || info.deleted) {
          alive[i] = false;
          continue;
        }
        current[i] = info.parentId;
        if (info.parentId != null) pending = true;
      }
      depth++;
    }
    if (depth >= 32) {
      for (var i = 0; i < rows.length; i++) {
        if (alive[i] && current[i] != null) alive[i] = false;
      }
    }
    return [
      for (var i = 0; i < rows.length; i++)
        if (alive[i]) rows[i],
    ];
  }

  Future<void> _loadParents(
    Set<String> ids,
    Map<String, ({String? parentId, bool deleted})?> parents,
  ) async {
    final list = ids.toList(growable: false);
    for (var start = 0; start < list.length; start += 500) {
      final end = start + 500 < list.length ? start + 500 : list.length;
      final chunk = list.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await customSelect(
        'SELECT id, parent_id, deleted_physical FROM nodes '
        'WHERE id IN ($placeholders)',
        variables: [for (final id in chunk) Variable.withString(id)],
        readsFrom: {nodes},
      ).get();
      for (final row in rows) {
        parents[row.read<String>('id')] = (
          parentId: row.readNullable<String>('parent_id'),
          deleted: row.readNullable<int>('deleted_physical') != null,
        );
      }
      for (final id in chunk) {
        parents.putIfAbsent(id, () => null);
      }
    }
  }

  static const int _categoryPageCandidates = 1000;
  static const int _categoryMaxScan = 10000;
  static const int _categoryMaxLimit = 1000;

  /// Live files in one category across the whole vault, newest first, capped
  /// at [limit] visible rows. A null filter (or [FileFilter.all]) returns
  /// every live file. Candidates come from the live `(kind, category, updated)`
  /// index using keyset cursor continuation, and trashed ancestors are filtered
  /// with [_visibleBatch] so files inside trashed folders stay hidden. Sizes
  /// come from the newest version row and update the stream too.
  Stream<List<CategoryFileEntry>> watchCategoryFiles(
    FileFilter? filter, {
    int limit = 500,
  }) {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit');
    final capped = limit > _categoryMaxLimit ? _categoryMaxLimit : limit;
    final query = _categoryFilesQuery(filter, limit: capped);
    final rows = customSelect(
      query.sql,
      variables: query.variables,
      readsFrom: {nodes, fileVersions},
    ).map(_categoryEntryFromRow).watch();
    return rows.asyncMap(
      (candidates) => _visibleCategoryFiles(
        candidates,
        filter,
        capped,
        initialBatchLimit: capped,
        maxScan: _categoryMaxScan,
      ),
    );
  }

  /// Reactive first page for a category, backed by keyset cursor continuation.
  Stream<List<CategoryFileEntry>> watchCategoryFilesFirstPage(
    FileFilter? filter, {
    int limit = 200,
  }) =>
      watchCategoryFiles(filter, limit: limit);

  /// One keyset-paged slice of live files in [filter], ordered newest-first.
  ///
  /// Supply either [afterCursor] (older rows) or [beforeCursor] (newer rows,
  /// returned reversed back to newest-first order), never both. Hidden or
  /// excluded rows are skipped with a bounded candidate scan of
  /// `max(limit * 4, 2000)` rows.
  Future<List<CategoryFileEntry>> categoryFilesPage(
    FileFilter? filter, {
    required int limit,
    String? afterCursor,
    String? beforeCursor,
    int? atOrBeforePhysicalMillis,
    Set<String> excludeIds = const {},
  }) async =>
      (await categoryFilesPageResult(
        filter,
        limit: limit,
        afterCursor: afterCursor,
        beforeCursor: beforeCursor,
        atOrBeforePhysicalMillis: atOrBeforePhysicalMillis,
        excludeIds: excludeIds,
      ))
          .entries;

  /// Keyset-paged slice of live files in [filter] together with explicit
  /// continuation state so exhausting the bounded candidate scan never masquerades
  /// as end-of-data.
  Future<({List<CategoryFileEntry> entries, String? nextCursor, bool hasMore})>
      categoryFilesPageResult(
    FileFilter? filter, {
    required int limit,
    String? afterCursor,
    String? beforeCursor,
    int? atOrBeforePhysicalMillis,
    Set<String> excludeIds = const {},
  }) async {
    _checkPageLimit(limit);
    if (afterCursor != null && beforeCursor != null) {
      throw ArgumentError('cannot combine afterCursor and beforeCursor');
    }
    final after =
        afterCursor == null ? null : _parseCategoryCursor(afterCursor);
    final before =
        beforeCursor == null ? null : _parseCategoryCursor(beforeCursor);
    final maxScan = limit * 4 > 2000 ? limit * 4 : 2000;
    final reverse = before != null;
    final visible = <CategoryFileEntry>[];
    var currentAfter = after;
    var currentBefore = before;
    var scanned = 0;
    var exhausted = false;
    String? scanCursor;

    while (visible.length < limit && scanned < maxScan) {
      final remaining = limit - visible.length;
      final remainingScan = maxScan - scanned;
      var batchLimit = scanned == 0 ? remaining : _categoryPageCandidates;
      if (batchLimit < remaining) batchLimit = remaining;
      if (batchLimit > remainingScan) batchLimit = remainingScan;
      if (batchLimit <= 0) break;

      final query = _categoryFilesQuery(
        filter,
        limit: batchLimit,
        after: currentAfter,
        before: currentBefore,
        atOrBeforePhysicalMillis: atOrBeforePhysicalMillis,
      );
      final rawRows = await customSelect(
        query.sql,
        variables: query.variables,
        readsFrom: {nodes, fileVersions},
      ).get();
      if (rawRows.isEmpty) {
        exhausted = true;
        break;
      }
      final page = [for (final row in rawRows) _categoryEntryFromRow(row)];
      scanned += page.length;

      final alive = await _visibleBatch([for (final e in page) e.row]);
      final aliveIds = {for (final row in alive) row.id};
      var consumedAll = true;
      for (var i = 0; i < page.length; i++) {
        final entry = page[i];
        if (!aliveIds.contains(entry.row.id)) continue;
        if (excludeIds.contains(entry.row.id)) continue;
        visible.add(entry);
        if (visible.length >= limit) {
          consumedAll = i == page.length - 1;
          break;
        }
      }

      if (page.length < batchLimit) {
        if (consumedAll) exhausted = true;
        break;
      }
      final last = page.last.row;
      scanCursor = categoryPageCursorOf(last);
      final nextCursor = (
        updatedPhysical: last.updatedPhysical,
        updatedCounter: last.updatedCounter,
        updatedDevice: last.updatedDevice,
        id: last.id,
      );
      if (reverse) {
        currentBefore = nextCursor;
      } else {
        currentAfter = nextCursor;
      }
    }

    final entries =
        reverse ? visible.reversed.toList(growable: false) : visible;
    final hasMore = !exhausted;
    final nextCursor = hasMore
        ? (entries.isNotEmpty
            ? categoryPageCursorOf(
                reverse ? entries.first.row : entries.last.row)
            : scanCursor)
        : null;
    return (entries: entries, nextCursor: nextCursor, hasMore: hasMore);
  }

  /// Looks up live, non-trashed category entries for [ids] (optionally filtered
  /// by [filter]) in batched queries with latest file sizes included.
  Future<List<CategoryFileEntry>> categoryEntriesByIds(
    Iterable<String> ids, {
    FileFilter? filter,
  }) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return const <CategoryFileEntry>[];
    final categoryIndex = _categoryIndexForFilter(filter);
    final raw = <CategoryFileEntry>[];
    for (var i = 0; i < unique.length; i += _inClauseBatchSize) {
      final end = i + _inClauseBatchSize > unique.length
          ? unique.length
          : i + _inClauseBatchSize;
      final chunk = unique.sublist(i, end);
      final placeholders = List<String>.filled(chunk.length, '?').join(',');
      final variables = <Variable<Object>>[
        Variable.withInt(NodeKind.fileNode.index),
        if (categoryIndex != null) Variable.withInt(categoryIndex),
        for (final id in chunk) Variable.withString(id),
      ];
      final categorySql = categoryIndex == null ? '' : ' AND n.category = ?';
      final rows = await customSelect(
        'SELECT n.*, ('
        'SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
        'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
        'fv.created_device DESC LIMIT 1'
        ') AS size '
        'FROM nodes n '
        'WHERE n.kind = ? AND n.deleted_physical IS NULL$categorySql '
        'AND n.id IN ($placeholders)',
        variables: variables,
        readsFrom: {nodes, fileVersions},
      ).get();
      for (final row in rows) {
        raw.add(_categoryEntryFromRow(row));
      }
    }
    if (raw.isEmpty) return const <CategoryFileEntry>[];
    final alive = await _visibleBatch([for (final entry in raw) entry.row]);
    final aliveIds = {for (final row in alive) row.id};
    return [
      for (final entry in raw)
        if (aliveIds.contains(entry.row.id)) entry,
    ];
  }

  /// Monthly file counts for [filter], ordered newest-first, with
  /// [TimelineMonthBucket.cumulativeOffset] precomputed across visible months.
  /// Subtracts hidden nodes and live descendants of trashed folders without
  /// double counting nodes that appear in both sets.
  Future<List<TimelineMonthBucket>> categoryMonthBuckets(
    FileFilter? filter, {
    required int tzOffsetMillis,
  }) async {
    final categoryIndex = _categoryIndexForFilter(filter);
    final categorySql = categoryIndex == null ? '' : ' AND n.category = ?';
    final totalVars = <Variable<Object>>[
      Variable.withInt(tzOffsetMillis),
      Variable.withInt(NodeKind.fileNode.index),
      if (categoryIndex != null) Variable.withInt(categoryIndex),
    ];
    final rows = await customSelect(
      "SELECT strftime('%Y-%m', (n.updated_physical + ?) / 1000, 'unixepoch') AS ym, "
      'COUNT(*) AS c, MAX(n.updated_physical) AS max_ts '
      'FROM nodes n '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL$categorySql '
      'GROUP BY ym',
      variables: totalVars,
      readsFrom: {nodes},
    ).get();
    if (rows.isEmpty) return const <TimelineMonthBucket>[];

    final counts = <String, ({int count, int maxTs})>{};
    for (final row in rows) {
      final ym = row.readNullable<String>('ym');
      if (ym == null || ym.length != 7) continue;
      counts[ym] = (
        count: row.read<int>('c'),
        maxTs: row.read<int>('max_ts'),
      );
    }

    final hasHidden = (await customSelect(
      'SELECT 1 FROM hidden_nodes LIMIT 1',
      readsFrom: {hiddenNodes},
    ).get())
        .isNotEmpty;
    final hasTrashed = (await customSelect(
      'SELECT 1 FROM nodes WHERE deleted_physical IS NOT NULL LIMIT 1',
      readsFrom: {nodes},
    ).get())
        .isNotEmpty;

    if (hasHidden || hasTrashed) {
      final String excludedSql;
      if (hasHidden && hasTrashed) {
        excludedSql = 'WITH RECURSIVE trashed_desc(id) AS ('
            'SELECT n.id FROM nodes n JOIN nodes t ON n.parent_id = t.id '
            'WHERE t.deleted_physical IS NOT NULL '
            'UNION '
            'SELECT n.id FROM nodes n JOIN trashed_desc d ON n.parent_id = d.id'
            '), excluded(id) AS ('
            'SELECT node_id AS id FROM hidden_nodes '
            'UNION '
            'SELECT id FROM trashed_desc'
            ') '
            "SELECT strftime('%Y-%m', (n.updated_physical + ?) / 1000, 'unixepoch') AS ym, "
            'COUNT(*) AS c FROM nodes n '
            'WHERE n.id IN (SELECT id FROM excluded) '
            'AND n.kind = ? AND n.deleted_physical IS NULL$categorySql '
            'GROUP BY ym';
      } else if (hasHidden) {
        excludedSql =
            "SELECT strftime('%Y-%m', (n.updated_physical + ?) / 1000, 'unixepoch') AS ym, "
            'COUNT(*) AS c FROM nodes n '
            'JOIN hidden_nodes h ON h.node_id = n.id '
            'WHERE n.kind = ? AND n.deleted_physical IS NULL$categorySql '
            'GROUP BY ym';
      } else {
        excludedSql = 'WITH RECURSIVE trashed_desc(id) AS ('
            'SELECT n.id FROM nodes n JOIN nodes t ON n.parent_id = t.id '
            'WHERE t.deleted_physical IS NOT NULL '
            'UNION '
            'SELECT n.id FROM nodes n JOIN trashed_desc d ON n.parent_id = d.id'
            ') '
            "SELECT strftime('%Y-%m', (n.updated_physical + ?) / 1000, 'unixepoch') AS ym, "
            'COUNT(*) AS c FROM nodes n '
            'WHERE n.id IN (SELECT id FROM trashed_desc) '
            'AND n.kind = ? AND n.deleted_physical IS NULL$categorySql '
            'GROUP BY ym';
      }
      final excludedRows = await customSelect(
        excludedSql,
        variables: totalVars,
        readsFrom: {nodes, if (hasHidden) hiddenNodes},
      ).get();
      for (final row in excludedRows) {
        final ym = row.readNullable<String>('ym');
        if (ym == null) continue;
        final existing = counts[ym];
        if (existing == null) continue;
        final next = existing.count - row.read<int>('c');
        if (next <= 0) {
          counts.remove(ym);
        } else {
          counts[ym] = (count: next, maxTs: existing.maxTs);
        }
      }
    }

    final parsed = <({int year, int month, int count, int maxTs})>[];
    for (final entry in counts.entries) {
      if (entry.value.count <= 0) continue;
      final dash = entry.key.indexOf('-');
      if (dash <= 0) continue;
      final year = int.tryParse(entry.key.substring(0, dash));
      final month = int.tryParse(entry.key.substring(dash + 1));
      if (year == null || month == null) continue;
      parsed.add((
        year: year,
        month: month,
        count: entry.value.count,
        maxTs: entry.value.maxTs,
      ));
    }
    parsed.sort((a, b) {
      final byYear = b.year.compareTo(a.year);
      return byYear != 0 ? byYear : b.month.compareTo(a.month);
    });
    final buckets = <TimelineMonthBucket>[];
    var offset = 0;
    for (final item in parsed) {
      buckets.add(
        TimelineMonthBucket(
          year: item.year,
          month: item.month,
          count: item.count,
          maxUpdatedPhysical: item.maxTs,
          cumulativeOffset: offset,
        ),
      );
      offset += item.count;
    }
    return buckets;
  }

  CategoryFileEntry _categoryEntryFromRow(QueryRow row) => CategoryFileEntry(
        row: nodes.map(row.data),
        size: row.readNullable<int>('size'),
      );

  Future<List<CategoryFileEntry>> _visibleCategoryFiles(
    List<CategoryFileEntry> candidates,
    FileFilter? filter,
    int limit, {
    required int initialBatchLimit,
    required int maxScan,
  }) async {
    final visible = <CategoryFileEntry>[];
    var page = candidates;
    var expectedLimit = initialBatchLimit;
    var scanned = 0;
    while (page.isNotEmpty) {
      scanned += page.length;
      final alive = await _visibleBatch([for (final e in page) e.row]);
      final aliveIds = {for (final row in alive) row.id};
      for (final entry in page) {
        if (!aliveIds.contains(entry.row.id)) continue;
        if (visible.length >= limit) return visible;
        visible.add(entry);
      }
      if (visible.length >= limit) return visible;
      if (page.length < expectedLimit || scanned >= maxScan) {
        break;
      }
      final last = page.last.row;
      expectedLimit = _categoryPageCandidates;
      final query = _categoryFilesQuery(
        filter,
        limit: expectedLimit,
        after: (
          updatedPhysical: last.updatedPhysical,
          updatedCounter: last.updatedCounter,
          updatedDevice: last.updatedDevice,
          id: last.id,
        ),
      );
      final rows = await customSelect(
        query.sql,
        variables: query.variables,
        readsFrom: {nodes, fileVersions},
      ).get();
      page = [for (final row in rows) _categoryEntryFromRow(row)];
    }
    return visible;
  }

  int? _categoryIndexForFilter(FileFilter? filter) => switch (filter) {
        null || FileFilter.all => null,
        FileFilter.images => FileCategory.images.index,
        FileFilter.videos => FileCategory.videos.index,
        FileFilter.audio => FileCategory.audio.index,
        FileFilter.documents => FileCategory.documents.index,
        FileFilter.other => FileCategory.other.index,
      };

  ({int updatedPhysical, int updatedCounter, String updatedDevice, String id})
      _parseCategoryCursor(String cursor) {
    final Object? decoded;
    try {
      decoded = jsonDecode(cursor);
    } on FormatException {
      throw ArgumentError.value(cursor, 'cursor', 'malformed cursor');
    }
    if (decoded is! List ||
        decoded.length != 4 ||
        decoded[0] is! int ||
        decoded[1] is! int ||
        decoded[2] is! String ||
        decoded[3] is! String) {
      throw ArgumentError.value(cursor, 'cursor', 'malformed cursor');
    }
    return (
      updatedPhysical: decoded[0] as int,
      updatedCounter: decoded[1] as int,
      updatedDevice: decoded[2] as String,
      id: decoded[3] as String,
    );
  }

  ({String sql, List<Variable<Object>> variables}) _categoryFilesQuery(
    FileFilter? filter, {
    required int limit,
    ({
      int updatedPhysical,
      int updatedCounter,
      String updatedDevice,
      String id,
    })? after,
    ({
      int updatedPhysical,
      int updatedCounter,
      String updatedDevice,
      String id,
    })? before,
    int? atOrBeforePhysicalMillis,
  }) {
    final variables = <Variable<Object>>[
      Variable.withInt(NodeKind.fileNode.index),
    ];
    final clauses = <String>['n.kind = ?', 'n.deleted_physical IS NULL'];
    final categoryIndex = _categoryIndexForFilter(filter);
    if (categoryIndex != null) {
      clauses.add('n.category = ?');
      variables.add(Variable.withInt(categoryIndex));
    }
    if (atOrBeforePhysicalMillis != null) {
      clauses.add('n.updated_physical <= ?');
      variables.add(Variable.withInt(atOrBeforePhysicalMillis));
    }
    if (after != null) {
      clauses.add(
        'n.updated_physical <= ? AND ('
        'n.updated_physical < ? '
        'OR (n.updated_physical = ? AND n.updated_counter < ?) '
        'OR (n.updated_physical = ? AND n.updated_counter = ? AND n.updated_device < ?) '
        'OR (n.updated_physical = ? AND n.updated_counter = ? AND n.updated_device = ? AND n.id > ?)'
        ')',
      );
      variables.addAll([
        Variable.withInt(after.updatedPhysical),
        Variable.withInt(after.updatedPhysical),
        Variable.withInt(after.updatedPhysical),
        Variable.withInt(after.updatedCounter),
        Variable.withInt(after.updatedPhysical),
        Variable.withInt(after.updatedCounter),
        Variable.withString(after.updatedDevice),
        Variable.withInt(after.updatedPhysical),
        Variable.withInt(after.updatedCounter),
        Variable.withString(after.updatedDevice),
        Variable.withString(after.id),
      ]);
    } else if (before != null) {
      clauses.add(
        'n.updated_physical >= ? AND ('
        'n.updated_physical > ? '
        'OR (n.updated_physical = ? AND n.updated_counter > ?) '
        'OR (n.updated_physical = ? AND n.updated_counter = ? AND n.updated_device > ?) '
        'OR (n.updated_physical = ? AND n.updated_counter = ? AND n.updated_device = ? AND n.id < ?)'
        ')',
      );
      variables.addAll([
        Variable.withInt(before.updatedPhysical),
        Variable.withInt(before.updatedPhysical),
        Variable.withInt(before.updatedPhysical),
        Variable.withInt(before.updatedCounter),
        Variable.withInt(before.updatedPhysical),
        Variable.withInt(before.updatedCounter),
        Variable.withString(before.updatedDevice),
        Variable.withInt(before.updatedPhysical),
        Variable.withInt(before.updatedCounter),
        Variable.withString(before.updatedDevice),
        Variable.withString(before.id),
      ]);
    }
    final orderBy = before != null
        ? 'n.updated_physical ASC, n.updated_counter ASC, n.updated_device ASC, n.id DESC'
        : 'n.updated_physical DESC, n.updated_counter DESC, n.updated_device DESC, n.id ASC';
    variables.add(Variable.withInt(limit));
    return (
      sql: 'SELECT n.*, ('
          'SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
          'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
          'fv.created_device DESC LIMIT 1'
          ') AS size '
          'FROM nodes n WHERE ${clauses.join(' AND ')} '
          'ORDER BY $orderBy LIMIT ?',
      variables: variables,
    );
  }

  static const int _inClauseBatchSize = 500;

  /// Live child counts for the given folders in batched queries.
  Stream<Map<String, int>> watchChildCountsOf(List<String> parentIds) {
    if (parentIds.isEmpty) {
      return Stream<Map<String, int>>.value(const <String, int>{});
    }
    final unique = parentIds.toSet().toList(growable: false);
    if (unique.length <= _inClauseBatchSize) {
      final placeholders = List.filled(unique.length, '?').join(', ');
      return customSelect(
        'SELECT parent_id, COUNT(*) AS child_count FROM nodes '
        'WHERE parent_id IN ($placeholders) AND deleted_physical IS NULL '
        'GROUP BY parent_id',
        variables: [for (final id in unique) Variable.withString(id)],
        readsFrom: {nodes},
      ).watch().map((rows) {
        final counts = {for (final id in unique) id: 0};
        for (final row in rows) {
          counts[row.read<String>('parent_id')] = row.read<int>('child_count');
        }
        return counts;
      });
    }
    return customSelect('SELECT 1', readsFrom: {nodes})
        .watch()
        .asyncMap((_) => _childCountsOf(unique));
  }

  Future<Map<String, int>> _childCountsOf(List<String> ids) async {
    final counts = {for (final id in ids) id: 0};
    for (var start = 0; start < ids.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < ids.length
          ? start + _inClauseBatchSize
          : ids.length;
      final chunk = ids.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await customSelect(
        'SELECT parent_id, COUNT(*) AS child_count FROM nodes '
        'WHERE parent_id IN ($placeholders) AND deleted_physical IS NULL '
        'GROUP BY parent_id',
        variables: [for (final id in chunk) Variable.withString(id)],
        readsFrom: {nodes},
      ).get();
      for (final row in rows) {
        counts[row.read<String>('parent_id')] = row.read<int>('child_count');
      }
    }
    return counts;
  }

  /// Size of the newest stored version per node, in batched queries. One
  /// correlated seek per id on the v4 version index avoids scanning and
  /// grouping every version in the vault, and breaks clock ties the same way
  /// as currentVersionWithParts.
  Stream<Map<String, int>> watchLatestSizesOf(List<String> nodeIds) {
    if (nodeIds.isEmpty) {
      return Stream<Map<String, int>>.value(const <String, int>{});
    }
    final unique = nodeIds.toSet().toList(growable: false);
    if (unique.length <= _inClauseBatchSize) {
      final placeholders = List.filled(unique.length, '?').join(', ');
      return customSelect(
        'SELECT n.id AS node_id, ('
        'SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
        'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
        'fv.created_device DESC LIMIT 1'
        ') AS size FROM nodes n WHERE n.id IN ($placeholders)',
        variables: [for (final id in unique) Variable.withString(id)],
        readsFrom: {nodes, fileVersions},
      ).watch().map((rows) {
        final sizes = <String, int>{};
        for (final row in rows) {
          final size = row.readNullable<int>('size');
          if (size != null) sizes[row.read<String>('node_id')] = size;
        }
        return sizes;
      });
    }
    return customSelect('SELECT 1', readsFrom: {nodes, fileVersions})
        .watch()
        .asyncMap((_) => _latestSizesOf(unique));
  }

  Future<Map<String, int>> _latestSizesOf(List<String> ids) async {
    final sizes = <String, int>{};
    for (var start = 0; start < ids.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < ids.length
          ? start + _inClauseBatchSize
          : ids.length;
      final chunk = ids.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await customSelect(
        'SELECT n.id AS node_id, ('
        'SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
        'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
        'fv.created_device DESC LIMIT 1'
        ') AS size FROM nodes n WHERE n.id IN ($placeholders)',
        variables: [for (final id in chunk) Variable.withString(id)],
        readsFrom: {nodes, fileVersions},
      ).get();
      for (final row in rows) {
        final size = row.readNullable<int>('size');
        if (size != null) sizes[row.read<String>('node_id')] = size;
      }
    }
    return sizes;
  }

  /// One-shot live file and folder counts plus current-version bytes for
  /// the Library home. Totals come from a grouped scan over (kind, ext)
  /// for live rows, each file contributing its newest version size through
  /// the same correlated seek [watchLatestSizesOf] uses. When any
  /// tombstones exist, live descendants of trashed folders are counted
  /// once through the parent index and subtracted, so the common no-trash
  /// case never walks the whole tree. Extension categories match the UI
  /// filters, and `.apk` files also feed the separate apps totals.
  Future<LibrarySummary> librarySummary() async {
    const latestSize =
        '(SELECT fv.size FROM file_versions fv WHERE fv.node_id = n.id '
        'ORDER BY fv.created_physical DESC, fv.created_counter DESC, '
        'fv.created_device DESC LIMIT 1)';
    final totalsRows = await customSelect(
      'SELECT n.kind AS kind, n.ext AS ext, COUNT(*) AS c, '
      'COALESCE(SUM($latestSize), 0) AS b FROM nodes n '
      'WHERE n.deleted_physical IS NULL GROUP BY n.kind, n.ext',
      readsFrom: {nodes, fileVersions},
    ).get();
    var files = 0;
    var folders = 0;
    var images = 0;
    var videos = 0;
    var audio = 0;
    var documents = 0;
    var apps = 0;
    var imagesBytes = 0;
    var videosBytes = 0;
    var audioBytes = 0;
    var documentsBytes = 0;
    var otherBytes = 0;
    var appsBytes = 0;
    void addRow(int kind, String ext, int count, int bytes, int sign) {
      if (kind == NodeKind.folder.index) {
        folders += sign * count;
        return;
      }
      files += sign * count;
      switch (categoryForExtension(ext)) {
        case FileCategory.images:
          images += sign * count;
          imagesBytes += sign * bytes;
        case FileCategory.videos:
          videos += sign * count;
          videosBytes += sign * bytes;
        case FileCategory.audio:
          audio += sign * count;
          audioBytes += sign * bytes;
        case FileCategory.documents:
          documents += sign * count;
          documentsBytes += sign * bytes;
        case FileCategory.other:
          otherBytes += sign * bytes;
      }
      if (ext == '.apk') {
        apps += sign * count;
        appsBytes += sign * bytes;
      }
    }

    void addRows(List<QueryRow> rows, int sign) {
      for (final row in rows) {
        addRow(
          row.read<int>('kind'),
          row.read<String>('ext'),
          row.read<int>('c'),
          row.read<int>('b'),
          sign,
        );
      }
    }

    addRows(totalsRows, 1);
    final hiddenRows = await customSelect(
      'WITH RECURSIVE hidden(id) AS ('
      'SELECT n.id FROM nodes n JOIN nodes t ON n.parent_id = t.id '
      'WHERE t.deleted_physical IS NOT NULL '
      'UNION '
      'SELECT n.id FROM nodes n JOIN hidden h ON n.parent_id = h.id'
      ') '
      'SELECT n.kind AS kind, n.ext AS ext, COUNT(*) AS c, '
      'COALESCE(SUM($latestSize), 0) AS b FROM nodes n '
      'WHERE n.id IN (SELECT id FROM hidden) '
      'AND n.deleted_physical IS NULL '
      'GROUP BY n.kind, n.ext',
      readsFrom: {nodes, fileVersions},
    ).get();
    addRows(hiddenRows, -1);
    int live(int value) => value < 0 ? 0 : value;
    return LibrarySummary(
      files: live(files),
      folders: live(folders),
      images: live(images),
      videos: live(videos),
      audio: live(audio),
      documents: live(documents),
      apps: live(apps),
      imagesBytes: live(imagesBytes),
      videosBytes: live(videosBytes),
      audioBytes: live(audioBytes),
      documentsBytes: live(documentsBytes),
      otherBytes: live(otherBytes),
      appsBytes: live(appsBytes),
    );
  }

  /// FTS5 prefix search. Embedded quotes are doubled so user input cannot
  /// change the query grammar; the trailing star makes the last token a prefix.
  ///
  /// With [limit], only the first 1,000 FTS matches are joined to node rows
  /// before sorting and limiting, so a broad two-character prefix stays
  /// interactive instead of sorting every match in the vault. Selective
  /// prefixes return the same rows and order with or without [limit].
  Future<List<NodeRow>> searchByName(String prefix, {int? limit}) async {
    final term = prefix.trim();
    if (term.isEmpty) return const <NodeRow>[];
    if (limit != null && limit <= 0) return const <NodeRow>[];
    final query = '"${term.replaceAll('"', '""')}"*';
    if (limit != null) {
      return customSelect(
        'SELECT n.* FROM ('
        'SELECT n2.rowid AS rowid FROM nodes_fts '
        'JOIN nodes n2 ON n2.rowid = nodes_fts.rowid '
        'WHERE nodes_fts MATCH ? AND n2.deleted_physical IS NULL '
        'LIMIT 1000'
        ') f JOIN nodes n ON n.rowid = f.rowid '
        'ORDER BY n.kind ASC, n.name COLLATE NOCASE ASC, n.id ASC LIMIT ?',
        variables: [
          Variable.withString(query),
          Variable.withInt(limit),
        ],
        readsFrom: {nodes},
      ).map((row) => nodes.map(row.data)).get();
    }
    return customSelect(
      'SELECT n.* FROM nodes n '
      'JOIN nodes_fts f ON f.rowid = n.rowid '
      'WHERE nodes_fts MATCH ? AND n.deleted_physical IS NULL '
      'ORDER BY n.kind ASC, n.name COLLATE NOCASE ASC, n.id ASC',
      variables: [Variable.withString(query)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
  }

  /// Case-insensitive combined search over live names (FTS prefix), tag
  /// values, and stored OCR text. Name matches keep [searchByName]'s prefix
  /// behavior; tag and OCR matches are substring LIKE matches on file nodes.
  /// Candidate rows are capped per source and hidden descendants of trashed
  /// folders are filtered out before applying [limit].
  Future<List<NodeRow>> searchByTextOrTags(
    String query, {
    int limit = 200,
  }) async {
    final term = query.trim();
    if (term.isEmpty || limit <= 0) return const <NodeRow>[];
    final fts = '"${term.replaceAll('"', '""')}"*';
    final like = _likeContainsPattern(term);
    final rows = await customSelect(
      'SELECT n.* FROM nodes n '
      'WHERE n.deleted_physical IS NULL AND ('
      'n.rowid IN (SELECT nodes_fts.rowid FROM nodes_fts '
      'WHERE nodes_fts MATCH ? LIMIT $_combinedSearchCandidates) '
      'OR (n.kind = ? AND n.id IN (SELECT node_id FROM node_tags '
      "WHERE tag LIKE ? ESCAPE '\\' LIMIT $_combinedTagCandidates)) "
      'OR (n.kind = ? AND n.id IN (SELECT node_id FROM node_ocr '
      "WHERE text LIKE ? ESCAPE '\\' LIMIT $_combinedOcrCandidates))"
      ') '
      'ORDER BY n.kind ASC, n.name COLLATE NOCASE ASC, n.id ASC LIMIT ?',
      variables: [
        Variable.withString(fts),
        Variable.withInt(NodeKind.fileNode.index),
        Variable.withString(like),
        Variable.withInt(NodeKind.fileNode.index),
        Variable.withString(like),
        Variable.withInt(_combinedSearchCandidates),
      ],
      readsFrom: {nodes, nodeOcr, nodeTags},
    ).map((row) => nodes.map(row.data)).get();
    final visible = await _visibleBatch(rows);
    return visible.take(limit).toList();
  }

  Future<void> saveOcr({
    required String nodeId,
    String? versionId,
    required String text,
    required int updatedAt,
  }) {
    final bounded = truncateText(text, maxOcrTextChars);
    return into(nodeOcr).insertOnConflictUpdate(
      NodeOcrCompanion.insert(
        nodeId: nodeId,
        versionId: Value(versionId),
        content: bounded,
        updatedAt: updatedAt,
      ),
    );
  }

  Future<NodeOcrRow?> ocrFor(String nodeId) {
    return (select(nodeOcr)..where((row) => row.nodeId.equals(nodeId)))
        .getSingleOrNull();
  }

  Future<List<NodeTagRow>> tagsFor(String nodeId) {
    return (select(nodeTags)
          ..where((row) => row.nodeId.equals(nodeId))
          ..orderBy([
            (row) => OrderingTerm.asc(row.createdAt),
            (row) => OrderingTerm.asc(row.tag),
          ]))
        .get();
  }

  /// Replaces every tag on [nodeId] with the normalized, deduplicated set.
  Future<void> replaceTags(
    String nodeId,
    Iterable<({String tag, String source, int createdAt})> tags,
  ) {
    final entries = _normalizedTagEntries(tags);
    return transaction(() async {
      await (delete(nodeTags)..where((row) => row.nodeId.equals(nodeId))).go();
      await _insertTagEntries(nodeId, entries);
    });
  }

  /// Adds or updates tags on [nodeId] up to [maxTagsPerNode] total tags.
  Future<void> upsertTags(
    String nodeId,
    Iterable<({String tag, String source, int createdAt})> tags,
  ) async {
    final entries = _normalizedTagEntries(tags);
    if (entries.isEmpty) return;
    await transaction(() async {
      final existing = await (select(nodeTags)
            ..where((row) => row.nodeId.equals(nodeId)))
          .get();
      final names = {for (final row in existing) row.tag};
      final accepted = <({String tag, String source, int createdAt})>[];
      for (final entry in entries) {
        if (!names.contains(entry.tag)) {
          if (names.length >= maxTagsPerNode) continue;
          names.add(entry.tag);
        }
        accepted.add(entry);
      }
      await _insertTagEntries(nodeId, accepted);
    });
  }

  Future<void> _insertTagEntries(
    String nodeId,
    List<({String tag, String source, int createdAt})> entries,
  ) async {
    if (entries.isEmpty) return;
    await batch((b) {
      for (final entry in entries) {
        b.insert(
          nodeTags,
          NodeTagsCompanion.insert(
            nodeId: nodeId,
            tag: entry.tag,
            source: entry.source,
            createdAt: entry.createdAt,
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }

  Future<void> saveNode(OrbitNode node) =>
      into(nodes).insertOnConflictUpdate(_nodeCompanion(node));

  Future<void> deleteNode(String id) =>
      (delete(nodes)..where((row) => row.id.equals(id))).go();

  Future<void> saveVersion(FileVersion version, List<PartRef> refs) =>
      _saveVersionRows(version, refs);

  /// Saves [node] and its [version] with [refs] in one transaction so watchers
  /// fire once.
  Future<void> saveNodeAndVersion(
    OrbitNode node,
    FileVersion version,
    List<PartRef> refs,
  ) {
    return transaction(() async {
      await saveNode(node);
      await _saveVersionRows(version, refs);
    });
  }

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
    if (rows.isEmpty) return const [];
    final partRows = await (select(parts)
          ..orderBy([
            (table) => OrderingTerm.asc(table.versionId),
            (table) => OrderingTerm.asc(table.partNumber),
          ]))
        .get();
    final byVersion = <String, List<PartRef>>{};
    for (final row in partRows) {
      byVersion.putIfAbsent(row.versionId, () => []).add(_toPart(row));
    }
    return [
      for (final row in rows)
        VersionWithParts(
          version: _toVersion(row),
          parts: byVersion[row.id] ?? const <PartRef>[],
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

  /// Settings key prefix for the remote parity refs of one version. Stored in
  /// the existing settings table so no schema change is needed.
  static const String remoteParitySettingsKeyPrefix = 'remote_parity_v1:';

  static String remoteParitySettingsKey(String versionId) =>
      '$remoteParitySettingsKeyPrefix$versionId';

  /// Persists the parity gateway references for [versionId] as minimal JSON.
  Future<void> saveRemoteParity({
    required String versionId,
    required List<PartRef> refs,
  }) async {
    if (!_isSafeRemoteParityVersionId(versionId)) {
      throw ArgumentError.value(versionId, 'versionId');
    }
    final entries = <Map<String, Object?>>[];
    for (final ref in refs) {
      if (ref.partNumber < 1 ||
          ref.messageId < 0 ||
          ref.offset < 0 ||
          ref.size < 0 ||
          ref.blockCount < 0 ||
          ref.chatId.isEmpty ||
          ref.remoteFileId.isEmpty) {
        throw ArgumentError.value(ref.partNumber, 'refs');
      }
      entries.add({
        'partNumber': ref.partNumber,
        'chatId': ref.chatId,
        'messageId': ref.messageId,
        'remoteFileId': ref.remoteFileId,
        'remoteUniqueId': ref.remoteUniqueId,
        'offset': ref.offset,
        'size': ref.size,
        'blockCount': ref.blockCount,
      });
    }
    await into(settings).insertOnConflictUpdate(
      SettingsCompanion.insert(
        key: remoteParitySettingsKey(versionId),
        value: jsonEncode(entries),
      ),
    );
  }

  /// Parsed remote parity refs for [versionId], or null when absent/corrupt.
  Future<List<PartRef>?> remoteParityFor(String versionId) async {
    if (!_isSafeRemoteParityVersionId(versionId)) return null;
    final row = await (select(settings)
          ..where(
              (table) => table.key.equals(remoteParitySettingsKey(versionId))))
        .getSingleOrNull();
    if (row == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(row.value);
    } on FormatException {
      return null;
    }
    if (decoded is! List) return null;
    final refs = <PartRef>[];
    final seenNumbers = <int>{};
    for (final item in decoded) {
      if (item is! Map) return null;
      final partNumber = item['partNumber'];
      final chatId = item['chatId'];
      final messageId = item['messageId'];
      final remoteFileId = item['remoteFileId'];
      final remoteUniqueId = item['remoteUniqueId'];
      final offset = item['offset'];
      final size = item['size'];
      final blockCount = item['blockCount'];
      if (partNumber is! int ||
          partNumber < 1 ||
          !seenNumbers.add(partNumber) ||
          chatId is! String ||
          chatId.isEmpty ||
          messageId is! int ||
          messageId < 0 ||
          remoteFileId is! String ||
          remoteFileId.isEmpty ||
          remoteUniqueId is! String ||
          offset is! int ||
          offset < 0 ||
          size is! int ||
          size < 0 ||
          blockCount is! int ||
          blockCount < 0) {
        return null;
      }
      refs.add(
        PartRef(
          versionId: versionId,
          partNumber: partNumber,
          chatId: chatId,
          messageId: messageId,
          remoteFileId: remoteFileId,
          remoteUniqueId: remoteUniqueId,
          offset: offset,
          size: size,
          blockCount: blockCount,
        ),
      );
    }
    refs.sort((a, b) => a.partNumber.compareTo(b.partNumber));
    return refs;
  }

  Future<void> deleteRemoteParity(String versionId) async {
    if (!_isSafeRemoteParityVersionId(versionId)) return;
    await (delete(settings)
          ..where(
              (table) => table.key.equals(remoteParitySettingsKey(versionId))))
        .go();
  }

  Future<String?> getSetting(String key) async {
    final row = await (select(settings)
          ..where((table) => table.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) =>
      into(settings).insertOnConflictUpdate(
        SettingsCompanion.insert(key: key, value: value),
      );

  Future<List<OrbitNode>> allNodes() async =>
      (await select(nodes).get()).map(_toNode).toList();

  Future<bool> hasAnyNodes() async {
    final rows = await customSelect(
      'SELECT 1 FROM nodes LIMIT 1',
      readsFrom: {nodes},
    ).get();
    return rows.isNotEmpty;
  }

  /// Returns true when the vault contains at least one node that is not solely
  /// backed by Stage-1 `pending_upload` parts.
  Future<bool> hasAnySyncedNodes() async {
    final rows = await customSelect(
      'SELECT 1 FROM nodes n '
      'WHERE n.kind = ? '
      'OR EXISTS ('
      '  SELECT 1 FROM file_versions fv '
      '  JOIN bundle_entries be ON be.version_id = fv.id '
      '  WHERE fv.node_id = n.id'
      ') '
      'OR EXISTS ('
      '  SELECT 1 FROM file_versions fv '
      '  JOIN parts p ON p.version_id = fv.id '
      '  WHERE fv.node_id = n.id AND p.chat_id != ?'
      ') '
      'LIMIT 1',
      variables: [
        Variable.withInt(NodeKind.folder.index),
        Variable.withString('pending_upload'),
      ],
      readsFrom: {nodes, fileVersions, parts, bundleEntries},
    ).get();
    return rows.isNotEmpty;
  }

  Future<NodeRow?> nodeById(String id) =>
      (select(nodes)..where((table) => table.id.equals(id))).getSingleOrNull();

  /// Ancestor rows for [parentIds], fetched iteratively in batches of 500
  /// until each chain reaches the root or a missing parent. Cycles terminate
  /// because ids already in the result are not fetched again.
  Future<Map<String, NodeRow>> ancestorNodesFor(
    Iterable<String?> parentIds,
  ) async {
    final result = <String, NodeRow>{};
    var pending = <String>{
      for (final id in parentIds)
        if (id != null) id,
    };
    while (pending.isNotEmpty) {
      final batch = [
        for (final id in pending)
          if (!result.containsKey(id)) id,
      ];
      if (batch.isEmpty) break;
      for (var start = 0; start < batch.length; start += _inClauseBatchSize) {
        final end = start + _inClauseBatchSize < batch.length
            ? start + _inClauseBatchSize
            : batch.length;
        final chunk = batch.sublist(start, end);
        final rows =
            await (select(nodes)..where((table) => table.id.isIn(chunk))).get();
        for (final row in rows) {
          result[row.id] = row;
        }
      }
      final next = <String>{};
      for (final id in batch) {
        final parentId = result[id]?.parentId;
        if (parentId != null && !result.containsKey(parentId)) {
          next.add(parentId);
        }
      }
      pending = next;
    }
    return result;
  }

  Future<OrbitNode?> orbitNodeById(String id) async {
    final row = await nodeById(id);
    return row == null ? null : _toNode(row);
  }

  /// The newest stored version for [nodeId], with its parts sorted by part
  /// number. Uses the file_versions_node_created index instead of scanning
  /// every version in the vault.
  Future<VersionWithParts?> currentVersionWithParts(String nodeId) async {
    final row = await (select(fileVersions)
          ..where((table) => table.nodeId.equals(nodeId))
          ..orderBy([
            (table) => OrderingTerm.desc(table.createdPhysical),
            (table) => OrderingTerm.desc(table.createdCounter),
            (table) => OrderingTerm.desc(table.createdDevice),
          ])
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return null;
    return VersionWithParts(
      version: _toVersion(row),
      parts: await _partsForVersion(row.id),
    );
  }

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

  /// Upserts [items] (node + version + parts) in chunks of 500 per transaction.
  Future<void> batchSaveNodesAndVersions(
    List<({OrbitNode node, FileVersion version, List<PartRef> parts})> items,
  ) async {
    if (items.isEmpty) return;
    for (var start = 0; start < items.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < items.length
          ? start + _inClauseBatchSize
          : items.length;
      final chunk = items.sublist(start, end);
      await transaction(() async {
        final versionIds = [for (final item in chunk) item.version.id];
        await (delete(parts)..where((row) => row.versionId.isIn(versionIds)))
            .go();
        await batch((b) {
          b.insertAllOnConflictUpdate(
            nodes,
            [for (final item in chunk) _nodeCompanion(item.node)],
          );
          b.insertAllOnConflictUpdate(
            fileVersions,
            [for (final item in chunk) _versionCompanion(item.version)],
          );
          final partRows = <PartsCompanion>[
            for (final item in chunk)
              for (final part in item.parts)
                _partCompanion(item.version.id, part),
          ];
          if (partRows.isNotEmpty) {
            b.insertAllOnConflictUpdate(parts, partRows);
          }
        });
      });
    }
  }

  /// Returns node rows for [ids] using chunked IN queries of size 500.
  Future<List<OrbitNode>> nodesByIds(Iterable<String> ids) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return const <OrbitNode>[];
    final result = <OrbitNode>[];
    for (var start = 0; start < unique.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < unique.length
          ? start + _inClauseBatchSize
          : unique.length;
      final chunk = unique.sublist(start, end);
      final rows =
          await (select(nodes)..where((table) => table.id.isIn(chunk))).get();
      for (final row in rows) {
        result.add(_toNode(row));
      }
    }
    return result;
  }

  /// Returns [rootIds] plus every descendant id in the tree. Uses `UNION` so
  /// cycles terminate safely.
  Future<Set<String>> subtreeIds(Set<String> rootIds) async {
    if (rootIds.isEmpty) return <String>{};
    final list = rootIds.toList(growable: false);
    final result = <String>{};
    for (var start = 0; start < list.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < list.length
          ? start + _inClauseBatchSize
          : list.length;
      final chunk = list.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await customSelect(
        'WITH RECURSIVE sub(id) AS ('
        'SELECT id FROM nodes WHERE id IN ($placeholders) '
        'UNION '
        'SELECT n.id FROM nodes n JOIN sub s ON n.parent_id = s.id'
        ') SELECT id FROM sub',
        variables: [for (final id in chunk) Variable.withString(id)],
        readsFrom: {nodes},
      ).get();
      for (final row in rows) {
        result.add(row.read<String>('id'));
      }
    }
    return result;
  }

  /// Returns tombstoned nodes that have no tombstoned ancestor, sorted by
  /// lowercase name then id.
  Future<List<OrbitNode>> trashRootNodes({String? parentId}) async {
    final sql = parentId == null
        ? 'SELECT * FROM nodes WHERE deleted_physical IS NOT NULL'
        : 'SELECT * FROM nodes WHERE deleted_physical IS NOT NULL AND parent_id = ?';
    final rows = await customSelect(
      sql,
      variables: parentId == null
          ? const <Variable<Object>>[]
          : [Variable.withString(parentId)],
      readsFrom: {nodes},
    ).map((row) => nodes.map(row.data)).get();
    if (rows.isEmpty) return const <OrbitNode>[];

    final parents = <String, ({String? parentId, bool deleted})?>{};
    var pending = <String>{
      for (final row in rows)
        if (row.parentId != null) row.parentId!,
    };
    while (pending.isNotEmpty) {
      final missing = [
        for (final id in pending)
          if (!parents.containsKey(id)) id,
      ];
      if (missing.isEmpty) break;
      await _loadParents(missing.toSet(), parents);
      final next = <String>{};
      for (final id in missing) {
        final nextParent = parents[id]?.parentId;
        if (nextParent != null && !parents.containsKey(nextParent)) {
          next.add(nextParent);
        }
      }
      pending = next;
    }

    final roots = <OrbitNode>[];
    for (final row in rows) {
      final seen = <String>{row.id};
      var currentParentId = row.parentId;
      var hasDeletedAncestor = false;
      while (currentParentId != null) {
        if (!seen.add(currentParentId)) break;
        final info = parents[currentParentId];
        if (info == null) break;
        if (info.deleted) {
          hasDeletedAncestor = true;
          break;
        }
        currentParentId = info.parentId;
      }
      if (!hasDeletedAncestor) roots.add(_toNode(row));
    }
    roots.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return roots;
  }

  /// Loads every version and its ordered parts for [nodeIds] using chunked IN
  /// queries of size 500.
  Future<List<VersionWithParts>> versionsWithPartsForNodes(
    Set<String> nodeIds,
  ) async {
    if (nodeIds.isEmpty) return const <VersionWithParts>[];
    final ids = nodeIds.toList(growable: false);
    final versionRows = <FileVersionRow>[];
    for (var start = 0; start < ids.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < ids.length
          ? start + _inClauseBatchSize
          : ids.length;
      final chunk = ids.sublist(start, end);
      final rows = await (select(fileVersions)
            ..where((table) => table.nodeId.isIn(chunk)))
          .get();
      versionRows.addAll(rows);
    }
    if (versionRows.isEmpty) return const <VersionWithParts>[];

    final versionIds = [for (final row in versionRows) row.id];
    final byVersion = <String, List<PartRef>>{};
    for (var start = 0;
        start < versionIds.length;
        start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < versionIds.length
          ? start + _inClauseBatchSize
          : versionIds.length;
      final chunk = versionIds.sublist(start, end);
      final partRows = await (select(parts)
            ..where((table) => table.versionId.isIn(chunk))
            ..orderBy([
              (table) => OrderingTerm.asc(table.versionId),
              (table) => OrderingTerm.asc(table.partNumber),
            ]))
          .get();
      for (final row in partRows) {
        byVersion.putIfAbsent(row.versionId, () => []).add(_toPart(row));
      }
    }
    return [
      for (final row in versionRows)
        VersionWithParts(
          version: _toVersion(row),
          parts: byVersion[row.id] ?? const <PartRef>[],
        ),
    ];
  }

  /// Returns the subset of [remoteFileIds] still referenced by a part row whose
  /// `version_id` is not in [excludedVersionIds]. Uses the
  /// `parts_remote_file_id` index.
  Future<Set<String>> externallyReferencedRemoteFileIds(
    Set<String> remoteFileIds,
    Set<String> excludedVersionIds,
  ) async {
    if (remoteFileIds.isEmpty) return <String>{};
    final ids = remoteFileIds.toList(growable: false);
    final result = <String>{};
    final inlineExclude =
        excludedVersionIds.isNotEmpty && excludedVersionIds.length <= 400;
    final excludedList =
        inlineExclude ? excludedVersionIds.toList(growable: false) : null;
    for (var start = 0; start < ids.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < ids.length
          ? start + _inClauseBatchSize
          : ids.length;
      final chunk = ids.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(', ');
      if (inlineExclude && excludedList != null) {
        final exPlaceholders = List.filled(excludedList.length, '?').join(', ');
        final rows = await customSelect(
          'SELECT DISTINCT remote_file_id FROM parts '
          'WHERE remote_file_id IN ($placeholders) '
          'AND version_id NOT IN ($exPlaceholders)',
          variables: [
            for (final id in chunk) Variable.withString(id),
            for (final id in excludedList) Variable.withString(id),
          ],
          readsFrom: {parts},
        ).get();
        for (final row in rows) {
          result.add(row.read<String>('remote_file_id'));
        }
      } else {
        final rows = await customSelect(
          'SELECT DISTINCT remote_file_id, version_id FROM parts '
          'WHERE remote_file_id IN ($placeholders)',
          variables: [for (final id in chunk) Variable.withString(id)],
          readsFrom: {parts},
        ).get();
        for (final row in rows) {
          if (!excludedVersionIds.contains(row.read<String>('version_id'))) {
            result.add(row.read<String>('remote_file_id'));
          }
        }
      }
    }
    return result;
  }

  Future<List<PartRef>> _partsForVersion(String versionId) async {
    final rows = await (select(parts)
          ..where((table) => table.versionId.equals(versionId))
          ..orderBy([(table) => OrderingTerm.asc(table.partNumber)]))
        .get();
    return rows.map(_toPart).toList();
  }

  /// Persists a transfer job. Its state column holds [JobState.index].
  /// Populates [Jobs.priority] and [Jobs.staging] from [JobRow.payload] when
  /// null so queue claiming never needs to decode JSON.
  Future<void> saveJob(JobRow job) =>
      into(jobs).insertOnConflictUpdate(_normalizeJobRow(job));

  Future<void> updateJob(JobRow job) =>
      into(jobs).insertOnConflictUpdate(_normalizeJobRow(job));

  /// Upserts [rows] in chunks of 500 per transaction, populating `priority`
  /// and `staging` from each row's JSON payload when null.
  Future<void> batchSaveJobs(List<JobRow> rows) async {
    if (rows.isEmpty) return;
    await transaction(() async {
      for (var start = 0; start < rows.length; start += _inClauseBatchSize) {
        final end = start + _inClauseBatchSize < rows.length
            ? start + _inClauseBatchSize
            : rows.length;
        final chunk = rows.sublist(start, end);
        await batch((b) {
          b.insertAllOnConflictUpdate(
            jobs,
            [for (final row in chunk) _normalizeJobRow(row)],
          );
        });
      }
    });
  }

  /// Claims up to [limit] queued, non-staging jobs ordered by `priority DESC`,
  /// `created_at ASC`, `id ASC` using the `jobs_claim_order` index.
  Future<List<JobRow>> claimableQueuedJobs({
    required int limit,
    Set<String> excludeIds = const {},
  }) async {
    if (limit <= 0) return const <JobRow>[];
    if (excludeIds.isEmpty) {
      return customSelect(
        'SELECT * FROM jobs WHERE state = ? AND staging = 0 '
        'ORDER BY priority DESC, created_at ASC, id ASC LIMIT ?',
        variables: [
          Variable.withInt(JobState.queued.index),
          Variable.withInt(limit),
        ],
        readsFrom: {jobs},
      ).map((row) => jobs.map(row.data)).get();
    }
    if (excludeIds.length <= 400) {
      final excluded = excludeIds.toList(growable: false);
      final placeholders = List.filled(excluded.length, '?').join(', ');
      return customSelect(
        'SELECT * FROM jobs WHERE state = ? AND staging = 0 '
        'AND id NOT IN ($placeholders) '
        'ORDER BY priority DESC, created_at ASC, id ASC LIMIT ?',
        variables: [
          Variable.withInt(JobState.queued.index),
          for (final id in excluded) Variable.withString(id),
          Variable.withInt(limit),
        ],
        readsFrom: {jobs},
      ).map((row) => jobs.map(row.data)).get();
    }
    final rows = await customSelect(
      'SELECT * FROM jobs WHERE state = ? AND staging = 0 '
      'ORDER BY priority DESC, created_at ASC, id ASC LIMIT ?',
      variables: [
        Variable.withInt(JobState.queued.index),
        Variable.withInt(limit + excludeIds.length),
      ],
      readsFrom: {jobs},
    ).map((row) => jobs.map(row.data)).get();
    final result = <JobRow>[];
    for (final row in rows) {
      if (excludeIds.contains(row.id)) continue;
      result.add(row);
      if (result.length >= limit) break;
    }
    return result;
  }

  /// Highest priority value currently stored in `jobs`, or `0` when empty.
  Future<int> maxJobPriority() async {
    final row = await customSelect(
      'SELECT COALESCE(MAX(priority), 0) AS max_priority FROM jobs',
      readsFrom: {jobs},
    ).getSingle();
    return row.read<int>('max_priority');
  }

  /// True when another queued, non-staging job besides [excludeJobId] exists.
  Future<bool> hasOtherQueuedUploadJobs(String excludeJobId) async {
    final rows = await customSelect(
      'SELECT 1 FROM jobs WHERE state = ? AND staging = 0 AND id != ? LIMIT 1',
      variables: [
        Variable.withInt(JobState.queued.index),
        Variable.withString(excludeJobId),
      ],
      readsFrom: {jobs},
    ).get();
    return rows.isNotEmpty;
  }

  /// Deletes completed jobs older than the newest [keep] rows by
  /// `(updated_at DESC, id DESC)`.
  Future<int> pruneCompleteJobs({required int keep}) async {
    if (keep < 0) throw ArgumentError.value(keep, 'keep');
    if (keep == 0) {
      return (delete(jobs)
            ..where((row) => row.state.equals(JobState.complete.index)))
          .go();
    }
    final overflow = await customSelect(
      'SELECT 1 FROM jobs WHERE state = ? LIMIT 1 OFFSET ?',
      variables: [
        Variable.withInt(JobState.complete.index),
        Variable.withInt(keep),
      ],
      readsFrom: {jobs},
    ).get();
    if (overflow.isEmpty) return 0;
    return customUpdate(
      'DELETE FROM jobs WHERE state = ? AND id NOT IN ('
      'SELECT id FROM jobs WHERE state = ? '
      'ORDER BY updated_at DESC, id DESC LIMIT ?)',
      variables: [
        Variable.withInt(JobState.complete.index),
        Variable.withInt(JobState.complete.index),
        Variable.withInt(keep),
      ],
      updates: {jobs},
    );
  }

  /// All jobs not in [JobState.complete] or [JobState.cancelled], ordered by
  /// `(created_at ASC, id ASC)`.
  Future<List<JobRow>> incompleteJobsNow() => (select(jobs)
        ..where(
          (row) => row.state.isNotIn([
            JobState.complete.index,
            JobState.cancelled.index,
          ]),
        )
        ..orderBy([
          (row) => OrderingTerm.asc(row.createdAt),
          (row) => OrderingTerm.asc(row.id),
        ]))
      .get();

  Future<void> deleteJob(String id) =>
      (delete(jobs)..where((row) => row.id.equals(id))).go();

  Future<void> _backfillNodeExtensions() async {
    final rows = await select(nodes).get();
    final updates = <(String, String)>[];
    for (final row in rows) {
      final ext = indexedExtensionFor(row.name, row.kind);
      if (row.ext != ext) updates.add((row.id, ext));
    }
    if (updates.isEmpty) return;
    await batch((batch) {
      for (final update in updates) {
        batch.update(
          nodes,
          NodesCompanion(ext: Value(update.$2)),
          where: (table) => table.id.equals(update.$1),
        );
      }
    });
  }

  Future<void> _backfillNodeCategories() async {
    await customStatement(
      'UPDATE nodes SET category = -1 WHERE kind = 0 AND category IS NULL',
    );
    Future<void> updateCategory(
      FileCategory category,
      Set<String> extensions,
    ) async {
      final list = extensions.toList()..sort();
      final placeholders = List.filled(list.length, '?').join(', ');
      await customStatement(
        'UPDATE nodes SET category = ? '
        'WHERE kind != 0 AND category IS NULL AND ext IN ($placeholders)',
        [category.index, ...list],
      );
    }

    await updateCategory(FileCategory.images, photoExtensions);
    await updateCategory(FileCategory.videos, videoExtensions);
    await updateCategory(FileCategory.audio, audioExtensions);
    await updateCategory(FileCategory.documents, documentExtensions);
    await customStatement(
      'UPDATE nodes SET category = ? WHERE kind != 0 AND category IS NULL',
      [FileCategory.other.index],
    );
  }

  Future<void> _backfillJobColumns() async {
    while (true) {
      final rows = await customSelect(
        'SELECT id, payload, priority, staging FROM jobs '
        'WHERE priority IS NULL OR staging IS NULL '
        'ORDER BY id ASC LIMIT $_inClauseBatchSize',
        readsFrom: {jobs},
      ).get();
      if (rows.isEmpty) break;
      await batch((b) {
        for (final row in rows) {
          final parsed = _jobColumnsFromPayload(row.read<String>('payload'));
          b.update(
            jobs,
            JobsCompanion(
              priority: Value(
                row.readNullable<int>('priority') ?? parsed.priority,
              ),
              staging: Value(
                row.readNullable<int>('staging') ?? parsed.staging,
              ),
            ),
            where: (table) => table.id.equals(row.read<String>('id')),
          );
        }
      });
    }
  }

  Future<List<JobRow>> jobsNow() => _orderedJobs().get();

  Future<JobRow?> jobById(String id) =>
      (select(jobs)..where((row) => row.id.equals(id))).getSingleOrNull();

  Stream<List<JobRow>> watchJobs() => _orderedJobs().watch();

  SimpleSelectStatement<$JobsTable, JobRow> _orderedJobs() => select(jobs)
    ..orderBy([
      (row) => OrderingTerm.asc(row.createdAt),
      (row) => OrderingTerm.asc(row.id),
    ]);

  Future<void> addFavorite(String nodeId, {int? createdAt}) {
    return into(favorites).insertOnConflictUpdate(
      FavoritesCompanion.insert(
        nodeId: nodeId,
        createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> removeFavorite(String nodeId) =>
      (delete(favorites)..where((row) => row.nodeId.equals(nodeId))).go();

  Future<bool> toggleFavorite(String nodeId, {int? createdAt}) {
    return transaction(() async {
      if (await isFavorite(nodeId)) {
        await removeFavorite(nodeId);
        return false;
      }
      await addFavorite(nodeId, createdAt: createdAt);
      return true;
    });
  }

  Future<bool> isFavorite(String nodeId) async {
    final row = await (select(favorites)
          ..where((table) => table.nodeId.equals(nodeId)))
        .getSingleOrNull();
    return row != null;
  }

  Future<Set<String>> favoriteIds() async => {
        for (final row in await select(favorites).get()) row.nodeId,
      };

  Stream<Set<String>> watchFavoriteIds() => select(favorites)
      .watch()
      .map((rows) => {for (final row in rows) row.nodeId});

  /// Favorite nodes joined to their live node rows; deleted favorites are
  /// skipped.
  Stream<List<NodeRow>> watchFavoriteNodes() {
    final query = select(favorites).join([
      innerJoin(nodes, nodes.id.equalsExp(favorites.nodeId)),
    ])
      ..where(nodes.deletedPhysical.isNull());
    return query.watch().map(
          (rows) => [
            for (final row in rows) row.readTable(nodes),
          ],
        );
  }

  /// Live rows for a small set of node ids, used by sidebar lookups without
  /// subscribing to the whole nodes table.
  Stream<List<NodeRow>> watchNodesByIds(List<String> ids) {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) {
      return Stream<List<NodeRow>>.value(const <NodeRow>[]);
    }
    return (select(nodes)..where((row) => row.id.isIn(unique))).watch();
  }

  Future<void> setHidden(String nodeId, bool hidden) async {
    if (hidden) {
      await into(hiddenNodes).insertOnConflictUpdate(
        HiddenNodesCompanion.insert(nodeId: nodeId),
      );
    } else {
      await (delete(hiddenNodes)..where((row) => row.nodeId.equals(nodeId)))
          .go();
    }
  }

  Future<bool> isHidden(String nodeId) async {
    final row = await (select(hiddenNodes)
          ..where((table) => table.nodeId.equals(nodeId)))
        .getSingleOrNull();
    return row != null;
  }

  Future<Set<String>> hiddenIds() async => {
        for (final row in await select(hiddenNodes).get()) row.nodeId,
      };

  Stream<Set<String>> watchHiddenIds() => select(hiddenNodes)
      .watch()
      .map((rows) => {for (final row in rows) row.nodeId});

  /// Live nodes currently hidden from the library, ordered by kind and name.
  Stream<List<NodeRow>> watchHiddenNodes() {
    final query = select(nodes).join([
      innerJoin(hiddenNodes, hiddenNodes.nodeId.equalsExp(nodes.id)),
    ])
      ..where(nodes.deletedPhysical.isNull())
      ..orderBy([
        OrderingTerm.asc(nodes.kind),
        OrderingTerm.asc(nodes.name),
      ]);
    return query.watch().map(
          (rows) => [for (final row in rows) row.readTable(nodes)],
        );
  }

  Future<void> addRecentSearch(String query, int usedAt) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    await into(recentSearchEntries).insertOnConflictUpdate(
      RecentSearchEntriesCompanion.insert(query: trimmed, usedAt: usedAt),
    );
  }

  Future<List<RecentSearchRow>> recentSearches([int limit = 20]) async {
    if (limit <= 0) return const <RecentSearchRow>[];
    return (select(recentSearchEntries)
          ..orderBy([
            (table) => OrderingTerm.desc(table.usedAt),
            (table) => OrderingTerm.asc(table.query),
          ])
          ..limit(limit))
        .get();
  }

  Future<void> clearRecentSearches() => delete(recentSearchEntries).go();

  Future<void> savePlaybackPosition(
    String nodeId,
    int positionMs,
    int updatedAt,
  ) {
    if (positionMs < 0) {
      throw ArgumentError.value(positionMs, 'positionMs');
    }
    return into(playbackPositions).insertOnConflictUpdate(
      PlaybackPositionsCompanion.insert(
        nodeId: nodeId,
        positionMs: positionMs,
        updatedAt: updatedAt,
      ),
    );
  }

  Future<PlaybackPositionRow?> playbackPositionFor(String nodeId) {
    return (select(playbackPositions)
          ..where((table) => table.nodeId.equals(nodeId)))
        .getSingleOrNull();
  }

  Future<void> deletePlaybackPosition(String nodeId) =>
      (delete(playbackPositions)..where((row) => row.nodeId.equals(nodeId)))
          .go();

  Future<List<TagCount>> allTags() async {
    final rows = await customSelect(
      'SELECT tag, COUNT(*) AS c FROM node_tags '
      'GROUP BY tag ORDER BY c DESC, tag ASC',
      readsFrom: {nodeTags},
    ).get();
    return [
      for (final row in rows)
        TagCount(
          tag: row.read<String>('tag'),
          count: row.read<int>('c'),
        ),
    ];
  }

  Stream<List<TagCount>> watchAllTags() => customSelect(
        'SELECT tag, COUNT(*) AS c FROM node_tags '
        'GROUP BY tag ORDER BY c DESC, tag ASC',
        readsFrom: {nodeTags},
      ).watch().map(
            (rows) => [
              for (final row in rows)
                TagCount(
                  tag: row.read<String>('tag'),
                  count: row.read<int>('c'),
                ),
            ],
          );

  /// Renames every normalized [oldTag] row to [newTag]. Nodes that already
  /// carry [newTag] drop the old row instead of violating the primary key.
  Future<int> renameTag(String oldTag, String newTag) async {
    final from = normalizeTag(oldTag);
    final to = normalizeTag(newTag);
    if (from.isEmpty) return 0;
    if (to.isEmpty) {
      throw ArgumentError.value(newTag, 'newTag');
    }
    if (from == to) return 0;
    return transaction(() async {
      final rows =
          await (select(nodeTags)..where((row) => row.tag.equals(from))).get();
      if (rows.isEmpty) return 0;
      await batch((batch) {
        for (final row in rows) {
          batch.insert(
            nodeTags,
            NodeTagsCompanion.insert(
              nodeId: row.nodeId,
              tag: to,
              source: row.source,
              createdAt: row.createdAt,
            ),
            mode: InsertMode.insertOrIgnore,
          );
        }
      });
      await (delete(nodeTags)..where((row) => row.tag.equals(from))).go();
      return rows.length;
    });
  }

  Future<int> deleteTag(String tag) async {
    final normalized = normalizeTag(tag);
    if (normalized.isEmpty) return 0;
    return (delete(nodeTags)..where((row) => row.tag.equals(normalized))).go();
  }

  Future<List<NodeTagRow>> tagsForNodes(Iterable<String> nodeIds) async {
    final ids = nodeIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const <NodeTagRow>[];
    final results = <NodeTagRow>[];
    for (var start = 0; start < ids.length; start += _inClauseBatchSize) {
      final end = start + _inClauseBatchSize < ids.length
          ? start + _inClauseBatchSize
          : ids.length;
      final chunk = ids.sublist(start, end);
      final rows = await (select(nodeTags)
            ..where((row) => row.nodeId.isIn(chunk))
            ..orderBy([
              (row) => OrderingTerm.asc(row.nodeId),
              (row) => OrderingTerm.asc(row.tag),
            ]))
          .get();
      results.addAll(rows);
    }
    if (ids.length > _inClauseBatchSize) {
      results.sort((a, b) {
        final byNode = a.nodeId.compareTo(b.nodeId);
        return byNode != 0 ? byNode : a.tag.compareTo(b.tag);
      });
    }
    return results;
  }

  /// Live nodes carrying [rawTag], normalized like stored tags and ordered by
  /// lowercase name then id.
  Future<List<NodeRow>> liveNodesByTag(String rawTag) async {
    final tag = normalizeTag(rawTag);
    if (tag.isEmpty) return const <NodeRow>[];
    final query = select(nodes).join([
      innerJoin(nodeTags, nodeTags.nodeId.equalsExp(nodes.id)),
    ])
      ..where(nodeTags.tag.equals(tag) & nodes.deletedPhysical.isNull());
    final joined = await query.get();
    final rows = [for (final row in joined) row.readTable(nodes)];
    rows.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return rows;
  }

  Future<void> saveBundleEntry(BundleEntryRow entry) =>
      into(bundleEntries).insertOnConflictUpdate(
        BundleEntriesCompanion.insert(
          versionId: entry.versionId,
          bundleId: entry.bundleId,
          bundleOffset: entry.bundleOffset,
          length: entry.length,
        ),
      );

  /// Current-version storage numbers for the dashboard, pushed into SQL so
  /// large vaults never load the whole `nodes` or `file_versions` tables into
  /// Dart. Effective trash includes live descendants of tombstoned folders so
  /// those bytes are not counted twice as live storage.
  Future<StorageSummary> storageSummary() async {
    final hasTrashed = (await customSelect(
      'SELECT 1 FROM nodes WHERE deleted_physical IS NOT NULL LIMIT 1',
      readsFrom: {nodes},
    ).get())
        .isNotEmpty;
    const trashedCte = 'trashed_subtree(id) AS ('
        'SELECT id FROM nodes WHERE deleted_physical IS NOT NULL '
        'UNION '
        'SELECT n.id FROM nodes n JOIN trashed_subtree t ON n.parent_id = t.id'
        ')';
    const latestJoin = 'LEFT JOIN file_versions fv ON fv.id = ('
        'SELECT fv2.id FROM file_versions fv2 '
        'WHERE fv2.node_id = n.id '
        'ORDER BY fv2.created_physical DESC, fv2.created_counter DESC, '
        'fv2.created_device DESC LIMIT 1)';
    final notTrashedFilter =
        hasTrashed ? ' AND n.id NOT IN (SELECT id FROM trashed_subtree)' : '';
    final withTrashed = hasTrashed ? 'WITH RECURSIVE $trashedCte ' : '';
    final fileKind = NodeKind.fileNode.index;
    final folderKind = NodeKind.folder.index;

    final categoryBytes = <String, int>{
      for (final category in FileCategory.values) category.name: 0,
    };
    var liveBytes = 0;
    var liveCiphertextBytes = 0;
    final catRows = await customSelect(
      '${withTrashed}SELECT COALESCE(n.category, 4) AS cat, '
      'COALESCE(SUM(COALESCE(fv.size, 0)), 0) AS bytes, '
      'COALESCE(SUM(COALESCE(fv.size, 0) + COALESCE(fv.total_blocks, 0) * ?), 0) '
      'AS cipher_bytes '
      'FROM nodes n $latestJoin '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL$notTrashedFilter '
      'GROUP BY cat',
      variables: [
        Variable.withInt(cipherBlockOverhead),
        Variable.withInt(fileKind),
      ],
      readsFrom: {nodes, fileVersions},
    ).get();
    for (final row in catRows) {
      final catIndex = row.read<int>('cat');
      final bytes = row.read<int>('bytes');
      final cipherBytes = row.read<int>('cipher_bytes');
      liveBytes += bytes;
      liveCiphertextBytes += cipherBytes;
      final category = (catIndex >= 0 && catIndex < FileCategory.values.length)
          ? FileCategory.values[catIndex]
          : FileCategory.other;
      categoryBytes[category.name] =
          (categoryBytes[category.name] ?? 0) + bytes;
    }

    var trashBytes = 0;
    var trashCiphertextBytes = 0;
    if (hasTrashed) {
      final trashRow = await customSelect(
        'WITH RECURSIVE $trashedCte '
        'SELECT COALESCE(SUM(COALESCE(fv.size, 0)), 0) AS bytes, '
        'COALESCE(SUM(COALESCE(fv.size, 0) + COALESCE(fv.total_blocks, 0) * ?), 0) '
        'AS cipher_bytes '
        'FROM nodes n JOIN trashed_subtree t ON t.id = n.id $latestJoin '
        'WHERE n.kind = ?',
        variables: [
          Variable.withInt(cipherBlockOverhead),
          Variable.withInt(fileKind),
        ],
        readsFrom: {nodes, fileVersions},
      ).getSingle();
      trashBytes = trashRow.read<int>('bytes');
      trashCiphertextBytes = trashRow.read<int>('cipher_bytes');
    }

    final folderPrefix = hasTrashed ? '$trashedCte, ' : '';
    final folderRows = await customSelect(
      'WITH RECURSIVE $folderPrefix'
      'root_folders(id) AS ('
      'SELECT id FROM nodes WHERE kind = ? AND parent_id IS NULL '
      'AND deleted_physical IS NULL'
      '), folder_tree(id, root_id) AS ('
      'SELECT id, id FROM root_folders '
      'UNION '
      'SELECT n.id, ft.root_id FROM nodes n '
      'JOIN folder_tree ft ON n.parent_id = ft.id '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL'
      '), folder_totals(root_id, bytes) AS ('
      'SELECT ft.root_id, COALESCE(SUM(COALESCE(fv.size, 0)), 0) AS bytes '
      'FROM folder_tree ft '
      'JOIN nodes n ON n.parent_id = ft.id $latestJoin '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL$notTrashedFilter '
      'GROUP BY ft.root_id'
      ') '
      'SELECT r.*, COALESCE(ftot.bytes, 0) AS bytes '
      'FROM nodes r '
      'JOIN root_folders rf ON rf.id = r.id '
      'LEFT JOIN folder_totals ftot ON ftot.root_id = r.id '
      'ORDER BY bytes DESC, LOWER(r.name) ASC, r.id ASC',
      variables: [
        Variable.withInt(folderKind),
        Variable.withInt(folderKind),
        Variable.withInt(fileKind),
      ],
      readsFrom: {nodes, fileVersions},
    ).get();
    final topLevelFolders = [
      for (final row in folderRows)
        FolderStorage(row: nodes.map(row.data), bytes: row.read<int>('bytes')),
    ];

    final rootRow = await customSelect(
      '${withTrashed}SELECT COALESCE(SUM(COALESCE(fv.size, 0)), 0) AS bytes '
      'FROM nodes n $latestJoin '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL$notTrashedFilter '
      'AND (n.parent_id IS NULL '
      'OR NOT EXISTS (SELECT 1 FROM nodes p WHERE p.id = n.parent_id))',
      variables: [Variable.withInt(fileKind)],
      readsFrom: {nodes, fileVersions},
    ).getSingle();
    final rootBytes = rootRow.read<int>('bytes');

    final largestRows = await customSelect(
      '${withTrashed}SELECT n.*, COALESCE(fv.size, 0) AS size '
      'FROM nodes n $latestJoin '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL$notTrashedFilter '
      'ORDER BY size DESC, LOWER(n.name) ASC, n.id ASC LIMIT 20',
      variables: [Variable.withInt(fileKind)],
      readsFrom: {nodes, fileVersions},
    ).get();
    final largestFiles = [
      for (final row in largestRows)
        StorageFileEntry(row: nodes.map(row.data), size: row.read<int>('size')),
    ];

    final dupRows = await customSelect(
      'WITH RECURSIVE $folderPrefix'
      'dup_hashes(dedup_hash) AS ('
      "SELECT dedup_hash FROM file_versions WHERE dedup_hash != '' "
      'GROUP BY dedup_hash HAVING COUNT(*) > 1'
      ') '
      'SELECT n.*, COALESCE(fv.size, 0) AS size, fv.dedup_hash AS dup_hash '
      'FROM file_versions fv '
      'JOIN dup_hashes dh ON dh.dedup_hash = fv.dedup_hash '
      'JOIN nodes n ON n.id = fv.node_id '
      'WHERE n.kind = ? AND n.deleted_physical IS NULL$notTrashedFilter '
      'AND fv.id = ('
      'SELECT fv2.id FROM file_versions fv2 '
      'WHERE fv2.node_id = n.id '
      'ORDER BY fv2.created_physical DESC, fv2.created_counter DESC, '
      'fv2.created_device DESC LIMIT 1'
      ') '
      'ORDER BY fv.dedup_hash ASC, LOWER(n.name) ASC, n.id ASC',
      variables: [Variable.withInt(fileKind)],
      readsFrom: {nodes, fileVersions},
    ).get();
    final duplicateBuckets = <String, List<StorageFileEntry>>{};
    for (final row in dupRows) {
      final hash = row.read<String>('dup_hash');
      duplicateBuckets.putIfAbsent(hash, () => []).add(
            StorageFileEntry(
              row: nodes.map(row.data),
              size: row.read<int>('size'),
            ),
          );
    }
    final duplicateGroups = <DuplicateGroup>[];
    for (final bucket in duplicateBuckets.entries) {
      if (bucket.value.length < 2) continue;
      duplicateGroups.add(
        DuplicateGroup(
          dedupHash: bucket.key,
          size: bucket.value.first.size,
          files: List.unmodifiable(bucket.value),
        ),
      );
    }
    duplicateGroups.sort((a, b) {
      final byWaste = b.wastedBytes.compareTo(a.wastedBytes);
      return byWaste != 0 ? byWaste : a.dedupHash.compareTo(b.dedupHash);
    });

    return StorageSummary(
      liveBytes: liveBytes,
      trashBytes: trashBytes,
      liveCiphertextBytes: liveCiphertextBytes,
      trashCiphertextBytes: trashCiphertextBytes,
      categoryBytes: categoryBytes,
      topLevelFolders: topLevelFolders,
      rootBytes: rootBytes,
      largestFiles: largestFiles,
      duplicateGroups: duplicateGroups,
    );
  }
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
    deletedPhysical: Value(node.deletedClock?.physicalMillis),
    deletedCounter: Value(node.deletedClock?.counter),
    deletedDevice: Value(node.deletedClock?.deviceId),
    ext: Value(ext),
    category: Value(categoryIndexForNode(ext, node.kind.index)),
  );
}

({int priority, int staging}) _jobColumnsFromPayload(String payload) {
  try {
    final decoded = jsonDecode(payload);
    if (decoded is! Map) return (priority: 0, staging: 0);
    final rawPriority = decoded['priority'];
    final priority = rawPriority is int ? rawPriority : 0;
    final rawStaging = decoded['staging'];
    final staging = rawStaging == true ? 1 : 0;
    return (priority: priority, staging: staging);
  } on FormatException {
    return (priority: 0, staging: 0);
  }
}

JobRow _normalizeJobRow(JobRow job) {
  if (job.priority != null && job.staging != null) return job;
  final parsed = _jobColumnsFromPayload(job.payload);
  return job.copyWith(
    priority: Value(job.priority ?? parsed.priority),
    staging: Value(job.staging ?? parsed.staging),
  );
}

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

bool _isSafeRemoteParityVersionId(String versionId) {
  if (versionId.isEmpty ||
      versionId.length > 64 ||
      versionId == '.' ||
      versionId.contains('..') ||
      versionId.contains('/') ||
      versionId.contains('\\')) {
    return false;
  }
  for (final unit in versionId.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return false;
  }
  return true;
}

const int _combinedSearchCandidates = 1000;
const int _combinedTagCandidates = 500;
const int _combinedOcrCandidates = 500;

String _likeContainsPattern(String term) {
  final escaped = term
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
  return '%$escaped%';
}

List<({String tag, String source, int createdAt})> _normalizedTagEntries(
  Iterable<({String tag, String source, int createdAt})> tags,
) {
  final seen = <String>{};
  final result = <({String tag, String source, int createdAt})>[];
  for (final entry in tags) {
    final tag = normalizeTag(entry.tag);
    if (tag.isEmpty || !seen.add(tag)) continue;
    final source = entry.source.trim();
    result.add((
      tag: tag,
      source: source.isEmpty ? 'user' : source,
      createdAt: entry.createdAt,
    ));
    if (result.length >= maxTagsPerNode) break;
  }
  return result;
}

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

const _partialIndexStatements = <String>[
  'CREATE INDEX IF NOT EXISTS nodes_live_kind_ext ON nodes (kind, ext) '
      'WHERE deleted_physical IS NULL',
  'CREATE INDEX IF NOT EXISTS nodes_trashed ON nodes (id) '
      'WHERE deleted_physical IS NOT NULL',
];

const _performanceIndexStatements = <String>[
  'CREATE INDEX IF NOT EXISTS nodes_live_kind_ext_updated ON nodes '
      '(kind, ext, updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC) WHERE deleted_physical IS NULL',
  'CREATE INDEX IF NOT EXISTS file_versions_node_created_size '
      'ON file_versions (node_id, created_physical DESC, '
      'created_counter DESC, created_device DESC, size)',
  'CREATE INDEX IF NOT EXISTS nodes_live_kind_cat_updated ON nodes '
      '(kind, category, updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC) WHERE deleted_physical IS NULL',
  'CREATE INDEX IF NOT EXISTS nodes_live_kind_updated ON nodes '
      '(kind, updated_physical DESC, updated_counter DESC, '
      'updated_device DESC, id ASC) WHERE deleted_physical IS NULL',
  'CREATE INDEX IF NOT EXISTS nodes_deleted_physical ON nodes '
      '(deleted_physical, id) WHERE deleted_physical IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS jobs_claim_order ON jobs '
      '(state, staging, priority DESC, created_at ASC, id ASC)',
  'CREATE INDEX IF NOT EXISTS file_versions_dedup_hash ON file_versions '
      "(dedup_hash) WHERE dedup_hash != ''",
  'CREATE INDEX IF NOT EXISTS parts_remote_file_id ON parts (remote_file_id)',
  'CREATE INDEX IF NOT EXISTS bundle_entries_bundle_id ON bundle_entries '
      '(bundle_id)',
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
void _androidCipherIsolateSetup() {
  open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
}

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
    // Keep sorts and CTE scratch tables in RAM, and give the page cache
    // 16 MiB so library and recent scans stay warm across watch emissions.
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
    db.execute('PRAGMA temp_store = MEMORY');
    db.execute('PRAGMA cache_size = -16000');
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

/// Test seam around the atomic replace in [_migratePlaintext].
typedef DatabaseMigrationReplace = void Function(File temp, File target);

/// Failure-injection hook for database migration tests. Production leaves
/// this null and uses [File.renameSync].
DatabaseMigrationReplace? debugDatabaseMigrationReplace;

/// Converts a plaintext database to SQLCipher in place.
///
/// The plaintext file is attached as `plain_db` (with an empty key, so the
/// cipher does not try to decrypt it with the main key) to a fresh encrypted
/// `.migrating` file, every regular table is copied with its rowids, indexes,
/// FTS virtual tables, and triggers are recreated, and FTS indexes are
/// rebuilt from their content tables. Shadow tables of virtual tables are
/// never copied, since creating the virtual table recreates them. The
/// encrypted temp file is verified by row count, atomically renamed over the
/// original, verified again, and only then are the old sidecars scrubbed.
/// On failure before the replace the original and the temp file are kept so
/// the next open can retry; [DatabaseEncryptionError] is thrown.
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
    _checkEncryptedRowCounts(encDb, schema);
    encDb.execute('DETACH DATABASE plain_db');
    encDb.dispose();
    encDb = null;
    final replace = debugDatabaseMigrationReplace ??
        (File temp, File target) => temp.renameSync(target.path);
    replace(tempFile, file);
    _verifyEncryptedDatabase(file, databaseKeyHex, schema);
    _scrubAndDeleteSidecars(file);
    try {
      _deleteSidecars(tempFile);
    } on Object {
      // Sidecars of the temp name are harmless after a successful replace.
    }
  } on Object catch (error) {
    encDb?.dispose();
    if (error is DatabaseEncryptionError) rethrow;
    throw const DatabaseEncryptionError(
      'The local database could not be encrypted',
    );
  }
}

void _checkEncryptedRowCounts(Database db, _PlainSchema schema) {
  for (final entry in schema.countsByTable.entries) {
    final count = db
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
}

void _verifyEncryptedDatabase(
  File file,
  String databaseKeyHex,
  _PlainSchema schema,
) {
  final db = sqlite3.open(file.path);
  try {
    db.execute('PRAGMA key = "x\'$databaseKeyHex\'"');
    if (db.select('PRAGMA cipher_version').isEmpty) {
      throw const DatabaseEncryptionError(
        'SQLCipher is not available on this device',
      );
    }
    _checkEncryptedRowCounts(db, schema);
  } finally {
    db.dispose();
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

/// Best effort scrub and unlink of plaintext journal sidecars after the
/// encrypted database is confirmed at the live path.
void _scrubAndDeleteSidecars(File file) {
  for (final suffix in _sidecarSuffixes) {
    final sidecar = File('${file.path}$suffix');
    if (!sidecar.existsSync()) continue;
    _overwriteWithZeros(sidecar);
    try {
      sidecar.deleteSync();
    } on Object {
      // Best effort only. The encrypted database is already confirmed.
    }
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
    // Best effort only. Callers delete the scrubbed file or sidecar after.
  }
}
