import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_sync/op_log.dart';

HybridClock _clock(int millis, int counter, [String device = 'dev-a']) {
  return HybridClock(
    physicalMillis: millis,
    counter: counter,
    deviceId: device,
  );
}

OrbitOp _op(
  String id,
  HybridClock clock,
  OpKind kind, {
  String nodeId = 'node-1',
  String? name,
  String? parentId,
  String? versionId,
}) {
  return OrbitOp(
    id: id,
    clock: clock,
    deviceId: clock.deviceId,
    kind: kind,
    nodeId: nodeId,
    name: name,
    parentId: parentId,
    versionId: versionId,
  );
}

void main() {
  group('create rename delete restore', () {
    final create = _op(
      'op-1',
      _clock(1000, 1),
      OpKind.createFolder,
      name: 'original',
    );
    final rename = _op(
      'op-2',
      _clock(2000, 1),
      OpKind.rename,
      name: 'renamed',
    );
    final delete = _op(
      'op-3',
      _clock(3000, 1),
      OpKind.deleteTombstone,
    );
    final restore = _op('op-4', _clock(4000, 1), OpKind.restore);

    test('reducer applies the full sequence', () {
      final reducer = OpReducer();
      for (final op in [create, rename, delete]) {
        reducer.apply(op);
      }
      expect(reducer.nodes['node-1']!.name, 'renamed');
      expect(reducer.nodes['node-1']!.deletedClock, isNotNull);
      reducer.apply(restore);
      expect(reducer.nodes['node-1']!.deletedClock, isNull);
      expect(reducer.nodes['node-1']!.name, 'renamed');
    });

    test('restore older than delete does not clear tombstone', () {
      final reducer = OpReducer();
      reducer.apply(create);
      reducer.apply(delete);
      reducer.apply(_op('op-old', _clock(2500, 1), OpKind.restore));
      expect(reducer.nodes['node-1']!.deletedClock, isNotNull);
    });

    test('replayTo earlier clock shows old name and no tombstone', () {
      final ops = [restore, delete, rename, create];
      final early = OpReducer.replayTo(ops, _clock(1000, 1));
      expect(early['node-1']!.name, 'original');
      expect(early['node-1']!.deletedClock, isNull);
      final mid = OpReducer.replayTo(ops, _clock(2000, 1));
      expect(mid['node-1']!.name, 'renamed');
      final late = OpReducer.replayTo(ops, _clock(3000, 1));
      expect(late['node-1']!.deletedClock, isNotNull);
    });
  });

  test('older clock rename loses to newer clock rename', () {
    final reducer = OpReducer();
    reducer.apply(
      _op('c', _clock(1000, 1), OpKind.createFolder, name: 'base'),
    );
    reducer.apply(_op('new', _clock(5000, 1), OpKind.rename, name: 'newer'));
    reducer.apply(_op('old', _clock(2000, 1), OpKind.rename, name: 'older'));
    expect(reducer.nodes['node-1']!.name, 'newer');
  });

  test('clock order is physical, counter, deviceId', () {
    expect(_clock(1000, 2, 'dev-a'), greaterThan(_clock(1000, 1, 'dev-z')));
    expect(_clock(1000, 1, 'dev-b'), greaterThan(_clock(1000, 1, 'dev-a')));
    expect(_clock(2000, 0, 'dev-a'), greaterThan(_clock(1000, 99, 'dev-z')));
  });

  test('putVersion without versionId does not clear current version', () {
    final reducer = OpReducer();
    reducer.apply(
      _op(
        'put-1',
        _clock(1000, 1),
        OpKind.putVersion,
        name: 'doc.txt',
        versionId: 'v-1',
      ),
    );
    reducer.apply(
      _op(
        'put-2',
        _clock(2000, 1),
        OpKind.putVersion,
        name: 'doc-renamed.txt',
        versionId: null,
      ),
    );
    expect(reducer.currentVersionByNode['node-1'], 'v-1');
    expect(reducer.nodes['node-1']!.name, 'doc-renamed.txt');
  });

  test('move ignores self-parenting and descendant cycles', () {
    final reducer = OpReducer();
    reducer.apply(
      _op('a', _clock(1000, 1), OpKind.createFolder, nodeId: 'a', name: 'A'),
    );
    reducer.apply(
      _op(
        'b',
        _clock(1000, 2),
        OpKind.createFolder,
        nodeId: 'b',
        parentId: 'a',
        name: 'B',
      ),
    );
    reducer.apply(
      _op(
        'c',
        _clock(1000, 3),
        OpKind.createFolder,
        nodeId: 'c',
        parentId: 'b',
        name: 'C',
      ),
    );

    reducer.apply(
      _op('self', _clock(2000, 1), OpKind.move, nodeId: 'a', parentId: 'a'),
    );
    expect(reducer.nodes['a']!.parentId, isNull);

    reducer.apply(
      _op('cycle', _clock(3000, 1), OpKind.move, nodeId: 'a', parentId: 'c'),
    );
    expect(reducer.nodes['a']!.parentId, isNull);

    reducer.apply(
      _op(
        'valid',
        _clock(4000, 1),
        OpKind.move,
        nodeId: 'c',
        parentId: 'a',
      ),
    );
    expect(reducer.nodes['c']!.parentId, 'a');
  });

  test('move terminates cleanly when parent graph already contains a cycle',
      () {
    final reducer = OpReducer();
    reducer.seed([
      OrbitNode(
        id: 'x',
        parentId: 'y',
        name: 'X',
        kind: NodeKind.folder,
        createdClock: _clock(1000, 1),
        updatedClock: _clock(1000, 1),
      ),
      OrbitNode(
        id: 'y',
        parentId: 'x',
        name: 'Y',
        kind: NodeKind.folder,
        createdClock: _clock(1000, 1),
        updatedClock: _clock(1000, 1),
      ),
      OrbitNode(
        id: 'z',
        parentId: null,
        name: 'Z',
        kind: NodeKind.folder,
        createdClock: _clock(1000, 1),
        updatedClock: _clock(1000, 1),
      ),
    ]);

    reducer.apply(
      _op('m', _clock(2000, 1), OpKind.move, nodeId: 'z', parentId: 'x'),
    );
    expect(reducer.nodes['z']!.parentId, 'x');
  });

  test('job transition table', () {
    expect(canTransitionJob(JobState.queued, JobState.active), isTrue);
    expect(canTransitionJob(JobState.active, JobState.complete), isTrue);
    expect(canTransitionJob(JobState.paused, JobState.active), isTrue);
    expect(canTransitionJob(JobState.active, JobState.queued), isTrue);
    expect(canTransitionJob(JobState.paused, JobState.queued), isTrue);
    expect(canTransitionJob(JobState.failed, JobState.queued), isTrue);
    expect(canTransitionJob(JobState.complete, JobState.active), isFalse);
    expect(canTransitionJob(JobState.cancelled, JobState.queued), isFalse);
    expect(canTransitionJob(JobState.queued, JobState.complete), isFalse);
  });
}
