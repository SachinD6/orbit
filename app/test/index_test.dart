import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_index/index.dart';
import 'package:orbit/core_models/models.dart';

HybridClock _clock() => const HybridClock(
      physicalMillis: 1000,
      counter: 1,
      deviceId: 'dev-a',
    );

OrbitNode _node(
  String id,
  String? parentId,
  String name, {
  NodeKind kind = NodeKind.fileNode,
  HybridClock? deletedClock,
}) {
  return OrbitNode(
    id: id,
    parentId: parentId,
    name: name,
    kind: kind,
    createdClock: _clock(),
    updatedClock: _clock(),
    deletedClock: deletedClock,
  );
}

void main() {
  test('children listing by parent', () {
    final index = OrbitIndex()
      ..addNode(_node('folder-1', null, 'Docs', kind: NodeKind.folder))
      ..addNode(_node('a', 'folder-1', 'alpha.txt'))
      ..addNode(_node('b', 'folder-1', 'beta.txt'))
      ..addNode(_node('c', null, 'root.txt'));
    expect(index.childrenOf(null).map((n) => n.id), ['folder-1', 'c']);
    expect(index.childrenOf('folder-1').map((n) => n.id), ['a', 'b']);
  });

  test('prefix search is lowercase plain prefix', () {
    final index = OrbitIndex()
      ..addNode(_node('a', null, 'Alpha report'))
      ..addNode(_node('b', null, 'alphabet.txt'))
      ..addNode(_node('c', null, 'Beta notes'));
    expect(index.searchByNamePrefix('ALP').map((n) => n.id), ['a', 'b']);
    expect(index.searchByNamePrefix('bet').map((n) => n.id), ['c']);
    expect(index.searchByNamePrefix('zzz'), isEmpty);
  });

  test('tombstoned nodes are hidden', () {
    final index = OrbitIndex()
      ..addNode(_node('a', null, 'gone.txt', deletedClock: _clock()))
      ..addNode(_node('b', null, 'kept.txt'));
    expect(index.childrenOf(null).map((n) => n.id), ['b']);
    expect(index.searchByNamePrefix('gone'), isEmpty);
  });
}
