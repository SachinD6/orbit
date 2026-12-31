import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../db/database.dart';
import '../vault/vault_service.dart';

/// Persists Safe Folder node membership in the encrypted settings table so no
/// schema version bump is required and existing vaults remain readable.
///
/// Items in the Safe Folder stay encrypted in the vault like every other file,
/// are excluded from normal Library, Recent, Category, and Search views, and
/// can only be viewed after device authentication in [SafeFolderScreen].
class SafeFolderStore {
  SafeFolderStore(this._db);

  final OrbitDatabase _db;

  static const String settingsKey = VaultService.safeFolderIdsSetting;

  static Set<String> _decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>{};
      return <String>{
        for (final item in decoded)
          if (item is String && item.isNotEmpty) item,
      };
    } on Object {
      return <String>{};
    }
  }

  Future<Set<String>> ids() async {
    final row = await (_db.select(_db.settings)
          ..where((t) => t.key.equals(settingsKey)))
        .getSingleOrNull();
    return _decode(row?.value);
  }

  Stream<Set<String>> watchIds() {
    final query = _db.select(_db.settings)
      ..where((t) => t.key.equals(settingsKey));
    return query.watch().map(
        (rows) => rows.isEmpty ? const <String>{} : _decode(rows.first.value));
  }

  Future<bool> contains(String nodeId) async => (await ids()).contains(nodeId);

  Future<void> add(String nodeId) => addAll([nodeId]);

  Future<void> addAll(Iterable<String> nodeIds) async {
    final next = await ids();
    final before = next.length;
    for (final id in nodeIds) {
      if (id.isNotEmpty) next.add(id);
    }
    if (next.length == before) return;
    await _save(next);
  }

  Future<void> remove(String nodeId) => removeAll([nodeId]);

  Future<void> removeAll(Iterable<String> nodeIds) async {
    final next = await ids();
    final before = next.length;
    next.removeAll(nodeIds);
    if (next.length == before) return;
    await _save(next);
  }

  Future<void> _save(Set<String> ids) {
    final encoded = jsonEncode(ids.toList()..sort());
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(key: settingsKey, value: encoded),
        );
  }

  /// Streams live (non-deleted) nodes currently stored in the Safe Folder.
  Stream<List<NodeRow>> watchNodes() {
    return watchIds().asyncMap((safeIds) async {
      if (safeIds.isEmpty) return const <NodeRow>[];
      final query = _db.select(_db.nodes)
        ..where((n) => n.id.isIn(safeIds.toList()) & n.deletedPhysical.isNull())
        ..orderBy([(n) => OrderingTerm.asc(n.name)]);
      return query.get();
    });
  }
}

/// Expands [rootIds] through [parentById] to include every descendant id
/// while safely guarding against parent cycles.
Set<String> expandProtectedDescendants(
  Set<String> rootIds,
  Map<String, String?> parentById,
) {
  if (rootIds.isEmpty) return const <String>{};
  final childrenByParent = <String, List<String>>{};
  for (final entry in parentById.entries) {
    final parent = entry.value;
    if (parent == null) continue;
    (childrenByParent[parent] ??= <String>[]).add(entry.key);
  }
  final expanded = <String>{...rootIds};
  final queue = <String>[...rootIds];
  while (queue.isNotEmpty) {
    final current = queue.removeLast();
    final children = childrenByParent[current];
    if (children == null) continue;
    for (final child in children) {
      if (expanded.add(child)) queue.add(child);
    }
  }
  return expanded;
}

/// Loads all Safe Folder node ids together with every live descendant id.
Future<Set<String>> loadSafeFolderTreeIds(OrbitDatabase db) async {
  final safeIds = await SafeFolderStore(db).ids();
  if (safeIds.isEmpty) return const <String>{};
  final rows = await (db.select(db.nodes)
        ..where((n) => n.deletedPhysical.isNull()))
      .get();
  final parentById = <String, String?>{
    for (final row in rows) row.id: row.parentId,
  };
  return expandProtectedDescendants(safeIds, parentById);
}

/// Combines Safe Folder root ids with live node parents into a descendant-aware
/// exclusion set. Errors clear the failed input's readiness flag so stale data
/// is never emitted when the other input updates before recovery.
Stream<Set<String>> combineSafeFolderTreeStreams({
  required Stream<Set<String>> safeIdsStream,
  required Stream<Map<String, String?>> parentByIdStream,
}) {
  late StreamController<Set<String>> controller;
  StreamSubscription<Set<String>>? safeSub;
  StreamSubscription<Map<String, String?>>? nodesSub;
  var safe = const <String>{};
  var parentById = const <String, String?>{};
  var hasSafe = false;
  var hasNodes = false;

  void emit() {
    if (controller.isClosed || !hasSafe || !hasNodes) return;
    controller.add(expandProtectedDescendants(safe, parentById));
  }

  controller = StreamController<Set<String>>.broadcast(
    onListen: () {
      safeSub = safeIdsStream.listen(
        (ids) {
          safe = ids;
          hasSafe = true;
          emit();
        },
        onError: (Object error, StackTrace stackTrace) {
          hasSafe = false;
          controller.addError(error, stackTrace);
        },
      );
      nodesSub = parentByIdStream.listen(
        (map) {
          parentById = map;
          hasNodes = true;
          emit();
        },
        onError: (Object error, StackTrace stackTrace) {
          hasNodes = false;
          controller.addError(error, stackTrace);
        },
      );
    },
    onCancel: () {
      safeSub?.cancel();
      nodesSub?.cancel();
      safeSub = null;
      nodesSub = null;
    },
  );
  return controller.stream;
}

/// Streams Safe Folder root ids expanded to include every live descendant.
Stream<Set<String>> watchSafeFolderTreeIds(OrbitDatabase db) {
  return combineSafeFolderTreeStreams(
    safeIdsStream: SafeFolderStore(db).watchIds(),
    parentByIdStream: (db.select(db.nodes)
          ..where((n) => n.deletedPhysical.isNull()))
        .watch()
        .map(
          (rows) => <String, String?>{
            for (final row in rows) row.id: row.parentId,
          },
        ),
  );
}

/// Streams the union of archived (`hidden_nodes`) and Safe Folder node ids
/// (including every descendant of any Safe Folder folder) so normal library
/// views hide both sets immediately.
Stream<Set<String>> watchExcludedNodeIds(OrbitDatabase db) {
  late StreamController<Set<String>> controller;
  StreamSubscription<Set<String>>? hiddenSub;
  StreamSubscription<Set<String>>? safeTreeSub;
  var hidden = const <String>{};
  var safeTree = const <String>{};
  var hasHidden = false;
  var hasSafeTree = false;

  void emit() {
    if (controller.isClosed || !hasHidden || !hasSafeTree) return;
    controller.add({...hidden, ...safeTree});
  }

  controller = StreamController<Set<String>>.broadcast(
    onListen: () {
      hiddenSub = db.watchHiddenIds().listen(
        (ids) {
          hidden = ids;
          hasHidden = true;
          emit();
        },
        onError: (Object error, StackTrace stackTrace) {
          hasHidden = false;
          controller.addError(error, stackTrace);
        },
      );
      safeTreeSub = watchSafeFolderTreeIds(db).listen(
        (ids) {
          safeTree = ids;
          hasSafeTree = true;
          emit();
        },
        onError: (Object error, StackTrace stackTrace) {
          hasSafeTree = false;
          controller.addError(error, stackTrace);
        },
      );
    },
    onCancel: () {
      hiddenSub?.cancel();
      safeTreeSub?.cancel();
      hiddenSub = null;
      safeTreeSub = null;
    },
  );
  return controller.stream;
}
