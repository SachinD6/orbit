import '../core_models/models.dart';

/// In-memory node index. Drift persistence is a follow-up unit.
/// Tombstoned nodes are hidden from children and search results.
class OrbitIndex {
  final Map<String, OrbitNode> _byId = {};

  void addNode(OrbitNode node) {
    _byId[node.id] = node;
  }

  List<OrbitNode> childrenOf(String? parentId) {
    final children = _byId.values
        .where((n) => !n.isDeleted && n.parentId == parentId)
        .toList()
      ..sort(_byNameThenId);
    return children;
  }

  List<OrbitNode> searchByNamePrefix(String prefix) {
    final needle = prefix.toLowerCase();
    final hits = _byId.values
        .where((n) => !n.isDeleted && n.name.toLowerCase().startsWith(needle))
        .toList()
      ..sort(_byNameThenId);
    return hits;
  }

  int _byNameThenId(OrbitNode a, OrbitNode b) {
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  }
}
