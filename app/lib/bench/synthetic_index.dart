import '../core_models/models.dart';

const List<String> syntheticNameWords = <String>[
  'alpha',
  'bravo',
  'charlie',
  'delta',
  'echo',
  'foxtrot',
  'golf',
  'hotel',
  'india',
  'juliet',
  'kilo',
  'lima',
  'mike',
  'november',
  'oscar',
  'papa',
];

/// Build a deterministic seeded tree of [nodeCount] nodes where every folder
/// holds at most [fanOut] direct children. The root is a folder and is
/// included in [nodeCount].
///
/// The first child of every folder is always a folder, so the tree always
/// reaches [nodeCount] regardless of seed. Remaining children are folders or
/// files from the seeded stream.
List<OrbitNode> generateSyntheticTree({
  required int nodeCount,
  required int fanOut,
  int seed = 1,
}) {
  if (fanOut <= 0) throw ArgumentError.value(fanOut, 'fanOut');
  if (nodeCount <= 0) return <OrbitNode>[];
  final random = XorShift32(seed);
  final nodes = <OrbitNode>[
    _node(
      id: 'n0',
      parentId: null,
      name: 'root',
      kind: NodeKind.folder,
      ordinal: 0,
    ),
  ];
  var nextId = 1;
  for (var cursor = 0; cursor < nodes.length && nextId < nodeCount; cursor++) {
    final parent = nodes[cursor];
    if (parent.kind != NodeKind.folder) continue;
    for (var child = 0; child < fanOut && nextId < nodeCount; child++) {
      nodes.add(
        _node(
          id: 'n$nextId',
          parentId: parent.id,
          name:
              '${syntheticNameWords[random.nextInt(syntheticNameWords.length)]}-$nextId',
          kind: _childKind(random, isFirst: child == 0),
          ordinal: nextId,
        ),
      );
      nextId++;
    }
  }
  return nodes;
}

NodeKind _childKind(XorShift32 random, {required bool isFirst}) {
  if (isFirst) return NodeKind.folder;
  return random.nextInt(5) == 0 ? NodeKind.fileNode : NodeKind.folder;
}

OrbitNode _node({
  required String id,
  required String? parentId,
  required String name,
  required NodeKind kind,
  required int ordinal,
}) {
  final clock = HybridClock(
    physicalMillis: 1700000000000 + ordinal,
    counter: ordinal,
    deviceId: 'bench',
  );
  return OrbitNode(
    id: id,
    parentId: parentId,
    name: name,
    kind: kind,
    createdClock: clock,
    updatedClock: clock,
  );
}

/// Deterministic PRNG for synthetic trees. Same seed, same stream.
class XorShift32 {
  XorShift32(int seed) : _state = (seed == 0 ? 0x9E3779B9 : seed) & 0xFFFFFFFF;

  int _state;

  int nextInt(int max) {
    var x = _state;
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    _state = x & 0xFFFFFFFF;
    return _state % max;
  }
}
