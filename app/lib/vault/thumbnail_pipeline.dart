import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'thumbnail_cache.dart';

/// Handle returned by [ThumbnailPipeline.request].
///
/// Cancelling before the request starts removes it from the LIFO queue before
/// the loader is ever invoked.
class ThumbnailLoadHandle {
  ThumbnailLoadHandle._(this.future, this._onCancel);

  factory ThumbnailLoadHandle.completed(ThumbnailEntry? entry) =>
      ThumbnailLoadHandle._(SynchronousFuture<ThumbnailEntry?>(entry), null);

  final Future<ThumbnailEntry?> future;
  final void Function()? _onCancel;
  bool _cancelled = false;
  bool _wasDropped = false;

  bool get isCancelled => _cancelled;
  bool get wasDropped => _wasDropped;

  void _markDropped() {
    _wasDropped = true;
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// Bounded LIFO scheduler with deduplication and cancellation for thumbnail
/// loads.
///
/// Warm RAM hits returned by [peek] complete immediately with a
/// [SynchronousFuture] without entering the queue. Cold requests are
/// deduplicated by node id, kept in a LIFO stack (most recently requested
/// visible tile pops next), and capped at [maxQueued] by evicting the oldest
/// entries at the bottom of the stack.
class ThumbnailPipeline {
  ThumbnailPipeline({
    required Future<ThumbnailEntry?> Function(
      String nodeId, {
      String? fingerprint,
      bool Function()? isCancelled,
    }) load,
    ThumbnailEntry? Function(String nodeId, {String? fingerprint})? peek,
    int maxQueued = 30,
    int maxConcurrent = 4,
  })  : _load = load,
        _peek = peek,
        _maxQueued = maxQueued,
        _maxConcurrent = maxConcurrent {
    if (maxQueued < 0) {
      throw ArgumentError.value(maxQueued, 'maxQueued', 'must be >= 0');
    }
    if (maxConcurrent < 1) {
      throw ArgumentError.value(maxConcurrent, 'maxConcurrent', 'must be >= 1');
    }
  }

  final Future<ThumbnailEntry?> Function(
    String nodeId, {
    String? fingerprint,
    bool Function()? isCancelled,
  }) _load;
  final ThumbnailEntry? Function(String nodeId, {String? fingerprint})? _peek;
  final int _maxQueued;
  final int _maxConcurrent;

  final List<_PipelineEntry> _queue = <_PipelineEntry>[];
  final Map<String, _PipelineEntry> _entriesByNode = <String, _PipelineEntry>{};
  int _activeCount = 0;
  int _droppedCount = 0;
  int _cancelledBeforeStartCount = 0;
  bool _disposed = false;

  int get queuedCount => _queue.length;
  int get activeCount => _activeCount;
  int get droppedCount => _droppedCount;
  int get cancelledBeforeStartCount => _cancelledBeforeStartCount;

  /// Requests the thumbnail for [nodeId].
  ThumbnailLoadHandle request(String nodeId, {String? fingerprint}) {
    if (_disposed) {
      return ThumbnailLoadHandle.completed(null);
    }

    final peek = _peek;
    if (peek != null) {
      final warm = peek(nodeId, fingerprint: fingerprint);
      if (warm != null) {
        return ThumbnailLoadHandle.completed(warm);
      }
    }

    final existing = _entriesByNode[nodeId];
    if (existing != null &&
        !existing.invalidated &&
        !existing.removed &&
        !existing.cancelled) {
      if (existing.fingerprint == fingerprint) {
        if (!existing.started) {
          _bumpToTop(existing);
        }
        return _attachWaiter(existing);
      }
      invalidate(nodeId);
    }

    final entry = _PipelineEntry(
      nodeId: nodeId,
      fingerprint: fingerprint,
    );
    _entriesByNode[nodeId] = entry;
    final handle = _attachWaiter(entry);

    if (_activeCount < _maxConcurrent && _queue.isEmpty) {
      _startEntry(entry);
      return handle;
    }

    if (_maxQueued == 0) {
      entry.removed = true;
      if (identical(_entriesByNode[nodeId], entry)) {
        _entriesByNode.remove(nodeId);
      }
      _droppedCount++;
      entry.markDropped();
      entry.completeAll(null);
      return handle;
    }

    _queue.add(entry);
    while (_queue.length > _maxQueued) {
      final evicted = _queue.removeAt(0);
      evicted.removed = true;
      if (identical(_entriesByNode[evicted.nodeId], evicted)) {
        _entriesByNode.remove(evicted.nodeId);
      }
      _droppedCount++;
      evicted.markDropped();
      evicted.completeAll(null);
    }
    _pump();
    return handle;
  }

  /// Drops any queued or deduplicated tracking for [nodeId] so subsequent
  /// requests load fresh data.
  void invalidate(String nodeId) {
    final existing = _entriesByNode.remove(nodeId);
    if (existing == null) return;
    existing.invalidated = true;
    existing.cancelled = true;
    if (!existing.started && !existing.removed) {
      existing.removed = true;
      _queue.remove(existing);
    }
    existing.completeAll(null);
  }

  /// Clears all queued requests and completes all waiting handles with `null`.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final queued = _queue.toList(growable: false);
    _queue.clear();
    for (final entry in queued) {
      entry.removed = true;
      entry.cancelled = true;
      entry.invalidated = true;
      entry.completeAll(null);
    }
    final tracked = _entriesByNode.values.toList(growable: false);
    _entriesByNode.clear();
    for (final entry in tracked) {
      entry.cancelled = true;
      entry.invalidated = true;
      entry.completeAll(null);
    }
  }

  ThumbnailLoadHandle _attachWaiter(_PipelineEntry entry) {
    final completer = Completer<ThumbnailEntry?>();
    final handle = ThumbnailLoadHandle._(
      completer.future,
      () => _cancelWaiter(entry, completer),
    );
    entry.waiters.add((completer: completer, handle: handle));
    return handle;
  }

  void _cancelWaiter(
    _PipelineEntry entry,
    Completer<ThumbnailEntry?> completer,
  ) {
    final before = entry.waiters.length;
    entry.waiters
        .removeWhere((waiter) => identical(waiter.completer, completer));
    final removed = entry.waiters.length != before;
    if (!completer.isCompleted) {
      completer.complete(null);
    }
    if (!removed || entry.waiters.isNotEmpty) return;

    if (!entry.started) {
      if (!entry.removed) {
        entry.removed = true;
        entry.cancelled = true;
        _queue.remove(entry);
        if (identical(_entriesByNode[entry.nodeId], entry)) {
          _entriesByNode.remove(entry.nodeId);
        }
        _cancelledBeforeStartCount++;
      }
      return;
    }

    entry.cancelled = true;
  }

  void _bumpToTop(_PipelineEntry entry) {
    final index = _queue.indexOf(entry);
    if (index >= 0 && index < _queue.length - 1) {
      _queue.removeAt(index);
      _queue.add(entry);
    }
  }

  void _pump() {
    while (!_disposed && _activeCount < _maxConcurrent && _queue.isNotEmpty) {
      final next = _queue.removeLast();
      if (next.removed || next.invalidated) {
        continue;
      }
      _startEntry(next);
    }
  }

  void _startEntry(_PipelineEntry entry) {
    entry.started = true;
    _activeCount++;
    unawaited(_runEntry(entry));
  }

  Future<void> _runEntry(_PipelineEntry entry) async {
    try {
      final result = await _load(
        entry.nodeId,
        fingerprint: entry.fingerprint,
        isCancelled: () => entry.cancelled || entry.invalidated || _disposed,
      );
      if (entry.cancelled || entry.invalidated || _disposed) {
        entry.completeAll(null);
      } else {
        entry.completeAll(result);
      }
    } on Object catch (error, stackTrace) {
      if (entry.cancelled || entry.invalidated || _disposed) {
        entry.completeAll(null);
      } else {
        entry.completeAllError(error, stackTrace);
      }
    } finally {
      if (identical(_entriesByNode[entry.nodeId], entry)) {
        _entriesByNode.remove(entry.nodeId);
      }
      _activeCount--;
      _pump();
    }
  }
}

class _PipelineEntry {
  _PipelineEntry({
    required this.nodeId,
    required this.fingerprint,
  });

  final String nodeId;
  final String? fingerprint;
  final List<
          ({Completer<ThumbnailEntry?> completer, ThumbnailLoadHandle handle})>
      waiters = <({
    Completer<ThumbnailEntry?> completer,
    ThumbnailLoadHandle handle,
  })>[];
  bool started = false;
  bool cancelled = false;
  bool invalidated = false;
  bool removed = false;

  void markDropped() {
    for (final waiter in waiters) {
      waiter.handle._markDropped();
    }
  }

  void completeAll(ThumbnailEntry? value) {
    if (waiters.isEmpty) return;
    final snapshot = waiters.toList(growable: false);
    waiters.clear();
    for (final waiter in snapshot) {
      if (!waiter.completer.isCompleted) {
        waiter.completer.complete(value);
      }
    }
  }

  void completeAllError(Object error, StackTrace stackTrace) {
    if (waiters.isEmpty) return;
    final snapshot = waiters.toList(growable: false);
    waiters.clear();
    for (final waiter in snapshot) {
      if (!waiter.completer.isCompleted) {
        waiter.completer.completeError(error, stackTrace);
      }
    }
  }
}
