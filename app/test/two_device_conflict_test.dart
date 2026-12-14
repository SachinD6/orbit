import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_sync/op_log.dart';

int _tick = 0;

HybridClock _clock(String device, {required int physical, int counter = 0}) =>
    HybridClock(
      physicalMillis: physical,
      counter: counter,
      deviceId: device,
    );

OrbitOp _op({
  required String id,
  required HybridClock clock,
  required OpKind kind,
  required String nodeId,
  String? name,
  String? parentId,
  String? versionId,
}) =>
    OrbitOp(
      id: id,
      clock: clock,
      deviceId: clock.deviceId,
      kind: kind,
      nodeId: nodeId,
      name: name,
      parentId: parentId,
      versionId: versionId,
    );

Map<String, OrbitNode> _replay(List<OrbitOp> ops) {
  final ordered = [...ops]..sort((a, b) => a.clock.compareTo(b.clock));
  final reducer = OpReducer();
  for (final op in ordered) {
    reducer.apply(op);
  }
  return reducer.nodes;
}

void main() {
  test('rename on one device and move on another merge per field', () {
    _tick = 0;
    final create = _op(
      id: 'create',
      clock: _clock('a', physical: 1000, counter: _tick++),
      kind: OpKind.createFolder,
      nodeId: 'node-1',
      name: 'Photos',
    );
    final rename = _op(
      id: 'rename',
      clock: _clock('a', physical: 1000, counter: _tick++),
      kind: OpKind.rename,
      nodeId: 'node-1',
      name: 'Pictures',
    );
    final move = _op(
      id: 'move',
      clock: _clock('b', physical: 1000, counter: _tick++),
      kind: OpKind.move,
      nodeId: 'node-1',
      parentId: 'folder-2',
    );

    for (final order in [
      [create, rename, move],
      [create, move, rename],
    ]) {
      final merged = _replay(order).values.single;
      expect(merged.name, 'Pictures');
      expect(merged.parentId, 'folder-2');
    }
  });

  test('same field conflict resolves by clock, then device id', () {
    final create = _op(
      id: 'create',
      clock: _clock('a', physical: 1000, counter: 0),
      kind: OpKind.createFolder,
      nodeId: 'node-1',
      name: 'Start',
    );
    final later = _op(
      id: 'rename-b',
      clock: _clock('b', physical: 2000, counter: 0),
      kind: OpKind.rename,
      nodeId: 'node-1',
      name: 'Later',
    );
    final earlier = _op(
      id: 'rename-a',
      clock: _clock('a', physical: 1500, counter: 0),
      kind: OpKind.rename,
      nodeId: 'node-1',
      name: 'Earlier',
    );
    final tieB = _op(
      id: 'rename-tie-b',
      clock: _clock('b', physical: 3000, counter: 0),
      kind: OpKind.rename,
      nodeId: 'node-1',
      name: 'Tie B',
    );
    final tieC = _op(
      id: 'rename-tie-c',
      clock: _clock('c', physical: 3000, counter: 0),
      kind: OpKind.rename,
      nodeId: 'node-1',
      name: 'Tie C',
    );

    final forwards = _replay([create, later, earlier, tieB, tieC]).values.single;
    final backwards = _replay([tieC, tieB, earlier, later, create])
        .values
        .single;
    expect(forwards.name, 'Tie C');
    expect(backwards.name, 'Tie C');
    expect(forwards.updatedClock.deviceId, 'c');
  });

  test('delete on one device and rename on another keeps the tombstone', () {
    final create = _op(
      id: 'create',
      clock: _clock('a', physical: 1000, counter: 0),
      kind: OpKind.createFolder,
      nodeId: 'node-1',
      name: 'Drafts',
    );
    final delete = _op(
      id: 'delete',
      clock: _clock('a', physical: 2000, counter: 0),
      kind: OpKind.deleteTombstone,
      nodeId: 'node-1',
    );
    final rename = _op(
      id: 'rename',
      clock: _clock('b', physical: 3000, counter: 0),
      kind: OpKind.rename,
      nodeId: 'node-1',
      name: 'Archive',
    );

    final merged = _replay([rename, delete, create]).values.single;
    expect(merged.name, 'Archive');
    expect(merged.isDeleted, isTrue);
    expect(merged.deletedClock!.deviceId, 'a');
  });

  test('restore after delete converges regardless of delivery order', () {
    final create = _op(
      id: 'create',
      clock: _clock('a', physical: 1000, counter: 0),
      kind: OpKind.createFolder,
      nodeId: 'node-1',
      name: 'Notes',
    );
    final delete = _op(
      id: 'delete',
      clock: _clock('a', physical: 2000, counter: 0),
      kind: OpKind.deleteTombstone,
      nodeId: 'node-1',
    );
    final restore = _op(
      id: 'restore',
      clock: _clock('b', physical: 3000, counter: 0),
      kind: OpKind.restore,
      nodeId: 'node-1',
    );

    for (final order in [
      [create, delete, restore],
      [restore, delete, create],
    ]) {
      final merged = _replay(order).values.single;
      expect(merged.isDeleted, isFalse);
    }
  });
}
