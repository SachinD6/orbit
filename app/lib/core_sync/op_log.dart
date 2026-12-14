import '../core_models/models.dart';

/// Last-write-wins reducer over the op log, decided per field by
/// [HybridClock] comparison. Field clocks are tracked beside each node so
/// a newer rename does not block an older move and vice versa.
class OpReducer {
  final Map<String, OrbitNode> _nodes = {};
  final Map<String, HybridClock> _nameClock = {};
  final Map<String, HybridClock> _parentClock = {};
  final Map<String, HybridClock> _versionClock = {};
  final Map<String, String> currentVersionByNode = {};

  Map<String, OrbitNode> get nodes => Map.unmodifiable(_nodes);

  void apply(OrbitOp op) {
    switch (op.kind) {
      case OpKind.createFolder:
        _createFolder(op);
      case OpKind.putVersion:
        _putVersion(op);
      case OpKind.rename:
        _rename(op);
      case OpKind.move:
        _move(op);
      case OpKind.deleteTombstone:
        _delete(op);
      case OpKind.restore:
        _restore(op);
      case OpKind.purge:
        _purge(op);
    }
  }

  void _createFolder(OrbitOp op) {
    if (_nodes.containsKey(op.nodeId)) {
      _rename(op);
      _move(op);
      return;
    }
    _nodes[op.nodeId] = OrbitNode(
      id: op.nodeId,
      parentId: op.parentId,
      name: op.name ?? '',
      kind: NodeKind.folder,
      createdClock: op.clock,
      updatedClock: op.clock,
    );
    _nameClock[op.nodeId] = op.clock;
    _parentClock[op.nodeId] = op.clock;
  }

  void _putVersion(OrbitOp op) {
    final node = _nodes[op.nodeId] ?? _createFileNode(op);
    final clock = _versionClock[op.nodeId];
    if (clock == null || op.clock > clock) {
      _versionClock[op.nodeId] = op.clock;
      if (op.versionId != null || op.name != null) {
        currentVersionByNode[op.nodeId] = op.versionId ?? '';
      }
      _touch(node, op.clock);
      if (op.name != null) _rename(op);
    }
  }

  OrbitNode _createFileNode(OrbitOp op) {
    final node = OrbitNode(
      id: op.nodeId,
      parentId: op.parentId,
      name: op.name ?? '',
      kind: NodeKind.fileNode,
      createdClock: op.clock,
      updatedClock: op.clock,
    );
    _nodes[op.nodeId] = node;
    _nameClock[op.nodeId] = op.clock;
    _parentClock[op.nodeId] = op.clock;
    return node;
  }

  void _rename(OrbitOp op) {
    final node = _nodes[op.nodeId];
    if (node == null || op.name == null) return;
    final clock = _nameClock[op.nodeId];
    if (clock == null || op.clock >= clock) {
      _nameClock[op.nodeId] = op.clock;
      node.name = op.name!;
      _touch(node, op.clock);
    }
  }

  void _move(OrbitOp op) {
    final node = _nodes[op.nodeId];
    if (node == null) return;
    final clock = _parentClock[op.nodeId];
    if (clock == null || op.clock >= clock) {
      _parentClock[op.nodeId] = op.clock;
      node.parentId = op.parentId;
      _touch(node, op.clock);
    }
  }

  void _delete(OrbitOp op) {
    final node = _nodes[op.nodeId];
    if (node == null) return;
    final deleted = node.deletedClock;
    if (deleted == null || op.clock > deleted) {
      node.deletedClock = op.clock;
      _touch(node, op.clock);
    }
  }

  void _restore(OrbitOp op) {
    final node = _nodes[op.nodeId];
    final deleted = node?.deletedClock;
    if (node == null || deleted == null) return;
    if (op.clock > deleted) {
      node.deletedClock = null;
      _touch(node, op.clock);
    }
  }

  void _purge(OrbitOp op) {
    final node = _nodes[op.nodeId];
    if (node == null) return;
    if (op.clock >= node.updatedClock) {
      _nodes.remove(op.nodeId);
      currentVersionByNode.remove(op.nodeId);
      _nameClock.remove(op.nodeId);
      _parentClock.remove(op.nodeId);
      _versionClock.remove(op.nodeId);
    }
  }

  void _touch(OrbitNode node, HybridClock clock) {
    if (clock > node.updatedClock) node.updatedClock = clock;
  }

  /// Replay only ops at or before [clockBound], in clock order.
  /// This powers time travel over the node map.
  static Map<String, OrbitNode> replayTo(
    List<OrbitOp> ops,
    HybridClock clockBound,
  ) {
    final reducer = OpReducer();
    final ordered = ops.where((op) => op.clock <= clockBound).toList()
      ..sort((a, b) => a.clock.compareTo(b.clock));
    for (final op in ordered) {
      reducer.apply(op);
    }
    return reducer.nodes;
  }
}
