import 'dart:async';
import 'dart:collection';
import 'dart:math';

import '../core_models/models.dart';

/// Upload concurrency lane. Small metadata/single-part uploads use [fast];
/// large multi-part uploads use [heavy].
enum UploadLane { fast, heavy }

enum _WaitOutcome { ok, hardPaused, cancelled, disposed }

/// Thrown when an upload waiting in [AdaptiveUploadScheduler] is cancelled,
/// frozen, hard-paused, or the scheduler has been disposed.
class AdaptiveSchedulerAborted implements Exception {
  const AdaptiveSchedulerAborted({
    this.frozen = false,
    this.disposed = false,
    this.hardPaused = false,
  });

  final bool frozen;
  final bool disposed;
  final bool hardPaused;

  @override
  String toString() {
    if (disposed) return 'AdaptiveSchedulerAborted(disposed)';
    if (hardPaused) return 'AdaptiveSchedulerAborted(hardPaused)';
    if (frozen) return 'AdaptiveSchedulerAborted(frozen)';
    return 'AdaptiveSchedulerAborted(cancelled)';
  }
}

/// Snapshot of the scheduler's current rate-limit and AIMD state.
class UploadRateLimitState {
  const UploadRateLimitState({
    required this.isPaused,
    required this.cooldownUntil,
    required this.remainingSeconds,
    required this.fastConcurrency,
    required this.heavyConcurrency,
    required this.minCommitSpacingMs,
    required this.consecutiveCleanCommits,
    this.hardPaused = false,
    this.hardPauseReason,
  });

  const UploadRateLimitState.initial({
    this.fastConcurrency = 4,
    this.heavyConcurrency = 2,
  })  : isPaused = false,
        cooldownUntil = null,
        remainingSeconds = 0,
        minCommitSpacingMs = 0,
        consecutiveCleanCommits = 0,
        hardPaused = false,
        hardPauseReason = null;

  final bool isPaused;
  final DateTime? cooldownUntil;
  final int remainingSeconds;
  final int fastConcurrency;
  final int heavyConcurrency;
  final int minCommitSpacingMs;
  final int consecutiveCleanCommits;
  final bool hardPaused;
  final String? hardPauseReason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UploadRateLimitState &&
          other.isPaused == isPaused &&
          other.cooldownUntil == cooldownUntil &&
          other.remainingSeconds == remainingSeconds &&
          other.fastConcurrency == fastConcurrency &&
          other.heavyConcurrency == heavyConcurrency &&
          other.minCommitSpacingMs == minCommitSpacingMs &&
          other.consecutiveCleanCommits == consecutiveCleanCommits &&
          other.hardPaused == hardPaused &&
          other.hardPauseReason == hardPauseReason;

  @override
  int get hashCode => Object.hash(
        isPaused,
        cooldownUntil,
        remainingSeconds,
        fastConcurrency,
        heavyConcurrency,
        minCommitSpacingMs,
        consecutiveCleanCommits,
        hardPaused,
        hardPauseReason,
      );

  @override
  String toString() => 'UploadRateLimitState('
      'isPaused: $isPaused, '
      'cooldownUntil: $cooldownUntil, '
      'remainingSeconds: $remainingSeconds, '
      'fastConcurrency: $fastConcurrency, '
      'heavyConcurrency: $heavyConcurrency, '
      'minCommitSpacingMs: $minCommitSpacingMs, '
      'consecutiveCleanCommits: $consecutiveCleanCommits, '
      'hardPaused: $hardPaused, '
      'hardPauseReason: $hardPauseReason)';
}

/// Adaptive AIMD upload scheduler with a global FloodWait circuit breaker,
/// jittered cooldowns, persisted cooldowns, and minimum commit spacing across
/// concurrent lanes.
class AdaptiveUploadScheduler {
  AdaptiveUploadScheduler({
    this.maxFastConcurrency = 4,
    this.maxHeavyConcurrency = 2,
    this.cleanCommitsToGrow = 10,
    this.floodCommitSpacing = const Duration(milliseconds: 3100),
    this.baselineCommitSpacing = Duration.zero,
    this.baselineJitterMinMs = 0,
    this.baselineJitterMaxMs = 0,
    this.hardPauseFloodSeconds = 3600,
    this.hardPauseConsecutiveFloods = 5,
    this.minJitterMs = 300,
    this.maxJitterMs = 800,
    Future<int?> Function()? loadPersistedCooldownMs,
    Future<void> Function(int? epochMs)? savePersistedCooldownMs,
    DateTime Function()? now,
    Future<bool> Function(Duration)? sleep,
    Random? random,
    bool enableCountdownTicker = true,
  })  : _loadPersistedCooldownMs = loadPersistedCooldownMs,
        _savePersistedCooldownMs = savePersistedCooldownMs,
        _now = now ?? DateTime.now,
        _useDefaultSleep = sleep == null,
        _customSleep = sleep,
        _random = random ?? Random.secure(),
        _enableCountdownTicker = enableCountdownTicker,
        _fastConcurrency = maxFastConcurrency,
        _heavyConcurrency = maxHeavyConcurrency,
        _minCommitSpacing = baselineCommitSpacing {
    if (maxFastConcurrency < 1) {
      throw ArgumentError.value(maxFastConcurrency, 'maxFastConcurrency');
    }
    if (maxHeavyConcurrency < 1) {
      throw ArgumentError.value(maxHeavyConcurrency, 'maxHeavyConcurrency');
    }
    if (cleanCommitsToGrow < 1) {
      throw ArgumentError.value(cleanCommitsToGrow, 'cleanCommitsToGrow');
    }
    if (floodCommitSpacing.isNegative) {
      throw ArgumentError.value(floodCommitSpacing, 'floodCommitSpacing');
    }
    if (baselineCommitSpacing.isNegative) {
      throw ArgumentError.value(baselineCommitSpacing, 'baselineCommitSpacing');
    }
    if (baselineJitterMinMs < 0) {
      throw ArgumentError.value(baselineJitterMinMs, 'baselineJitterMinMs');
    }
    if (baselineJitterMaxMs < baselineJitterMinMs) {
      throw ArgumentError.value(baselineJitterMaxMs, 'baselineJitterMaxMs');
    }
    if (hardPauseFloodSeconds < 1) {
      throw ArgumentError.value(hardPauseFloodSeconds, 'hardPauseFloodSeconds');
    }
    if (hardPauseConsecutiveFloods < 1) {
      throw ArgumentError.value(
        hardPauseConsecutiveFloods,
        'hardPauseConsecutiveFloods',
      );
    }
    if (minJitterMs < 0) {
      throw ArgumentError.value(minJitterMs, 'minJitterMs');
    }
    if (maxJitterMs < minJitterMs) {
      throw ArgumentError.value(maxJitterMs, 'maxJitterMs');
    }
  }

  final int maxFastConcurrency;
  final int maxHeavyConcurrency;
  final int cleanCommitsToGrow;
  final Duration floodCommitSpacing;
  final Duration baselineCommitSpacing;
  final int baselineJitterMinMs;
  final int baselineJitterMaxMs;
  final int hardPauseFloodSeconds;
  final int hardPauseConsecutiveFloods;
  final int minJitterMs;
  final int maxJitterMs;

  Future<int?> Function()? _loadPersistedCooldownMs;
  Future<void> Function(int? epochMs)? _savePersistedCooldownMs;
  final DateTime Function() _now;
  final bool _useDefaultSleep;
  final Future<bool> Function(Duration)? _customSleep;
  final Random _random;
  final bool _enableCountdownTicker;

  final Object _commitZoneKey = Object();
  final Object _readZoneKey = Object();
  final StreamController<UploadRateLimitState> _stateController =
      StreamController<UploadRateLimitState>.broadcast();
  final Queue<Completer<_WaitOutcome>> _fastWaiters =
      Queue<Completer<_WaitOutcome>>();
  final Queue<Completer<_WaitOutcome>> _heavyWaiters =
      Queue<Completer<_WaitOutcome>>();
  final Set<Completer<_WaitOutcome>> _sleepWaiters = {};

  int _fastConcurrency;
  int _heavyConcurrency;
  int _activeFast = 0;
  int _activeHeavy = 0;
  int _maxObservedActiveFast = 0;
  int _maxObservedActiveHeavy = 0;
  int _consecutiveCleanCommits = 0;
  int _consecutiveGlobalFloods = 0;
  bool _hardPaused = false;
  String? _hardPauseReason;
  Duration _minCommitSpacing;
  DateTime? _cooldownUntil;
  DateTime? _nextCommitSlot;
  Timer? _countdownTimer;
  bool _disposed = false;

  /// Broadcast stream of rate-limit and concurrency snapshots.
  Stream<UploadRateLimitState> get stateStream => _stateController.stream;

  /// Current scheduler snapshot evaluated against `now()`.
  UploadRateLimitState get currentState => _snapshot(_now());

  int get activeFastCount => _activeFast;
  int get activeHeavyCount => _activeHeavy;
  int get maxObservedActiveFast => _maxObservedActiveFast;
  int get maxObservedActiveHeavy => _maxObservedActiveHeavy;

  /// Binds persistence callbacks after construction so environments can
  /// attach database-backed cooldown storage once the database is open.
  void attachPersistence({
    Future<int?> Function()? load,
    Future<void> Function(int? epochMs)? save,
  }) {
    _loadPersistedCooldownMs = load;
    _savePersistedCooldownMs = save;
  }

  /// Restores a previously persisted FloodWait cooldown epoch (ms). Expired
  /// entries are cleared via the persistence callback.
  Future<void> restorePersistedCooldown() async {
    if (_disposed) return;
    final load = _loadPersistedCooldownMs;
    if (load == null) return;
    int? epochMs;
    try {
      epochMs = await load();
    } on Object {
      return;
    }
    if (_disposed || epochMs == null) return;
    final now = _now();
    final candidate = DateTime.fromMillisecondsSinceEpoch(
      epochMs,
      isUtc: now.isUtc,
    );
    if (candidate.isAfter(now)) {
      final existing = _cooldownUntil;
      if (existing == null || candidate.isAfter(existing)) {
        _cooldownUntil = candidate;
      }
      _startCountdownTicker();
      _emitState();
    } else {
      await _persistCooldown(null);
    }
  }

  /// Clears a hard-pause escalation, resets consecutive global floods, clears
  /// an expired cooldown (and its persisted value), wakes waiting lanes, and
  /// emits the updated state.
  void resumeFromHardPause() {
    if (_disposed) return;
    _hardPaused = false;
    _hardPauseReason = null;
    _consecutiveGlobalFloods = 0;
    final cooldown = _cooldownUntil;
    if (cooldown != null && !cooldown.isAfter(_now())) {
      _cooldownUntil = null;
      _stopCountdownTicker();
      unawaited(_persistCooldown(null));
    }
    _wakeWaiters(UploadLane.fast);
    _wakeWaiters(UploadLane.heavy);
    _emitState();
  }

  /// Records a successful commit and performs additive increase once
  /// [cleanCommitsToGrow] consecutive clean commits complete.
  void notifyCleanCommit() {
    if (_disposed) return;
    _consecutiveGlobalFloods = 0;
    _consecutiveCleanCommits++;
    if (_consecutiveCleanCommits >= cleanCommitsToGrow) {
      _consecutiveCleanCommits = 0;
      _fastConcurrency = min(maxFastConcurrency, _fastConcurrency + 1);
      _heavyConcurrency = min(maxHeavyConcurrency, _heavyConcurrency + 1);
      _minCommitSpacing = _stepDownCommitSpacing(_minCommitSpacing);
      _wakeWaiters(UploadLane.fast);
      _wakeWaiters(UploadLane.heavy);
    }
    _emitState();
  }

  /// Trips the global FloodWait circuit breaker, halves both lanes (floor 1),
  /// resets consecutive clean commits, enforces [floodCommitSpacing], and
  /// returns the exact jittered wait duration applied.
  Duration notifyFloodWait(int waitSeconds) {
    final clampedSeconds =
        waitSeconds < 0 ? 0 : (waitSeconds > 86400 ? 86400 : waitSeconds);
    final jitterRange = maxJitterMs - minJitterMs;
    final jitterMs = jitterRange == 0
        ? minJitterMs
        : minJitterMs + _random.nextInt(jitterRange + 1);
    final wait = Duration(seconds: clampedSeconds, milliseconds: jitterMs);
    if (_disposed) return wait;

    final candidate = _now().add(wait);
    final existing = _cooldownUntil;
    if (existing == null || candidate.isAfter(existing)) {
      _cooldownUntil = candidate;
      unawaited(_persistCooldown(candidate.millisecondsSinceEpoch));
    }
    _nextCommitSlot = null;
    _fastConcurrency = max(1, _fastConcurrency ~/ 2);
    _heavyConcurrency = max(1, _heavyConcurrency ~/ 2);
    _minCommitSpacing = floodCommitSpacing > baselineCommitSpacing
        ? floodCommitSpacing
        : baselineCommitSpacing;
    _consecutiveCleanCommits = 0;
    _consecutiveGlobalFloods++;
    if (clampedSeconds >= hardPauseFloodSeconds ||
        _consecutiveGlobalFloods >= hardPauseConsecutiveFloods) {
      _hardPaused = true;
      _hardPauseReason = clampedSeconds >= hardPauseFloodSeconds
          ? 'long_flood_wait'
          : 'repeated_flood_waits';
    }
    _startCountdownTicker();
    _emitState();
    if (_hardPaused) {
      cancelWaits(hardPaused: true);
    }
    return wait;
  }

  /// Waits until any active global cooldown ends and reserves the next global
  /// commit slot separated by at least the current minimum commit spacing
  /// plus configured baseline jitter.
  Future<void> awaitCommitGate({
    required bool Function() isCancelled,
    bool Function()? isFrozen,
  }) async {
    while (true) {
      await _awaitCooldownGate(isCancelled: isCancelled, isFrozen: isFrozen);
      final currentTime = _now();
      final nextSlot = _nextCommitSlot;
      if (nextSlot != null && currentTime.isBefore(nextSlot)) {
        final outcome = await _sleep(nextSlot.difference(currentTime));
        if (outcome != _WaitOutcome.ok) {
          _throwForOutcome(
            outcome,
            isCancelled: isCancelled,
            isFrozen: isFrozen,
          );
        }
        continue;
      }
      if (_minCommitSpacing > Duration.zero) {
        final jitterRange = baselineJitterMaxMs - baselineJitterMinMs;
        final jitterMs = jitterRange == 0
            ? baselineJitterMinMs
            : baselineJitterMinMs + _random.nextInt(jitterRange + 1);
        _nextCommitSlot = currentTime
            .add(_minCommitSpacing)
            .add(Duration(milliseconds: jitterMs));
      } else {
        _nextCommitSlot = null;
      }
      return;
    }
  }

  /// Runs [action] inside [lane], bounded by the lane's current AIMD limit.
  Future<T> runOnLane<T>(
    UploadLane lane,
    Future<T> Function() action, {
    bool Function()? shouldCancel,
    bool Function()? isFrozen,
  }) async {
    await _acquireLane(lane, shouldCancel: shouldCancel, isFrozen: isFrozen);
    try {
      return await action();
    } finally {
      _releaseLane(lane);
    }
  }

  /// Combines [runOnLane] and [awaitCommitGate], updating AIMD state on
  /// success or [FloodWaitException] (which is rethrown for caller retry).
  Future<T> runCommit<T>(
    UploadLane lane,
    Future<T> Function() action, {
    bool Function()? shouldCancel,
    bool Function()? isFrozen,
  }) {
    return runOnLane<T>(
      lane,
      () async {
        final cancelled = shouldCancel ?? () => false;
        await awaitCommitGate(isCancelled: cancelled, isFrozen: isFrozen);
        _throwIfAborted(isCancelled: shouldCancel, isFrozen: isFrozen);
        try {
          final result = await runZoned<Future<T>>(
            action,
            zoneValues: {_commitZoneKey: true},
          );
          notifyCleanCommit();
          return result;
        } on FloodWaitException catch (error) {
          notifyFloodWait(error.waitSeconds);
          rethrow;
        }
      },
      shouldCancel: shouldCancel,
      isFrozen: isFrozen,
    );
  }

  /// Guards a write outside [runCommit] with commit spacing and cooldown
  /// enforcement. When invoked inside an active [runCommit] or
  /// [runGuardedWrite] zone, delegates directly without double-spacing or
  /// double-counting clean commits.
  Future<T> runGuardedWrite<T>(
    Future<T> Function() action, {
    bool Function()? isCancelled,
    bool Function()? isFrozen,
  }) async {
    if (Zone.current[_commitZoneKey] == true) {
      return action();
    }
    await awaitCommitGate(
      isCancelled: isCancelled ?? () => false,
      isFrozen: isFrozen,
    );
    _throwIfAborted(isCancelled: isCancelled, isFrozen: isFrozen);
    try {
      final result = await runZoned<Future<T>>(
        action,
        zoneValues: {_commitZoneKey: true},
      );
      notifyCleanCommit();
      return result;
    } on FloodWaitException catch (error) {
      notifyFloodWait(error.waitSeconds);
      rethrow;
    }
  }

  /// Guards a read/discovery call against hard pause and active cooldowns
  /// without applying write commit spacing or growing AIMD concurrency.
  Future<T> runGuardedRead<T>(
    Future<T> Function() action, {
    bool Function()? isCancelled,
    bool Function()? isFrozen,
  }) async {
    if (Zone.current[_readZoneKey] == true) {
      _throwIfAborted(isCancelled: isCancelled, isFrozen: isFrozen);
      return action();
    }
    await _awaitCooldownGate(
      isCancelled: isCancelled,
      isFrozen: isFrozen,
      pollCancellation: isCancelled != null || isFrozen != null,
    );
    _throwIfAborted(isCancelled: isCancelled, isFrozen: isFrozen);
    try {
      return await runZoned<Future<T>>(
        action,
        zoneValues: {_readZoneKey: true},
      );
    } on FloodWaitException catch (error) {
      notifyFloodWait(error.waitSeconds);
      rethrow;
    }
  }

  /// Interrupts all pending real-clock sleeps and wakes lane waiters so
  /// cancelled, frozen, hard-paused, or shutting-down tasks exit promptly.
  void cancelWaits({bool hardPaused = false}) {
    final outcome = _disposed
        ? _WaitOutcome.disposed
        : (hardPaused ? _WaitOutcome.hardPaused : _WaitOutcome.cancelled);
    _completeWaits(outcome);
  }

  void _completeWaits(_WaitOutcome outcome) {
    final sleeps = _sleepWaiters.toList(growable: false);
    _sleepWaiters.clear();
    for (final completer in sleeps) {
      if (!completer.isCompleted) completer.complete(outcome);
    }
    _completeAllWaiters(_fastWaiters, outcome);
    _completeAllWaiters(_heavyWaiters, outcome);
  }

  /// Releases timers and stream resources. Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopCountdownTicker();
    _completeWaits(_WaitOutcome.disposed);
    unawaited(_stateController.close());
  }

  Future<void> _acquireLane(
    UploadLane lane, {
    bool Function()? shouldCancel,
    bool Function()? isFrozen,
  }) async {
    _throwIfAborted(isCancelled: shouldCancel, isFrozen: isFrozen);
    final queue = _waitersFor(lane);
    if (queue.isEmpty && _activeCount(lane) < _limitFor(lane)) {
      _incrementActive(lane);
      return;
    }
    final waiter = Completer<_WaitOutcome>();
    queue.addLast(waiter);
    try {
      final outcome = await waiter.future;
      if (outcome != _WaitOutcome.ok) {
        _throwForOutcome(
          outcome,
          isCancelled: shouldCancel,
          isFrozen: isFrozen,
        );
      }
      // Slot ownership was reserved on wake; release it if aborted before
      // resuming from the microtask queue.
      try {
        _throwIfAborted(isCancelled: shouldCancel, isFrozen: isFrozen);
      } on Object {
        _releaseLane(lane);
        rethrow;
      }
    } finally {
      queue.remove(waiter);
    }
  }

  void _releaseLane(UploadLane lane) {
    if (lane == UploadLane.fast) {
      _activeFast = max(0, _activeFast - 1);
    } else {
      _activeHeavy = max(0, _activeHeavy - 1);
    }
    _wakeWaiters(lane);
  }

  void _wakeWaiters(UploadLane lane) {
    final queue = _waitersFor(lane);
    while (_activeCount(lane) < _limitFor(lane) && queue.isNotEmpty) {
      final waiter = queue.removeFirst();
      if (!waiter.isCompleted) {
        _incrementActive(lane);
        waiter.complete(_WaitOutcome.ok);
      }
    }
  }

  void _completeAllWaiters(
    Queue<Completer<_WaitOutcome>> queue,
    _WaitOutcome outcome,
  ) {
    while (queue.isNotEmpty) {
      final waiter = queue.removeFirst();
      if (!waiter.isCompleted) waiter.complete(outcome);
    }
  }

  int _activeCount(UploadLane lane) =>
      lane == UploadLane.fast ? _activeFast : _activeHeavy;

  int _limitFor(UploadLane lane) =>
      lane == UploadLane.fast ? _fastConcurrency : _heavyConcurrency;

  Queue<Completer<_WaitOutcome>> _waitersFor(UploadLane lane) =>
      lane == UploadLane.fast ? _fastWaiters : _heavyWaiters;

  void _incrementActive(UploadLane lane) {
    if (lane == UploadLane.fast) {
      _activeFast++;
      if (_activeFast > _maxObservedActiveFast) {
        _maxObservedActiveFast = _activeFast;
      }
    } else {
      _activeHeavy++;
      if (_activeHeavy > _maxObservedActiveHeavy) {
        _maxObservedActiveHeavy = _activeHeavy;
      }
    }
  }

  Future<_WaitOutcome> _sleep(Duration duration) {
    final custom = _customSleep;
    if (custom == null) return _defaultSleep(duration);
    if (_disposed) return Future<_WaitOutcome>.value(_WaitOutcome.disposed);
    final completer = Completer<_WaitOutcome>();
    _sleepWaiters.add(completer);
    custom(duration).then(
      (ok) {
        _sleepWaiters.remove(completer);
        if (!completer.isCompleted) {
          completer.complete(ok ? _WaitOutcome.ok : _WaitOutcome.cancelled);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _sleepWaiters.remove(completer);
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    return completer.future;
  }

  Future<_WaitOutcome> _defaultSleep(Duration duration) {
    if (_disposed) return Future<_WaitOutcome>.value(_WaitOutcome.disposed);
    if (duration <= Duration.zero) {
      return Future<_WaitOutcome>.value(_WaitOutcome.ok);
    }
    final completer = Completer<_WaitOutcome>();
    _sleepWaiters.add(completer);
    final timer = Timer(duration, () {
      _sleepWaiters.remove(completer);
      if (!completer.isCompleted) completer.complete(_WaitOutcome.ok);
    });
    return completer.future.whenComplete(() {
      timer.cancel();
      _sleepWaiters.remove(completer);
    });
  }

  static const Duration _cancelledCooldownPollInterval =
      Duration(milliseconds: 50);

  Future<void> _awaitCooldownGate({
    bool Function()? isCancelled,
    bool Function()? isFrozen,
    bool pollCancellation = false,
  }) async {
    while (true) {
      _throwIfAborted(isCancelled: isCancelled, isFrozen: isFrozen);
      final currentTime = _now();
      final cooldown = _cooldownUntil;
      if (cooldown != null && currentTime.isBefore(cooldown)) {
        final remaining = cooldown.difference(currentTime);
        final wait =
            pollCancellation && remaining > _cancelledCooldownPollInterval
                ? _cancelledCooldownPollInterval
                : remaining;
        final outcome = await _sleep(wait);
        if (outcome != _WaitOutcome.ok) {
          _throwForOutcome(
            outcome,
            isCancelled: isCancelled,
            isFrozen: isFrozen,
          );
        }
        continue;
      }
      if (cooldown != null) {
        _cooldownUntil = null;
        _stopCountdownTicker();
        unawaited(_persistCooldown(null));
        _emitState();
      }
      return;
    }
  }

  Future<void> _persistCooldown(int? epochMs) async {
    final save = _savePersistedCooldownMs;
    if (save == null) return;
    try {
      await save(epochMs);
    } on Object {
      // Never block or break rate-limit enforcement on persistence errors.
    }
  }

  Never _throwForOutcome(
    _WaitOutcome outcome, {
    bool Function()? isCancelled,
    bool Function()? isFrozen,
  }) {
    if (outcome == _WaitOutcome.disposed || _disposed) {
      throw const AdaptiveSchedulerAborted(disposed: true);
    }
    if (outcome == _WaitOutcome.hardPaused || _hardPaused) {
      throw const AdaptiveSchedulerAborted(hardPaused: true);
    }
    if (isFrozen?.call() ?? false) {
      throw const AdaptiveSchedulerAborted(frozen: true);
    }
    throw const AdaptiveSchedulerAborted();
  }

  void _throwIfAborted({
    bool Function()? isCancelled,
    bool Function()? isFrozen,
  }) {
    if (_disposed) throw const AdaptiveSchedulerAborted(disposed: true);
    if (_hardPaused) throw const AdaptiveSchedulerAborted(hardPaused: true);
    if (isFrozen?.call() ?? false) {
      throw const AdaptiveSchedulerAborted(frozen: true);
    }
    if (isCancelled?.call() ?? false) {
      throw const AdaptiveSchedulerAborted();
    }
  }

  Duration _stepDownCommitSpacing(Duration current) {
    final floorMs = baselineCommitSpacing.inMilliseconds;
    final ms = current.inMilliseconds;
    final nextMs = ms > 2000 ? 2000 : (ms > 1000 ? 1000 : 0);
    return Duration(milliseconds: nextMs < floorMs ? floorMs : nextMs);
  }

  void _startCountdownTicker() {
    if (!_enableCountdownTicker || !_useDefaultSleep || _disposed) return;
    if (_countdownTimer != null) return;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) {
        _stopCountdownTicker();
        return;
      }
      final cooldown = _cooldownUntil;
      if (cooldown == null || !cooldown.isAfter(_now())) {
        final hadCooldown = cooldown != null;
        _cooldownUntil = null;
        _stopCountdownTicker();
        if (hadCooldown) {
          unawaited(_persistCooldown(null));
        }
      }
      _emitState();
    });
  }

  void _stopCountdownTicker() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  UploadRateLimitState _snapshot(DateTime now) {
    final cooldown = _cooldownUntil;
    final paused = cooldown != null && cooldown.isAfter(now);
    final remainingSeconds =
        paused ? (cooldown.difference(now).inMilliseconds / 1000).ceil() : 0;
    return UploadRateLimitState(
      isPaused: paused || _hardPaused,
      cooldownUntil: paused ? cooldown : null,
      remainingSeconds: remainingSeconds,
      fastConcurrency: _fastConcurrency,
      heavyConcurrency: _heavyConcurrency,
      minCommitSpacingMs: _minCommitSpacing.inMilliseconds,
      consecutiveCleanCommits: _consecutiveCleanCommits,
      hardPaused: _hardPaused,
      hardPauseReason: _hardPaused ? _hardPauseReason : null,
    );
  }

  void _emitState() {
    if (_disposed || _stateController.isClosed) return;
    _stateController.add(_snapshot(_now()));
  }
}
