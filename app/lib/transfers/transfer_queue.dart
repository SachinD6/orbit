import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../core_transfer/streaming_upload.dart';
import '../db/database.dart';
import '../telegram_gateway/gateway.dart';
import '../vault/secret_store.dart';
import '../vault/vault_service.dart';

/// Job kind stored in the jobs table for uploads.
const String uploadJobKind = 'upload';

/// Upper guard on one upload source, kept for the local staging copy.
const int maxUploadBytes = 4 * 1024 * 1024 * 1024;

// shortcut: Telegram allows at most 4000 parts per upload. The default 256 KiB
// blocks grouped 16 per part stay near 1024 parts at the 4 GiB cap, so raising
// the cap needs a matching part size review.
const int maxUploadParts = 4000;

const int maxConsecutiveFloodWaits = 5;
const int maxCompletedJobs = 50;
const Duration backupGatePollInterval = Duration(seconds: 5);
const int _copyChunkBytes = 64 * 1024;

const Object _unset = Object();

/// Upload job payload stored as JSON in [JobRow.payload].
///
/// [wrappedFileKey] is base64 of wrapFileKey(session.filewrapKey, fileKey).
/// The raw file key is never stored.
class UploadJob {
  const UploadJob({
    required this.id,
    required this.nodeId,
    required this.uploadId,
    required this.parentId,
    required this.name,
    required this.size,
    required this.blockSize,
    required this.partBlockCount,
    required this.totalBlocks,
    required this.wrappedFileKey,
    this.partsDone = 0,
    this.bytesDone = 0,
    this.priority = 0,
    this.error,
    this.waitReason,
  });

  factory UploadJob.fromJson(Map<String, Object?> json) {
    final size = _jsonInt(json, 'size');
    final blockSize = _jsonInt(json, 'blockSize');
    final partBlockCount = _jsonInt(json, 'partBlockCount');
    final totalBlocks = _jsonInt(json, 'totalBlocks');
    if (size < 0 ||
        blockSize <= 0 ||
        partBlockCount <= 0 ||
        totalBlocks <= 0) {
      throw const FormatException('invalid upload job dimensions');
    }
    return UploadJob(
      id: _jsonString(json, 'id'),
      nodeId: _jsonString(json, 'nodeId'),
      uploadId: _jsonString(json, 'uploadId'),
      parentId: _jsonOptionalString(json, 'parentId'),
      name: _jsonString(json, 'name'),
      size: size,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      totalBlocks: totalBlocks,
      wrappedFileKey: _jsonString(json, 'wrappedFileKey'),
      partsDone: _jsonOptionalInt(json, 'partsDone') ?? 0,
      bytesDone: _jsonOptionalInt(json, 'bytesDone') ?? 0,
      priority: _jsonOptionalInt(json, 'priority') ?? 0,
      error: _jsonOptionalString(json, 'error'),
      waitReason: _jsonOptionalString(json, 'waitReason'),
    );
  }

  final String id;
  final String nodeId;
  final String uploadId;
  final String? parentId;
  final String name;
  final int size;
  final int blockSize;
  final int partBlockCount;
  final int totalBlocks;
  final String wrappedFileKey;
  final int partsDone;
  final int bytesDone;
  final int priority;
  final String? error;
  final String? waitReason;

  int get partCount => (totalBlocks + partBlockCount - 1) ~/ partBlockCount;
  int get bytesTotal => size + totalBlocks * cipherBlockOverhead;

  UploadJob copyWith({
    String? name,
    int? partsDone,
    int? bytesDone,
    int? priority,
    Object? error = _unset,
    Object? waitReason = _unset,
  }) {
    return UploadJob(
      id: id,
      nodeId: nodeId,
      uploadId: uploadId,
      parentId: parentId,
      name: name ?? this.name,
      size: size,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      totalBlocks: totalBlocks,
      wrappedFileKey: wrappedFileKey,
      partsDone: partsDone ?? this.partsDone,
      bytesDone: bytesDone ?? this.bytesDone,
      priority: priority ?? this.priority,
      error: identical(error, _unset) ? this.error : error as String?,
      waitReason: identical(waitReason, _unset)
          ? this.waitReason
          : waitReason as String?,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'nodeId': nodeId,
        'uploadId': uploadId,
        'parentId': parentId,
        'name': name,
        'size': size,
        'blockSize': blockSize,
        'partBlockCount': partBlockCount,
        'totalBlocks': totalBlocks,
        'wrappedFileKey': wrappedFileKey,
        'partsDone': partsDone,
        'bytesDone': bytesDone,
        'priority': priority,
        'error': error,
        'waitReason': waitReason,
      };
}

String _jsonString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('missing string "$key"');
}

String? _jsonOptionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null || value is String) return value as String?;
  throw FormatException('"$key" is not a string');
}

int _jsonInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('missing int "$key"');
}

int? _jsonOptionalInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null || value is int) return value as int?;
  throw FormatException('"$key" is not an int');
}

UploadJob _decodePayload(String payload) {
  final decoded = jsonDecode(payload);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('job payload is not an object');
  }
  return UploadJob.fromJson(decoded);
}

class _RunningJob {
  _RunningJob({required this.row, required this.payload});

  JobRow row;
  UploadJob payload;
  bool pauseRequested = false;
  bool cancelRequested = false;
  Future<void> progressWrites = Future<void>.value();
  Object? progressError;
  final Completer<void> stopped = Completer<void>();
}

class _QueuedCandidate {
  _QueuedCandidate(this.row, this.payload);

  final JobRow row;
  final UploadJob? payload;

  int get priority => payload?.priority ?? 0;
}

class _PendingSleep {
  _PendingSleep(this.completer);

  final Completer<void> completer;
  Timer? timer;

  void cancel() {
    timer?.cancel();
    if (!completer.isCompleted) completer.complete();
  }
}

/// Runs upload jobs one at a time over a persisted jobs table.
///
/// The vault session supplies the wrapping and dedup keys. The session object
/// is only held in memory; persisted job payloads carry the wrapped file key.
///
/// Queue order is priority descending, then createdAt, then id. [prioritize]
/// and [resume] move a job to the front by bumping its payload priority.
class TransferQueue {
  TransferQueue({
    required OrbitDatabase db,
    required VaultService vault,
    required TelegramGateway gateway,
    required Directory stagingRoot,
    required VaultSession session,
    Random? random,
    Future<void> Function(Duration)? sleep,
    HybridClock Function()? clockFactory,
    Future<bool> Function()? canRunWorker,
    String? Function()? waitReason,
  })  : _db = db,
        _vault = vault,
        _gateway = gateway,
        _stagingRoot = stagingRoot,
        _session = session,
        _random = random ?? Random.secure(),
        _injectedSleep = sleep,
        _clock = clockFactory ?? _defaultClockFactory(),
        _canRunWorker = canRunWorker,
        _waitReason = waitReason;

  final OrbitDatabase _db;
  final VaultService _vault;
  final TelegramGateway _gateway;
  final Directory _stagingRoot;
  final VaultSession _session;
  final Random _random;
  final Future<void> Function(Duration)? _injectedSleep;
  final HybridClock Function() _clock;
  final Future<bool> Function()? _canRunWorker;
  final String? Function()? _waitReason;

  final List<_PendingSleep> _sleepTimers = [];
  Future<void> _serial = Future<void>.value();
  Future<void>? _startFuture;
  Future<void>? _pumpFuture;
  bool _disposed = false;
  bool _pumpRunning = false;
  bool _kickRequested = false;
  _RunningJob? _running;
  int _lastCreatedAt = 0;

  late final _FloodWaitGateway _floodGateway = _FloodWaitGateway(
    _gateway,
    _sleep,
    maxConsecutiveFloodWaits,
  );

  /// Jobs ordered by createdAt then id.
  Stream<List<JobRow>> watchJobs() => _db.watchJobs();

  Future<List<JobRow>> jobsNow() => _db.jobsNow();

  /// Loads persisted jobs, resets crash-left active jobs to queued, and
  /// starts the processing loop.
  Future<void> start() {
    if (_disposed) {
      return Future<void>.error(StateError('TransferQueue is disposed'));
    }
    final existing = _startFuture;
    if (existing != null) return existing;
    final future = _synchronized(_start).then((_) {
      if (!_disposed) _kick();
    });
    _startFuture = future;
    return future;
  }

  Future<void> _start() async {
    final rows = await _db.jobsNow();
    final stagedIds = <String>{};
    var maxCreated = _lastCreatedAt;
    for (final row in rows) {
      if (row.state != JobState.complete.index &&
          row.state != JobState.cancelled.index) {
        stagedIds.add(row.id);
      }
      if (row.createdAt > maxCreated) maxCreated = row.createdAt;
      if (row.state == JobState.active.index) {
        // Crash recovery returns active rows to the queue.
        final reset = row.copyWith(
          state: JobState.queued.index,
          updatedAt: _nowMillis(),
        );
        await _db.updateJob(reset);
      }
    }
    _lastCreatedAt = maxCreated;
    await _cleanStaging(stagedIds);
  }

  Future<void> _cleanStaging(Set<String> stagedIds) async {
    if (!await _stagingRoot.exists()) return;
    await for (final entity in _stagingRoot.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.endsWith('.tmp')) {
        await _deleteFileQuietly(entity);
        continue;
      }
      if (!name.endsWith('.pending')) continue;
      final id = name.substring(0, name.length - '.pending'.length);
      if (!stagedIds.contains(id)) await _deleteFileQuietly(entity);
    }
  }

  /// Copies [source] into staging, persists a queued job, and returns its id.
  Future<String> enqueueUpload({
    String? parentId,
    required String name,
    required File source,
    int blockSize = importBlockSize,
    int partBlockCount = importPartBlockCount,
  }) async {
    _ensureUsable();
    final fileName = name.trim();
    if (fileName.isEmpty) {
      throw const VaultServiceException('Enter a name.');
    }
    if (blockSize <= 0) {
      throw ArgumentError.value(blockSize, 'blockSize');
    }
    if (partBlockCount <= 0) {
      throw ArgumentError.value(partBlockCount, 'partBlockCount');
    }
    if (!await source.exists()) {
      throw const VaultServiceException('That file no longer exists.');
    }
    final size = await source.length();
    if (size > maxUploadBytes) {
      throw const VaultServiceException(
        'That file is larger than the '
        '${maxUploadBytes ~/ (1024 * 1024 * 1024)} GiB limit.',
      );
    }
    final totalBlocks = totalBlocksFor(size, blockSize);
    final partCount = (totalBlocks + partBlockCount - 1) ~/ partBlockCount;
    if (partCount > maxUploadParts) {
      throw const VaultServiceException(
        'That file needs more than $maxUploadParts parts. Use a larger block size.',
      );
    }
    final jobId = _randomHex(16);
    final uploadId = _randomHex(16);
    final nodeId = _randomHex(16);
    final fileKey = Uint8List.fromList(
      [for (var i = 0; i < 32; i++) _random.nextInt(256)],
    );
    final wrappedFileKey =
        base64Encode(wrapFileKey(_session.filewrapKey, fileKey));
    final payload = UploadJob(
      id: jobId,
      nodeId: nodeId,
      uploadId: uploadId,
      parentId: parentId,
      name: fileName,
      size: size,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      totalBlocks: totalBlocks,
      wrappedFileKey: wrappedFileKey,
    );
    await start();
    final staged = _pendingFile(jobId);
    await _stageFile(source, staged, size);
    try {
      await _synchronized(() async {
        final createdAt = _nextCreatedAt();
        await _db.saveJob(
          JobRow(
            id: jobId,
            kind: uploadJobKind,
            state: JobState.queued.index,
            payload: jsonEncode(payload.toJson()),
            attempts: 0,
            nextRunAt: 0,
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
      });
    } catch (_) {
      await _deleteStaged(jobId);
      rethrow;
    }
    _kick();
    return jobId;
  }

  /// Marks an active job paused and waits until it stops before its next part.
  Future<void> pause(String jobId) async {
    _ensureUsable();
    final running = await _synchronized(() async {
      final active = _running;
      if (active != null && active.payload.id == jobId) {
        active.pauseRequested = true;
        return active;
      }
      final row = _findJob(await _db.jobsNow(), jobId);
      if (row == null) throw StateError('Unknown job $jobId');
      if (row.state == JobState.paused.index) return null;
      throw StateError('Only an active job can be paused.');
    });
    if (running == null) return;
    await running.stopped.future;
  }

  /// Requeues a paused job at the front of the queue.
  Future<void> resume(String jobId) async {
    _ensureUsable();
    await _synchronized(() async {
      final rows = await _db.jobsNow();
      final row = _findJob(rows, jobId);
      if (row == null) throw StateError('Unknown job $jobId');
      if (row.state != JobState.paused.index) {
        throw StateError('Only a paused job can be resumed.');
      }
      final payload = _decodePayload(row.payload)
          .copyWith(priority: _nextPriority(rows), waitReason: null);
      // Resume requeues the job with the highest priority.
      final queued = row.copyWith(
        state: JobState.queued.index,
        payload: jsonEncode(payload.toJson()),
        updatedAt: _nowMillis(),
      );
      await _db.updateJob(queued);
    });
    _kick();
  }

  /// Requeues a failed job so its existing gateway parts are reused.
  Future<void> retry(String jobId) async {
    _ensureUsable();
    await _synchronized(() async {
      final rows = await _db.jobsNow();
      final row = _findJob(rows, jobId);
      if (row == null) throw StateError('Unknown job $jobId');
      if (row.state != JobState.failed.index) {
        throw StateError('Only a failed job can be retried.');
      }
      final payload = _decodePayload(row.payload).copyWith(error: null);
      final queued = row.copyWith(
        state: JobState.queued.index,
        payload: jsonEncode(payload.toJson()),
        updatedAt: _nowMillis(),
      );
      await _db.updateJob(queued);
    });
    _kick();
  }

  /// Cancels a job, waits for it to stop, and deletes its staged file.
  Future<void> cancel(String jobId) async {
    _ensureUsable();
    final running = await _synchronized(() async {
      final active = _running;
      if (active != null && active.payload.id == jobId) {
        active.cancelRequested = true;
        return active;
      }
      final rows = await _db.jobsNow();
      final row = _findJob(rows, jobId);
      if (row == null) throw StateError('Unknown job $jobId');
      final state = JobState.values[row.state];
      if (state == JobState.cancelled) return null;
      if (state == JobState.complete) {
        throw StateError('A completed job cannot be cancelled.');
      }
      await _db.updateJob(
        row.copyWith(
          state: JobState.cancelled.index,
          updatedAt: _nowMillis(),
        ),
      );
      await _deleteStaged(jobId);
      return null;
    });
    if (running != null) {
      await running.stopped.future;
    }
  }

  /// Moves a queued job ahead of the other queued jobs.
  Future<void> prioritize(String jobId) async {
    _ensureUsable();
    await _synchronized(() async {
      final rows = await _db.jobsNow();
      final row = _findJob(rows, jobId);
      if (row == null) throw StateError('Unknown job $jobId');
      if (row.state != JobState.queued.index) {
        throw StateError('Only a queued job can be prioritized.');
      }
      final payload = _decodePayload(row.payload)
          .copyWith(priority: _nextPriority(rows));
      await _db.updateJob(
        row.copyWith(
          payload: jsonEncode(payload.toJson()),
          updatedAt: _nowMillis(),
        ),
      );
    });
    _kick();
  }

  /// Stops the loop and pending waits. An active job stays active in the
  /// database so the next queue start recovers and resumes it.
  Future<void> dispose() async {
    if (_disposed) {
      await _pumpFuture;
      return;
    }
    _disposed = true;
    _cancelSleepTimers();
    await _pumpFuture;
  }

  void _kick() {
    if (_disposed) return;
    _kickRequested = true;
    if (_pumpRunning) return;
    _pumpRunning = true;
    _pumpFuture = _pumpLoop().whenComplete(() {
      _pumpRunning = false;
      if (_kickRequested && !_disposed) {
        _kickRequested = false;
        _kick();
      }
    });
  }

  Future<void> _pumpLoop() async {
    while (!_disposed) {
      _kickRequested = false;
      final running = await _synchronized(_claimNextJob);
      if (running == null) break;
      await _processJob(running);
    }
  }

  Future<_RunningJob?> _claimNextJob() async {
    if (_disposed) return null;
    final rows = await _db.jobsNow();
    final candidates = <_QueuedCandidate>[];
    for (final row in rows) {
      if (row.state != JobState.queued.index) continue;
      UploadJob? payload;
      try {
        payload = _decodePayload(row.payload);
      } on Object {
        payload = null;
      }
      candidates.add(_QueuedCandidate(row, payload));
    }
    candidates.sort((a, b) {
      final byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      final byCreated = a.row.createdAt.compareTo(b.row.createdAt);
      if (byCreated != 0) return byCreated;
      return a.row.id.compareTo(b.row.id);
    });
    for (final candidate in candidates) {
      final payload = candidate.payload;
      if (payload == null) {
        await _db.updateJob(
          candidate.row.copyWith(
            state: JobState.failed.index,
            attempts: candidate.row.attempts + 1,
            updatedAt: _nowMillis(),
          ),
        );
        continue;
      }
      final active = candidate.row.copyWith(
        state: JobState.active.index,
        updatedAt: _nowMillis(),
      );
      await _db.updateJob(active);
      final running = _RunningJob(row: active, payload: payload);
      _running = running;
      return running;
    }
    return null;
  }

  Future<void> _processJob(_RunningJob running) async {
    final job = running.payload;
    try {
      await _waitWhileGateClosed(running);
      final wrapped = base64Decode(job.wrappedFileKey);
      final fileKey = unwrapFileKey(_session.filewrapKey, wrapped);
      final result = await uploadFileStreaming(
        file: _pendingFile(job.id),
        size: job.size,
        fileKey: fileKey,
        wrappingKey: _session.filewrapKey,
        dedupSecret: _session.dedupKey,
        blockSize: job.blockSize,
        partBlockCount: job.partBlockCount,
        uploadId: job.uploadId,
        nodeId: job.nodeId,
        gateway: _BackupGateGateway(
          _floodGateway,
          () => _waitWhileGateClosed(running),
        ),
        clockFactory: _clock,
        onProgress: (progress) => _scheduleProgress(running, progress),
        shouldPause: () => running.pauseRequested,
        shouldCancel: () => running.cancelRequested || _disposed,
      );
      await _awaitProgress(running);
      if (running.cancelRequested) {
        await _deleteStaged(job.id);
        await _markCancelled(running);
        return;
      }
      await _vault.finalizeImport(
        parentId: job.parentId,
        name: job.name,
        version: result.version,
        parts: result.parts,
        clock: _clock(),
      );
      running.payload = running.payload.copyWith(
        partsDone: job.partCount,
        bytesDone: job.bytesTotal,
        error: null,
      );
      await _deleteStaged(job.id);
      await _synchronized(() async {
        final completed = running.row.copyWith(
          state: JobState.complete.index,
          payload: jsonEncode(running.payload.toJson()),
          updatedAt: _nowMillis(),
        );
        running.row = completed;
        await _db.updateJob(completed);
      });
      await _pruneCompleteJobs();
    } on TransferPaused {
      await running.progressWrites;
      running.payload = running.payload.copyWith(waitReason: null);
      await _synchronized(() async {
        final paused = running.row.copyWith(
          state: JobState.paused.index,
          payload: jsonEncode(running.payload.toJson()),
          updatedAt: _nowMillis(),
        );
        running.row = paused;
        await _db.updateJob(paused);
      });
    } on TransferCancelled {
      await running.progressWrites;
      if (!_disposed || running.cancelRequested) {
        await _deleteStaged(job.id);
        await _markCancelled(running);
      }
      // Otherwise leave the active row and staged file for the next queue.
    } on Object catch (error) {
      await running.progressWrites;
      if (running.cancelRequested) {
        await _deleteStaged(job.id);
        await _markCancelled(running);
      } else {
        await _markFailed(running, error);
      }
    } finally {
      if (identical(_running, running)) _running = null;
      if (!running.stopped.isCompleted) running.stopped.complete();
    }
  }

  Future<void> _waitWhileGateClosed(_RunningJob running) async {
    final canRun = _canRunWorker;
    if (canRun == null) return;
    while (true) {
      if (running.cancelRequested || _disposed) {
        throw const TransferCancelled();
      }
      if (running.pauseRequested) throw const TransferPaused();
      bool allowed;
      try {
        allowed = await canRun();
      } on Object {
        allowed = false;
      }
      if (allowed) {
        if (running.payload.waitReason != null ||
            running.row.state == JobState.queued.index) {
          await _persistGateState(running, JobState.active, null);
        }
        return;
      }
      final reason = _gateReason();
      if (running.payload.waitReason != reason ||
          running.row.state != JobState.queued.index) {
        await _persistGateState(running, JobState.queued, reason);
      }
      await _sleep(backupGatePollInterval);
    }
  }

  String _gateReason() {
    String? reason;
    try {
      reason = _waitReason?.call();
    } on Object {
      reason = null;
    }
    if (reason == null || reason.isEmpty) {
      return 'Waiting for backup conditions.';
    }
    return reason;
  }

  Future<void> _persistGateState(
    _RunningJob running,
    JobState state,
    String? waitReason,
  ) async {
    running.payload = running.payload.copyWith(waitReason: waitReason);
    await _synchronized(() async {
      final updated = running.row.copyWith(
        state: state.index,
        payload: jsonEncode(running.payload.toJson()),
        updatedAt: _nowMillis(),
      );
      running.row = updated;
      await _db.updateJob(updated);
    });
  }

  void _scheduleProgress(_RunningJob running, UploadProgress progress) {
    final partsDone = progress.partsDone > running.payload.partsDone
        ? progress.partsDone
        : running.payload.partsDone;
    final bytesDone = progress.bytesDone > running.payload.bytesDone
        ? progress.bytesDone
        : running.payload.bytesDone;
    running.payload = running.payload.copyWith(
      partsDone: partsDone,
      bytesDone: bytesDone,
    );
    final payload = running.payload;
    running.progressWrites = running.progressWrites.then((_) async {
      try {
        await _synchronized(() async {
          if (!identical(_running, running)) return;
          final updated = running.row.copyWith(
            payload: jsonEncode(
              payload.copyWith(waitReason: running.payload.waitReason).toJson(),
            ),
            updatedAt: _nowMillis(),
          );
          running.row = updated;
          await _db.updateJob(updated);
        });
      } on Object catch (error) {
        running.progressError ??= error;
      }
    });
  }

  Future<void> _awaitProgress(_RunningJob running) async {
    await running.progressWrites;
    final error = running.progressError;
    if (error != null) {
      running.progressError = null;
      throw error;
    }
  }

  Future<void> _markCancelled(_RunningJob running) async {
    await _synchronized(() async {
      final cancelled = running.row.copyWith(
        state: JobState.cancelled.index,
        payload: jsonEncode(running.payload.toJson()),
        updatedAt: _nowMillis(),
      );
      running.row = cancelled;
      await _db.updateJob(cancelled);
    });
  }

  Future<void> _markFailed(_RunningJob running, Object error) async {
    running.payload = running.payload.copyWith(error: _shortError(error));
    await _synchronized(() async {
      final failed = running.row.copyWith(
        state: JobState.failed.index,
        payload: jsonEncode(running.payload.toJson()),
        attempts: running.row.attempts + 1,
        updatedAt: _nowMillis(),
      );
      running.row = failed;
      await _db.updateJob(failed);
    });
  }

  Future<void> _pruneCompleteJobs() async {
    await _synchronized(() async {
      final rows = await _db.jobsNow();
      final complete = rows
          .where((row) => row.state == JobState.complete.index)
          .toList()
        ..sort((a, b) {
          final byUpdated = b.updatedAt.compareTo(a.updatedAt);
          if (byUpdated != 0) return byUpdated;
          return b.id.compareTo(a.id);
        });
      for (final row in complete.skip(maxCompletedJobs)) {
        await _db.deleteJob(row.id);
      }
    });
  }

  Future<void> _stageFile(File source, File target, int expectedSize) async {
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.tmp');
    final input = await source.open();
    RandomAccessFile? output;
    try {
      output = await temp.open(mode: FileMode.write);
      final buffer = Uint8List(_copyChunkBytes);
      while (true) {
        final read = await input.readInto(buffer);
        if (read == 0) break;
        await output.writeFrom(buffer, 0, read);
      }
      await output.close();
      output = null;
      if (await temp.length() != expectedSize) {
        throw const VaultServiceException(
          'That file changed while it was being added.',
        );
      }
      await temp.rename(target.path);
    } catch (_) {
      final pendingOutput = output;
      if (pendingOutput != null) await pendingOutput.close();
      await _deleteFileQuietly(temp);
      await _deleteFileQuietly(target);
      rethrow;
    } finally {
      await input.close();
    }
  }

  File _pendingFile(String jobId) =>
      File(p.join(_stagingRoot.path, '$jobId.pending'));

  Future<void> _deleteStaged(String jobId) =>
      _deleteFileQuietly(_pendingFile(jobId));

  Future<void> _deleteFileQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // A leftover staging file is harmless; cancel retries deletion.
    }
  }

  JobRow? _findJob(List<JobRow> rows, String id) {
    for (final row in rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  int _nextPriority(List<JobRow> rows) {
    var highest = 0;
    for (final row in rows) {
      final payload = _tryDecodePayload(row.payload);
      final priority = payload?.priority ?? 0;
      if (priority > highest) highest = priority;
    }
    return highest + 1;
  }

  UploadJob? _tryDecodePayload(String payload) {
    try {
      return _decodePayload(payload);
    } on Object {
      return null;
    }
  }

  String _shortError(Object error) {
    final message = switch (error) {
      GatewayFailure(:final message) => message,
      FloodWaitException(:final waitSeconds) =>
        'Telegram asked to wait ${waitSeconds}s.',
      _ => error.toString(),
    };
    if (message.length <= 160) return message;
    return message.substring(0, 160);
  }

  int _nowMillis() => DateTime.now().millisecondsSinceEpoch;

  int _nextCreatedAt() {
    final now = _nowMillis();
    _lastCreatedAt = now > _lastCreatedAt ? now : _lastCreatedAt + 1;
    return _lastCreatedAt;
  }

  String _randomHex(int byteCount) {
    final buffer = StringBuffer();
    for (var i = 0; i < byteCount; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  void _ensureUsable() {
    if (_disposed) throw StateError('TransferQueue is disposed');
  }

  Future<T> _synchronized<T>(Future<T> Function() action) async {
    final previous = _serial;
    final gate = Completer<void>();
    _serial = gate.future;
    try {
      await previous;
      return await action();
    } finally {
      gate.complete();
    }
  }

  Future<void> _sleep(Duration duration) {
    final injected = _injectedSleep;
    if (injected != null) return injected(duration);
    final pending = _PendingSleep(Completer<void>());
    pending.timer = Timer(duration, () {
      _sleepTimers.remove(pending);
      if (!pending.completer.isCompleted) pending.completer.complete();
    });
    _sleepTimers.add(pending);
    return pending.completer.future;
  }

  void _cancelSleepTimers() {
    for (final pending in List<_PendingSleep>.of(_sleepTimers)) {
      pending.cancel();
    }
    _sleepTimers.clear();
  }
}

HybridClock Function() _defaultClockFactory() {
  final random = Random.secure();
  final deviceId = [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
  var lastMillis = 0;
  var counter = 0;
  return () {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now > lastMillis) {
      lastMillis = now;
      counter = 0;
    } else {
      counter++;
    }
    return HybridClock(
      physicalMillis: lastMillis,
      counter: counter,
      deviceId: deviceId,
    );
  };
}

class _BackupGateGateway implements TelegramGateway {
  _BackupGateGateway(this._inner, this._waitWhileClosed);

  final TelegramGateway _inner;
  final Future<void> Function() _waitWhileClosed;

  @override
  Future<String> createVaultChannel() => _inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => _inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      _inner.listPartRefs(uploadId);

  @override
  Future<Uint8List> downloadRange(String remoteFileId, int offset, int limit) =>
      _inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    await _waitWhileClosed();
    return _inner.sendPart(uploadId, partNumber, partCount, bytes);
  }
}

class _FloodWaitGateway implements TelegramGateway {
  _FloodWaitGateway(this._inner, this._sleep, this._maxConsecutiveWaits);

  final TelegramGateway _inner;
  final Future<void> Function(Duration) _sleep;
  final int _maxConsecutiveWaits;

  @override
  Future<String> createVaultChannel() => _inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => _inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      _inner.listPartRefs(uploadId);

  @override
  Future<Uint8List> downloadRange(String remoteFileId, int offset, int limit) =>
      _inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    var consecutiveWaits = 0;
    while (true) {
      try {
        return await _inner.sendPart(uploadId, partNumber, partCount, bytes);
      } on FloodWaitException catch (error) {
        consecutiveWaits++;
        if (consecutiveWaits > _maxConsecutiveWaits) rethrow;
        await _sleep(Duration(seconds: error.waitSeconds));
      }
    }
  }
}
