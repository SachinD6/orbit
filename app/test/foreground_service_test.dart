import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/transfers/foreground_service.dart';
import 'package:orbit/transfers/transfer_queue.dart';

class _FakePlatform {
  final starts = <String>[];
  final updates = <String>[];
  var stops = 0;
  var throwOnStart = false;
  var startDelay = Duration.zero;

  String? lastTitle;

  Future<bool> start({required String title, required String text}) async {
    lastTitle = title;
    if (throwOnStart) throw StateError('no platform channel');
    if (startDelay > Duration.zero) await Future<void>.delayed(startDelay);
    starts.add(text);
    return true;
  }

  Future<bool> update({required String title, required String text}) async {
    lastTitle = title;
    updates.add(text);
    return true;
  }

  Future<void> stop() async {
    stops++;
  }
}

UploadJob _job({
  String name = 'holiday.mp4',
  int size = 4096,
  int totalBlocks = 4,
  int bytesDone = 0,
}) {
  return UploadJob(
    id: 'job-1',
    nodeId: 'node-1',
    uploadId: 'upload-1',
    parentId: null,
    name: name,
    size: size,
    blockSize: 1024,
    partBlockCount: 16,
    totalBlocks: totalBlocks,
    wrappedFileKey: 'd3JhcA==',
    bytesDone: bytesDone,
  );
}

JobRow _row(JobState state, UploadJob job) => JobRow(
      id: job.id,
      kind: uploadJobKind,
      state: state.index,
      payload: jsonEncode(job.toJson()),
      attempts: 0,
      nextRunAt: 0,
      createdAt: 1,
      updatedAt: 1,
    );

Future<void> _flush() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _FakePlatform platform;
  late TransferForegroundService service;

  setUp(() {
    platform = _FakePlatform();
    service = TransferForegroundService(
      starter: platform.start,
      updater: platform.update,
      stopper: platform.stop,
    );
  });

  tearDown(() async {
    await service.stop();
  });

  test('starts once when the first active job appears on the stream', () async {
    final jobs = StreamController<List<JobRow>>();
    addTearDown(jobs.close);
    expect(await service.watchJobs(jobs.stream), isTrue);

    jobs.add([_row(JobState.active, _job())]);
    await _flush();
    jobs.add([_row(JobState.active, _job())]);
    await _flush();

    expect(platform.starts, hasLength(1));
    expect(platform.stops, 0);
    expect(platform.updates, isEmpty);
  });

  test('notification text stays generic and carries percent', () async {
    final job = _job(bytesDone: _job().bytesTotal ~/ 2);
    final expectedPercent = (job.bytesDone * 100 / job.bytesTotal).round();

    expect(await service.update([_row(JobState.active, job)]), isTrue);

    expect(platform.lastTitle, 'Orbit is transferring');
    expect(platform.starts.single, '$expectedPercent% complete');
    expect(platform.starts.single, isNot(contains('Orbit is transferring')));
    expect(platform.starts.single, isNot(contains('holiday.mp4')));
  });

  test('a queued job also starts the generic service', () async {
    expect(
      await service.update([_row(JobState.queued, _job(name: 'queued.bin'))]),
      isTrue,
    );

    expect(platform.lastTitle, 'Orbit is transferring');
    expect(platform.starts.single, endsWith('complete'));
    expect(platform.starts.single, isNot(contains('Orbit is transferring')));
    expect(platform.starts.single, isNot(contains('queued.bin')));
  });

  test('stops when jobs complete and stays stopped', () async {
    await service.update([_row(JobState.active, _job())]);
    expect(await service.update([_row(JobState.complete, _job())]), isTrue);
    expect(await service.update([_row(JobState.complete, _job())]), isTrue);
    expect(await service.update(const []), isTrue);

    expect(platform.starts, hasLength(1));
    expect(platform.stops, 1);
  });

  test('pause with no queued work does not keep the service running', () async {
    expect(await service.update([_row(JobState.paused, _job())]), isTrue);
    expect(platform.starts, isEmpty);
    expect(platform.stops, 0);

    await service.update([_row(JobState.active, _job())]);
    expect(await service.update([_row(JobState.paused, _job())]), isTrue);

    expect(platform.starts, hasLength(1));
    expect(platform.stops, 1);
  });

  test('rapid concurrent updates do not double start', () async {
    platform.startDelay = const Duration(milliseconds: 20);

    final results = await Future.wait([
      service.update([_row(JobState.active, _job())]),
      service.update([_row(JobState.active, _job())]),
      service.update([_row(JobState.active, _job())]),
    ]);

    expect(results, everyElement(isTrue));
    expect(platform.starts, hasLength(1));
  });

  test('notification rewrites are throttled to once per second', () async {
    var now = DateTime(2026, 1, 1, 12);
    final throttled = TransferForegroundService(
      starter: platform.start,
      updater: platform.update,
      stopper: platform.stop,
      clock: () => now,
    );
    addTearDown(throttled.stop);

    await throttled.update([_row(JobState.active, _job(bytesDone: 0))]);
    now = now.add(const Duration(milliseconds: 500));
    await throttled.update(
      [_row(JobState.active, _job(bytesDone: _job().bytesTotal))],
    );
    expect(platform.updates, isEmpty);

    now = now.add(const Duration(seconds: 1));
    await throttled.update(
      [_row(JobState.active, _job(bytesDone: _job().bytesTotal))],
    );
    expect(platform.updates, hasLength(1));
    expect(platform.updates.single, contains('100%'));
  });

  test('a throwing starter is swallowed, reported false, and retried',
      () async {
    platform.throwOnStart = true;

    expect(await service.update([_row(JobState.active, _job())]), isFalse);
    expect(platform.starts, isEmpty);
    expect(platform.stops, 0);

    platform.throwOnStart = false;
    expect(await service.update([_row(JobState.active, _job())]), isTrue);
    expect(platform.starts, hasLength(1));
  });

  test('a throwing stopper is retried on the next snapshot', () async {
    var failStop = true;
    final flaky = TransferForegroundService(
      starter: platform.start,
      updater: platform.update,
      stopper: () async {
        if (failStop) throw StateError('stop failed');
        platform.stops++;
      },
    );
    addTearDown(flaky.stop);

    await flaky.update([_row(JobState.active, _job())]);
    expect(await flaky.update([_row(JobState.complete, _job())]), isFalse);

    failStop = false;
    expect(await flaky.update([_row(JobState.complete, _job())]), isTrue);
    expect(platform.stops, 1);
  });

  test('stop detaches the watcher and stops the service once', () async {
    final jobs = StreamController<List<JobRow>>();
    addTearDown(jobs.close);
    await service.watchJobs(jobs.stream);
    jobs.add([_row(JobState.active, _job())]);
    await _flush();
    expect(platform.starts, hasLength(1));

    await service.stop();
    await service.stop();
    jobs.add([_row(JobState.active, _job())]);
    await _flush();

    expect(platform.stops, 1);
    expect(platform.starts, hasLength(1));
  });
}
