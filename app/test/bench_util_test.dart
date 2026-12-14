import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/bench/synthetic_index.dart';
import 'package:orbit/core_models/models.dart';

String _signature(List<OrbitNode> nodes) => nodes
    .map((node) => '${node.id}|${node.parentId}|${node.name}|${node.kind}')
    .join('\n');

void main() {
  test('same seed builds the same tree', () {
    final first = generateSyntheticTree(
      nodeCount: 200,
      fanOut: 4,
      seed: 7,
    );
    final second = generateSyntheticTree(
      nodeCount: 200,
      fanOut: 4,
      seed: 7,
    );
    expect(_signature(second), _signature(first));
  });

  test('a different seed builds a different tree', () {
    final first = generateSyntheticTree(
      nodeCount: 200,
      fanOut: 4,
      seed: 7,
    );
    final other = generateSyntheticTree(
      nodeCount: 200,
      fanOut: 4,
      seed: 8,
    );
    expect(_signature(other), isNot(_signature(first)));
  });

  test('tree fills the requested count with resolvable parents', () {
    final nodes = generateSyntheticTree(
      nodeCount: 120,
      fanOut: 3,
      seed: 1,
    );
    expect(nodes.length, 120);
    expect(nodes.first.parentId, isNull);
    final ids = nodes.map((node) => node.id).toSet();
    expect(ids.length, nodes.length);
    expect(
      nodes.every(
        (node) => node.parentId == null || ids.contains(node.parentId),
      ),
      isTrue,
    );
  });

  test('empty node count yields no nodes and bad fan-out is rejected', () {
    expect(
      generateSyntheticTree(nodeCount: 0, fanOut: 4, seed: 1),
      isEmpty,
    );
    expect(
      () => generateSyntheticTree(nodeCount: 10, fanOut: 0, seed: 1),
      throwsArgumentError,
    );
  });
}
