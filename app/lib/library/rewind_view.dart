import '../core_models/models.dart';
import '../core_sync/op_log.dart';

class RewindEntry {
  const RewindEntry({
    required this.node,
    required this.goneNow,
    required this.restoreName,
  });

  /// The node as it stood at the chosen moment.
  final OrbitNode node;
  final bool goneNow;

  /// The historical name to put back, when the live node has another name.
  final String? restoreName;
}

class RewindView {
  const RewindView({
    required this.folderName,
    required this.folderRestoreName,
    required this.entries,
  });

  /// The folder name at the chosen moment, empty when it did not exist yet.
  final String folderName;
  final String? folderRestoreName;
  final List<RewindEntry> entries;
}

/// Rebuilds one folder at [bound] and marks every row that is gone now.
RewindView rewindView({
  required List<OrbitOp> ops,
  required String? folderId,
  required HybridClock bound,
  required Map<String, OrbitNode> current,
  required HybridClock now,
}) {
  final nodes = OpReducer.replayTo(ops, bound);
  final renamed = _latestRenames(ops);
  final folder = folderId == null ? null : nodes[folderId];
  final entries = <RewindEntry>[
    for (final node in nodes.values)
      if (node.parentId == folderId) _entry(node, current, renamed, now),
  ]..sort(_byFolderThenName);
  return RewindView(
    folderName: folder?.name ?? '',
    folderRestoreName: _restoreName(folder, current, renamed, now),
    entries: entries,
  );
}

RewindEntry _entry(
  OrbitNode node,
  Map<String, OrbitNode> current,
  Map<String, HybridClock> renamed,
  HybridClock now,
) {
  final live = current[node.id];
  final gone = live == null || live.isDeleted;
  return RewindEntry(
    node: node,
    goneNow: gone,
    restoreName: gone ? null : _restoreName(node, current, renamed, now),
  );
}

String? _restoreName(
  OrbitNode? historical,
  Map<String, OrbitNode> current,
  Map<String, HybridClock> renamed,
  HybridClock now,
) {
  final live = historical == null ? null : current[historical.id];
  if (historical == null || live == null || live.isDeleted) return null;
  final latest = renamed[historical.id];
  if (latest == null || latest >= now) return null;
  return live.name == historical.name ? null : historical.name;
}

Map<String, HybridClock> _latestRenames(List<OrbitOp> ops) {
  final latest = <String, HybridClock>{};
  for (final op in ops) {
    if (op.kind != OpKind.rename) continue;
    final known = latest[op.nodeId];
    if (known == null || op.clock > known) latest[op.nodeId] = op.clock;
  }
  return latest;
}

int _byFolderThenName(RewindEntry a, RewindEntry b) {
  final byKind = a.node.kind.index.compareTo(b.node.kind.index);
  if (byKind != 0) return byKind;
  final byName = a.node.name.toLowerCase().compareTo(b.node.name.toLowerCase());
  return byName != 0 ? byName : a.node.id.compareTo(b.node.id);
}
