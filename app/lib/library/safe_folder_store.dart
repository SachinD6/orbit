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

/// Streams the union of archived (`hidden_nodes`) and Safe Folder node ids so
/// every normal library view hides both sets immediately.
Stream<Set<String>> watchExcludedNodeIds(OrbitDatabase db) {
  late StreamController<Set<String>> controller;
  StreamSubscription<Set<String>>? hiddenSub;
  StreamSubscription<Set<String>>? safeSub;
  var hidden = const <String>{};
  var safe = const <String>{};
  var hasHidden = false;
  var hasSafe = false;

  void emit() {
    if (controller.isClosed || !hasHidden || !hasSafe) return;
    controller.add({...hidden, ...safe});
  }

  controller = StreamController<Set<String>>.broadcast(
    onListen: () {
      hiddenSub = db.watchHiddenIds().listen(
        (ids) {
          hidden = ids;
          hasHidden = true;
          emit();
        },
        onError: controller.addError,
      );
      safeSub = SafeFolderStore(db).watchIds().listen(
        (ids) {
          safe = ids;
          hasSafe = true;
          emit();
        },
        onError: controller.addError,
      );
    },
    onCancel: () {
      hiddenSub?.cancel();
      safeSub?.cancel();
      hiddenSub = null;
      safeSub = null;
    },
  );
  return controller.stream;
}
