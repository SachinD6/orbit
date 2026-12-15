import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';

JobRow _job(
  String id, {
  required int createdAt,
  JobState state = JobState.queued,
  String payload = '{}',
  int attempts = 0,
  int? updatedAt,
}) {
  return JobRow(
    id: id,
    kind: 'upload',
    state: state.index,
    payload: payload,
    attempts: attempts,
    nextRunAt: 0,
    createdAt: createdAt,
    updatedAt: updatedAt ?? createdAt,
  );
}

void main() {
  late OrbitDatabase db;

  setUp(() {
    db = OrbitDatabase.memory();
  });

  tearDown(() => db.close());

  test('jobs persist state index and order by createdAt then id', () async {
    await db.saveJob(
      _job('b', createdAt: 100, state: JobState.paused, payload: '{"n":1}'),
    );
    await db.saveJob(_job('c', createdAt: 200));
    await db.saveJob(
      _job(
        'a',
        createdAt: 100,
        state: JobState.failed,
        payload: '{"n":2}',
        attempts: 3,
      ),
    );

    final rows = await db.jobsNow();
    expect(rows.map((row) => row.id), ['a', 'b', 'c']);
    expect(rows[0].state, JobState.failed.index);
    expect(rows[0].attempts, 3);
    expect(rows[1].state, JobState.paused.index);
    expect(rows[1].payload, '{"n":1}');
    expect(rows[2].state, JobState.queued.index);
  });

  test('updateJob changes a row and deleteJob removes it', () async {
    await db.saveJob(_job('a', createdAt: 10));
    await db.updateJob(
      _job(
        'a',
        createdAt: 10,
        state: JobState.complete,
        payload: '{"done":true}',
        attempts: 1,
        updatedAt: 50,
      ),
    );
    final updated = (await db.jobsNow()).single;
    expect(updated.state, JobState.complete.index);
    expect(updated.payload, '{"done":true}');
    expect(updated.attempts, 1);
    expect(updated.updatedAt, 50);

    await db.deleteJob('a');
    expect(await db.jobsNow(), isEmpty);
  });

  test('watchJobs emits saved, updated, and deleted jobs in order', () async {
    await db.saveJob(_job('b', createdAt: 20));
    await db.saveJob(_job('a', createdAt: 20));
    final initial = await db.watchJobs().first;
    expect(initial.map((row) => row.id), ['a', 'b']);

    final paused = db.watchJobs().firstWhere(
          (rows) => rows.any(
            (row) => row.id == 'a' && row.state == JobState.paused.index,
          ),
        );
    await db.updateJob(
      _job('a', createdAt: 20, state: JobState.paused, updatedAt: 99),
    );
    expect(
      (await paused).firstWhere((row) => row.id == 'a').state,
      JobState.paused.index,
    );

    final removed = db.watchJobs().firstWhere(
          (rows) => rows.every((row) => row.id != 'b'),
        );
    await db.deleteJob('b');
    expect((await removed).map((row) => row.id), ['a']);
  });
}
