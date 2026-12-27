import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/transfers/adaptive_scheduler.dart';

class _ScheduledSleep {
  _ScheduledSleep(this.wakeAt, this.completer);

  final DateTime wakeAt;
  final Completer<bool> completer;
}

class _FakeClock {
  DateTime now = DateTime.utc(2026, 1, 1);
  final List<_ScheduledSleep> _pending = [];
  final List<Duration> requestedSleeps = [];

  Future<bool> sleep(Duration duration) {
    requestedSleeps.add(duration);
    if (duration <= Duration.zero) return Future<bool>.value(true);
    final completer = Completer<bool>();
    _pending.add(_ScheduledSleep(now.add(duration), completer));
    return completer.future;
  }

  Future<void> driveUntilComplete(Future<void> future) async {
    var done = false;
    Object? error;
    StackTrace? stackTrace;
    future.then(
      (_) => done = true,
      onError: (Object e, StackTrace s) {
        error = e;
        stackTrace = s;
        done = true;
      },
    );

    for (var step = 0; step < 5000 && !done; step++) {
      await pumpEventQueue(times: 20);
      if (done) break;
      if (_pending.isEmpty) {
        throw StateError('Simulation stalled with no pending sleeps.');
      }
      _pending.sort((a, b) => a.wakeAt.compareTo(b.wakeAt));
      now = _pending.first.wakeAt;
      final due =
          _pending.where((entry) => !entry.wakeAt.isAfter(now)).toList();
      _pending.removeWhere((entry) => !entry.wakeAt.isAfter(now));
      for (final entry in due) {
        if (!entry.completer.isCompleted) entry.completer.complete(true);
      }
    }
    if (!done) {
      throw StateError('Simulation did not finish within step budget.');
    }
    if (error != null) {
      Error.throwWithStackTrace(error!, stackTrace!);
    }
  }
}

void main() {
  test(
      '50-job simulation pauses on 420/429, halves, spaces, requeues, recovers',
      () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      maxFastConcurrency: 4,
      maxHeavyConcurrency: 2,
      cleanCommitsToGrow: 10,
      floodCommitSpacing: const Duration(milliseconds: 3100),
      minJitterMs: 300,
      maxJitterMs: 800,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(42),
    );
    addTearDown(scheduler.dispose);

    final states = <UploadRateLimitState>[];
    final subscription = scheduler.stateStream.listen(states.add);
    addTearDown(subscription.cancel);

    final queue = Queue<int>.of(List<int>.generate(50, (i) => i));
    final committed = <int>[];
    final committedSet = <int>{};
    final duplicateCommits = <int>[];
    final attemptsByJob = <int, int>{};
    final commitTimes = <({DateTime at, int jobId, int spacingMs})>[];
    final requeuedFront = <int>[];
    final floodWindows = <({DateTime trippedAt, DateTime cooldownUntil})>[];
    var injected420 = false;
    var injected429 = false;
    var sawActiveDuringCooldown = false;

    Future<void> worker(UploadLane lane) async {
      while (queue.isNotEmpty) {
        final jobId = queue.removeFirst();
        final attempt = (attemptsByJob[jobId] ?? 0) + 1;
        attemptsByJob[jobId] = attempt;
        try {
          await scheduler.runCommit<void>(
            lane,
            () async {
              final now = clock.now;
              for (final window in floodWindows) {
                if (now.isAfter(window.trippedAt) &&
                    now.isBefore(window.cooldownUntil)) {
                  sawActiveDuringCooldown = true;
                }
              }
              commitTimes.add((
                at: now,
                jobId: jobId,
                spacingMs: scheduler.currentState.minCommitSpacingMs,
              ));

              // Inject 420 FLOOD_WAIT_5 once on the 4th commit attempt, then
              // 429 FLOOD_WAIT_5 once on the very next commit after recovery.
              if (!injected420 && commitTimes.length == 4) {
                injected420 = true;
                throw const FloodWaitException(5);
              }
              if (injected420 && !injected429 && commitTimes.length == 5) {
                injected429 = true;
                throw const FloodWaitException(5);
              }

              // Simulate a short upload duration so workers overlap before
              // the breaker trips.
              await clock.sleep(const Duration(milliseconds: 50));

              if (!committedSet.add(jobId)) {
                duplicateCommits.add(jobId);
              }
              committed.add(jobId);
            },
          );
        } on FloodWaitException {
          final state = scheduler.currentState;
          final cooldownUntil = state.cooldownUntil;
          if (cooldownUntil != null) {
            floodWindows
                .add((trippedAt: clock.now, cooldownUntil: cooldownUntil));
            final waitMs = cooldownUntil.difference(clock.now).inMilliseconds;
            expect(waitMs, inInclusiveRange(5300, 5800));
          }
          // Re-queue failed job at the front for immediate retry.
          queue.addFirst(jobId);
          requeuedFront.add(jobId);
        }
      }
    }

    // Launch 4 fast workers (all 50 jobs go through fast lane here; heavy
    // concurrency is verified alongside fast state transitions).
    final work = Future.wait<void>([
      worker(UploadLane.fast),
      worker(UploadLane.fast),
      worker(UploadLane.fast),
      worker(UploadLane.fast),
    ]);
    await clock.driveUntilComplete(work);
    await pumpEventQueue();

    expect(injected420, isTrue);
    expect(injected429, isTrue);
    expect(sawActiveDuringCooldown, isFalse);
    expect(duplicateCommits, isEmpty);
    expect(committed, hasLength(50));
    expect(committedSet, Set<int>.of(List<int>.generate(50, (i) => i)));
    expect(requeuedFront, hasLength(2));
    // Re-queued jobs must retry near the front, never dropped to the tail.
    for (final jobId in requeuedFront) {
      expect(committed.indexOf(jobId), lessThan(10));
    }

    // Verify AIMD halving: 4 -> 2 -> 1 (fast), 2 -> 1 (heavy).
    final fastSeq = states.map((s) => s.fastConcurrency).toList();
    final heavySeq = states.map((s) => s.heavyConcurrency).toList();
    expect(fastSeq, containsAllInOrder([2, 1, 2, 3, 4]));
    expect(heavySeq, containsAllInOrder([1, 2]));

    // Verify minimum commit spacing of >= 3100 ms while spacing is 3100 ms.
    for (var i = 1; i < commitTimes.length; i++) {
      if (commitTimes[i - 1].spacingMs == 3100) {
        final gapMs =
            commitTimes[i].at.difference(commitTimes[i - 1].at).inMilliseconds;
        expect(gapMs, greaterThanOrEqualTo(3100));
      }
    }

    // Verify spacing stepped back down across clean commit batches.
    final spacingSeq = states.map((s) => s.minCommitSpacingMs).toList();
    expect(spacingSeq, containsAllInOrder([3100, 2000, 1000, 0]));
    expect(scheduler.currentState.fastConcurrency, 4);
    expect(scheduler.currentState.heavyConcurrency, 2);
    expect(scheduler.currentState.minCommitSpacingMs, 0);
    expect(scheduler.currentState.isPaused, isFalse);
  });

  test('notifyFloodWait adds jitter in [300, 800] and halves floors at 1', () {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      maxFastConcurrency: 4,
      maxHeavyConcurrency: 2,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(7),
    );
    addTearDown(scheduler.dispose);

    for (var i = 0; i < 40; i++) {
      final wait = scheduler.notifyFloodWait(5);
      final jitterMs = wait.inMilliseconds - 5000;
      expect(jitterMs, inInclusiveRange(300, 800));
      if (i == 0) {
        expect(scheduler.currentState.fastConcurrency, 2);
        expect(scheduler.currentState.heavyConcurrency, 1);
        expect(scheduler.currentState.minCommitSpacingMs, 3100);
        expect(scheduler.currentState.isPaused, isTrue);
        expect(scheduler.currentState.remainingSeconds, 6);
      } else {
        expect(scheduler.currentState.fastConcurrency, 1);
        expect(scheduler.currentState.heavyConcurrency, 1);
      }
    }

    final clampedNegative = scheduler.notifyFloodWait(-3);
    expect(clampedNegative.inMilliseconds, inInclusiveRange(300, 800));
    final clampedHuge = scheduler.notifyFloodWait(999999);
    expect(
      clampedHuge.inMilliseconds,
      inInclusiveRange(86400 * 1000 + 300, 86400 * 1000 + 800),
    );
  });

  test('notifyCleanCommit additive-increases every 10 commits and steps down',
      () {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      maxFastConcurrency: 4,
      maxHeavyConcurrency: 2,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(1),
    );
    addTearDown(scheduler.dispose);

    scheduler.notifyFloodWait(5);
    scheduler.notifyFloodWait(5);
    expect(scheduler.currentState.fastConcurrency, 1);
    expect(scheduler.currentState.heavyConcurrency, 1);
    expect(scheduler.currentState.minCommitSpacingMs, 3100);

    for (var i = 0; i < 9; i++) {
      scheduler.notifyCleanCommit();
    }
    expect(scheduler.currentState.fastConcurrency, 1);
    expect(scheduler.currentState.consecutiveCleanCommits, 9);

    scheduler.notifyCleanCommit(); // 10
    expect(scheduler.currentState.consecutiveCleanCommits, 0);
    expect(scheduler.currentState.fastConcurrency, 2);
    expect(scheduler.currentState.heavyConcurrency, 2);
    expect(scheduler.currentState.minCommitSpacingMs, 2000);

    for (var i = 0; i < 10; i++) {
      scheduler.notifyCleanCommit();
    } // 20
    expect(scheduler.currentState.fastConcurrency, 3);
    expect(scheduler.currentState.heavyConcurrency, 2);
    expect(scheduler.currentState.minCommitSpacingMs, 1000);

    for (var i = 0; i < 10; i++) {
      scheduler.notifyCleanCommit();
    } // 30
    expect(scheduler.currentState.fastConcurrency, 4);
    expect(scheduler.currentState.heavyConcurrency, 2);
    expect(scheduler.currentState.minCommitSpacingMs, 0);
  });

  test('runOnLane enforces halved concurrency when waiters wake up', () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      maxFastConcurrency: 4,
      maxHeavyConcurrency: 2,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(3),
    );
    addTearDown(scheduler.dispose);

    final gates = List<Completer<void>>.generate(6, (_) => Completer<void>());
    final started = <int>[];
    final futures = <Future<void>>[];
    for (var i = 0; i < 6; i++) {
      futures.add(
        scheduler.runOnLane<void>(UploadLane.fast, () async {
          started.add(i);
          await gates[i].future;
        }),
      );
    }

    await pumpEventQueue();
    expect(started, [0, 1, 2, 3]);
    expect(scheduler.activeFastCount, 4);
    expect(scheduler.maxObservedActiveFast, 4);

    // Halve fast lane 4 -> 2 while 4 jobs are active and 2 are queued.
    scheduler.notifyFloodWait(5);
    expect(scheduler.currentState.fastConcurrency, 2);

    gates[0].complete();
    await pumpEventQueue();
    expect(scheduler.activeFastCount, 3);
    expect(started, [0, 1, 2, 3]); // No waiter woken while 3 >= 2.

    gates[1].complete();
    await pumpEventQueue();
    expect(scheduler.activeFastCount, 2);
    expect(started, [0, 1, 2, 3]); // No waiter woken while 2 >= 2.

    gates[2].complete();
    await pumpEventQueue();
    expect(scheduler.activeFastCount, 2);
    expect(started, [0, 1, 2, 3, 4]); // Exactly one waiter woken.

    gates[3].complete();
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3, 4, 5]);

    gates[4].complete();
    gates[5].complete();
    await Future.wait<void>(futures);
    expect(scheduler.activeFastCount, 0);
  });

  test('cancelWaits and dispose abort sleeping gate waiters promptly',
      () async {
    final scheduler = AdaptiveUploadScheduler(
      now: () => DateTime.utc(2026, 1, 1),
      random: Random(9),
      enableCountdownTicker: false,
    );
    scheduler.notifyFloodWait(60);

    final cancelledWait = scheduler.awaitCommitGate(isCancelled: () => false);
    final expectation = expectLater(
      cancelledWait,
      throwsA(isA<AdaptiveSchedulerAborted>()),
    );
    await pumpEventQueue();
    scheduler.cancelWaits();
    await expectation;

    final disposedWait = scheduler.awaitCommitGate(isCancelled: () => false);
    final disposedExpectation = expectLater(
      disposedWait,
      throwsA(
        isA<AdaptiveSchedulerAborted>()
            .having((e) => e.disposed, 'disposed', true),
      ),
    );
    await pumpEventQueue();
    scheduler.dispose();
    await disposedExpectation;
  });

  test(
      'baseline commit spacing and jitter apply from commit 1 and floor step-down',
      () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      baselineCommitSpacing: const Duration(milliseconds: 1500),
      baselineJitterMinMs: 200,
      baselineJitterMaxMs: 500,
      cleanCommitsToGrow: 2,
      floodCommitSpacing: const Duration(milliseconds: 3100),
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(11),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    expect(scheduler.currentState.minCommitSpacingMs, 1500);

    final times = <DateTime>[];
    await clock.driveUntilComplete(() async {
      await scheduler.runCommit<void>(UploadLane.fast, () async {
        times.add(clock.now);
      });
      await scheduler.runCommit<void>(UploadLane.fast, () async {
        times.add(clock.now);
      });
    }());

    final firstGapMs = times[1].difference(times[0]).inMilliseconds;
    expect(firstGapMs, inInclusiveRange(1700, 2000));

    // Trip FloodWait (3100ms), then step down and verify it stops at 1500ms.
    scheduler.notifyFloodWait(5);
    expect(scheduler.currentState.minCommitSpacingMs, 3100);

    scheduler.notifyCleanCommit();
    scheduler.notifyCleanCommit();
    expect(scheduler.currentState.minCommitSpacingMs, 2000);

    scheduler.notifyCleanCommit();
    scheduler.notifyCleanCommit();
    expect(scheduler.currentState.minCommitSpacingMs, 1500);

    scheduler.notifyCleanCommit();
    scheduler.notifyCleanCommit();
    expect(scheduler.currentState.minCommitSpacingMs, 1500);
  });

  test('validates baseline pacing and hard-pause constructor arguments', () {
    expect(
      () => AdaptiveUploadScheduler(
        baselineCommitSpacing: const Duration(milliseconds: -1),
      ),
      throwsArgumentError,
    );
    expect(
      () => AdaptiveUploadScheduler(baselineJitterMinMs: -1),
      throwsArgumentError,
    );
    expect(
      () => AdaptiveUploadScheduler(
        baselineJitterMinMs: 200,
        baselineJitterMaxMs: 100,
      ),
      throwsArgumentError,
    );
    expect(
      () => AdaptiveUploadScheduler(hardPauseFloodSeconds: 0),
      throwsArgumentError,
    );
    expect(
      () => AdaptiveUploadScheduler(hardPauseConsecutiveFloods: 0),
      throwsArgumentError,
    );
  });

  test('persisted cooldown saves on flood, restores on reopen, and clears',
      () async {
    final clock = _FakeClock();
    final saved = <int?>[];
    int? stored;

    final first = AdaptiveUploadScheduler(
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(5),
      enableCountdownTicker: false,
    );
    addTearDown(first.dispose);
    first.attachPersistence(
      load: () async => stored,
      save: (epochMs) async {
        saved.add(epochMs);
        stored = epochMs;
      },
    );

    first.notifyFloodWait(10);
    await pumpEventQueue();
    final expectedUntil = first.currentState.cooldownUntil!;
    expect(stored, expectedUntil.millisecondsSinceEpoch);
    expect(saved.last, expectedUntil.millisecondsSinceEpoch);

    // Fresh scheduler restores the future cooldown and blocks until it expires.
    final reopened = AdaptiveUploadScheduler(
      loadPersistedCooldownMs: () async => stored,
      savePersistedCooldownMs: (epochMs) async {
        saved.add(epochMs);
        stored = epochMs;
      },
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(5),
      enableCountdownTicker: false,
    );
    addTearDown(reopened.dispose);

    await reopened.restorePersistedCooldown();
    expect(reopened.currentState.isPaused, isTrue);
    expect(reopened.currentState.cooldownUntil, expectedUntil);

    DateTime? resumedAt;
    await clock.driveUntilComplete(() async {
      await reopened.awaitCommitGate(isCancelled: () => false);
      resumedAt = clock.now;
    }());
    await pumpEventQueue();

    expect(resumedAt, expectedUntil);
    expect(stored, isNull);
    expect(reopened.currentState.isPaused, isFalse);

    // Expired persisted cooldown is cleared on restore without pausing.
    stored =
        clock.now.subtract(const Duration(seconds: 5)).millisecondsSinceEpoch;
    final third = AdaptiveUploadScheduler(
      loadPersistedCooldownMs: () async => stored,
      savePersistedCooldownMs: (epochMs) async {
        saved.add(epochMs);
        stored = epochMs;
      },
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(5),
      enableCountdownTicker: false,
    );
    addTearDown(third.dispose);

    await third.restorePersistedCooldown();
    expect(third.currentState.isPaused, isFalse);
    expect(stored, isNull);
  });

  test('hard pause triggers on long flood wait and resumes after manual resume',
      () async {
    final clock = _FakeClock();
    int? stored;
    final scheduler = AdaptiveUploadScheduler(
      hardPauseFloodSeconds: 3600,
      savePersistedCooldownMs: (epochMs) async => stored = epochMs,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(13),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    scheduler.notifyFloodWait(10);
    final pendingGate = scheduler.awaitCommitGate(isCancelled: () => false);
    final pendingExpectation = expectLater(
      pendingGate,
      throwsA(
        isA<AdaptiveSchedulerAborted>()
            .having((e) => e.hardPaused, 'hardPaused', true)
            .having((e) => e.toString(), 'toString', contains('hardPaused')),
      ),
    );
    await pumpEventQueue();

    scheduler.notifyFloodWait(3600);
    await pendingExpectation;

    expect(scheduler.currentState.hardPaused, isTrue);
    expect(scheduler.currentState.hardPauseReason, 'long_flood_wait');
    expect(scheduler.currentState.isPaused, isTrue);
    expect(stored, isNotNull);

    await expectLater(
      scheduler.runGuardedWrite<void>(() async {}),
      throwsA(
        isA<AdaptiveSchedulerAborted>()
            .having((e) => e.hardPaused, 'hardPaused', true),
      ),
    );
    await expectLater(
      scheduler.runGuardedRead<void>(() async {}),
      throwsA(
        isA<AdaptiveSchedulerAborted>()
            .having((e) => e.hardPaused, 'hardPaused', true),
      ),
    );

    // Advance past the 1h cooldown and manually resume.
    clock.now = clock.now.add(const Duration(hours: 2));
    expect(scheduler.currentState.isPaused, isTrue);
    scheduler.resumeFromHardPause();
    await pumpEventQueue();

    expect(scheduler.currentState.hardPaused, isFalse);
    expect(scheduler.currentState.hardPauseReason, isNull);
    expect(scheduler.currentState.isPaused, isFalse);
    expect(stored, isNull);
    expect(await scheduler.runGuardedWrite<String>(() async => 'ok'), 'ok');
  });

  test('hard pause triggers on 5 consecutive floods and resets on clean commit',
      () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      hardPauseConsecutiveFloods: 5,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(17),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    for (var i = 0; i < 4; i++) {
      scheduler.notifyFloodWait(2);
      expect(scheduler.currentState.hardPaused, isFalse);
    }

    // One clean commit resets the consecutive global flood counter.
    scheduler.notifyCleanCommit();
    for (var i = 0; i < 4; i++) {
      scheduler.notifyFloodWait(2);
      expect(scheduler.currentState.hardPaused, isFalse);
    }

    // 5th consecutive flood trips hard pause.
    scheduler.notifyFloodWait(2);
    expect(scheduler.currentState.hardPaused, isTrue);
    expect(scheduler.currentState.hardPauseReason, 'repeated_flood_waits');

    // Manual resume while cooldown is still active clears hard pause only.
    scheduler.resumeFromHardPause();
    expect(scheduler.currentState.hardPaused, isFalse);
    expect(scheduler.currentState.hardPauseReason, isNull);
    expect(scheduler.currentState.cooldownUntil, isNotNull);
    expect(scheduler.currentState.isPaused, isTrue);
  });

  test(
      'runGuardedWrite inside runCommit is zone-reentrant and does not double-space or double-count',
      () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      baselineCommitSpacing: const Duration(milliseconds: 1000),
      cleanCommitsToGrow: 10,
      hardPauseConsecutiveFloods: 2,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(21),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    await clock.driveUntilComplete(() async {
      final result = await scheduler.runCommit<String>(
        UploadLane.fast,
        () => scheduler.runGuardedWrite<String>(() async => 'nested'),
      );
      expect(result, 'nested');
      expect(clock.requestedSleeps, isEmpty);
      expect(scheduler.currentState.consecutiveCleanCommits, 1);

      await scheduler.runCommit<void>(
        UploadLane.fast,
        () => scheduler.runGuardedWrite<void>(() async {}),
      );
      expect(clock.requestedSleeps, hasLength(1));
      expect(scheduler.currentState.consecutiveCleanCommits, 2);

      // A single flood inside nested runGuardedWrite counts once (not twice).
      await expectLater(
        scheduler.runCommit<void>(
          UploadLane.fast,
          () => scheduler.runGuardedWrite<void>(
            () async => throw const FloodWaitException(3),
          ),
        ),
        throwsA(isA<FloodWaitException>()),
      );
      expect(scheduler.currentState.hardPaused, isFalse);
    }());
  });

  test('runGuardedRead waits out cooldown without write spacing or clean count',
      () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      baselineCommitSpacing: const Duration(milliseconds: 2000),
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(23),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    final wait = scheduler.notifyFloodWait(5);
    final cooldownEnd = clock.now.add(wait);
    final readTimes = <DateTime>[];

    await clock.driveUntilComplete(() async {
      await scheduler.runGuardedRead<void>(() async {
        readTimes.add(clock.now);
      });
      await scheduler.runGuardedRead<void>(() async {
        readTimes.add(clock.now);
      });
    }());

    expect(readTimes[0], cooldownEnd);
    expect(readTimes[1], cooldownEnd);
    expect(scheduler.currentState.consecutiveCleanCommits, 0);
  });

  test(
      'hard-paused waiter still throws hardPaused even if resumed before microtask wakes',
      () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      hardPauseFloodSeconds: 3600,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(29),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    scheduler.notifyFloodWait(10);
    final pendingGate = scheduler.awaitCommitGate(isCancelled: () => false);
    final expectation = expectLater(
      pendingGate,
      throwsA(
        isA<AdaptiveSchedulerAborted>()
            .having((e) => e.hardPaused, 'hardPaused', true),
      ),
    );
    await pumpEventQueue();

    // Trip hard pause and immediately resume before the waiter microtask runs.
    scheduler.notifyFloodWait(3600);
    scheduler.resumeFromHardPause();
    await expectation;
  });

  test('nested runGuardedRead counts a single FloodWait only once', () async {
    final clock = _FakeClock();
    final scheduler = AdaptiveUploadScheduler(
      hardPauseFloodSeconds: 3600,
      hardPauseConsecutiveFloods: 5,
      now: () => clock.now,
      sleep: clock.sleep,
      random: Random(31),
      enableCountdownTicker: false,
    );
    addTearDown(scheduler.dispose);

    await clock.driveUntilComplete(() async {
      // 3 nested FloodWait errors must count as 3 floods, not 6 (threshold 5).
      for (var i = 0; i < 3; i++) {
        await expectLater(
          scheduler.runGuardedRead<void>(
            () => scheduler.runGuardedRead<void>(
              () async => throw const FloodWaitException(1),
            ),
          ),
          throwsA(isA<FloodWaitException>()),
        );
      }
      expect(scheduler.currentState.hardPaused, isFalse);

      // 2 more nested FloodWaits bring the count to 5 and trigger hard pause.
      for (var i = 0; i < 2; i++) {
        await expectLater(
          scheduler.runGuardedRead<void>(
            () => scheduler.runGuardedRead<void>(
              () async => throw const FloodWaitException(1),
            ),
          ),
          throwsA(isA<FloodWaitException>()),
        );
      }
      expect(scheduler.currentState.hardPaused, isTrue);
    }());
  });
}
