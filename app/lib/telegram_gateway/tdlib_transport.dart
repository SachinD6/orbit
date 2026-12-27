import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';

import '../tdlib_spike/tdlib_ffi.dart';
import 'gateway.dart';
import 'tdlib_auth.dart';
import 'tdlib_isolate_transport.dart';

/// Wraps one [TdJsonClient] handle as a [TdlibTransport].
///
/// [receive] must run on one isolate only. Concurrent receives from two
/// threads are forbidden by the TDLib C interface, so the receive loop owner
/// picks a single isolate and never shares this object across isolates.
class TdJsonTransport implements TdlibTransport {
  TdJsonTransport({TdJsonClient? client}) : _client = client ?? TdJsonClient() {
    _handle = _client.create();
    if (_handle == nullptr) {
      throw StateError('tdlib client create returned nullptr');
    }
  }

  final TdJsonClient _client;
  late final Pointer<Void> _handle;
  bool _closed = false;

  /// True while the underlying client handle exists. Tests fake this getter
  /// on their own transport doubles instead of constructing this class.
  bool get isAvailable => !_closed && _handle != nullptr;

  @override
  void send(String request) {
    if (!isAvailable) throw StateError('tdlib client is unavailable');
    _client.send(_handle, request);
  }

  @override
  String? receive({double timeoutSeconds = 0.05}) {
    if (!isAvailable) return null;
    return _client.receive(_handle, timeoutSeconds: timeoutSeconds);
  }

  @override
  String? execute(String request) => _client.execute(request);

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    if (_handle != nullptr) {
      _client.destroy(_handle);
    }
  }
}

/// Polls [transport.receive] and emits decoded JSON objects.
///
/// Receives are non-blocking so the UI isolate is never held for a receive
/// timeout. Queued messages drain in small bursts, yielding to the event
/// loop between bursts so a chat list sync does not starve frames. Run this
/// only from the one isolate that owns receiving, per [TdJsonTransport].
Stream<Map<String, dynamic>> tdlibDecodedUpdates(
  TdlibTransport transport, {
  Duration pollInterval = const Duration(milliseconds: 10),
  int maxQueuedEvents = 1024,
}) {
  if (maxQueuedEvents <= 0) {
    throw ArgumentError.value(maxQueuedEvents, 'maxQueuedEvents');
  }
  const burst = 16;
  Timer? timer;
  var cancelled = false;
  var yieldScheduled = false;
  var dispatchScheduled = false;
  var sequence = 0;
  // File progress updates coalesce per file so bursts stay small; other
  // updates keep FIFO order under the queue cap.
  final pending = <Object, Map<String, dynamic>>{};
  late final StreamController<Map<String, dynamic>> controller;

  void dispatch() {
    if (cancelled || !controller.hasListener || controller.isPaused) return;
    var sent = 0;
    while (sent < burst && pending.isNotEmpty && !controller.isPaused) {
      final key = pending.keys.first;
      controller.add(pending.remove(key)!);
      sent++;
    }
    if (pending.isNotEmpty && !controller.isPaused && !dispatchScheduled) {
      dispatchScheduled = true;
      Future<void>.delayed(Duration.zero, () {
        dispatchScheduled = false;
        dispatch();
      });
    }
  }

  void enqueue(Map<String, dynamic> decoded) {
    final key = _progressCoalesceKey(decoded) ?? ++sequence;
    pending[key] = decoded;
  }

  void drain() {
    if (cancelled || yieldScheduled) return;
    var processed = 0;
    while (processed < burst && !cancelled) {
      if (pending.length >= maxQueuedEvents) break;
      final raw = _receiveQuietly(transport);
      if (raw == null) break;
      processed++;
      final decoded = _tryDecode(raw);
      if (decoded == null) continue;
      enqueue(decoded);
    }
    dispatch();
    if (processed == burst && !cancelled) {
      yieldScheduled = true;
      Future<void>.delayed(Duration.zero, () {
        yieldScheduled = false;
        drain();
      });
    }
  }

  controller = StreamController<Map<String, dynamic>>(
    onListen: () {
      timer = Timer.periodic(pollInterval, (_) => drain());
      drain();
    },
    onResume: () {
      dispatch();
      drain();
    },
    onCancel: () {
      cancelled = true;
      timer?.cancel();
      pending.clear();
    },
  );
  return controller.stream;
}

Object? _progressCoalesceKey(Map<String, dynamic> message) {
  if (message['@extra'] != null) return null;
  final type = message['@type'];
  if (type == 'updateFile') {
    final file = _asMap(message['file']);
    final id = _asInt(file?['id']);
    return id == 0 ? null : 'file:$id';
  }
  if (type == 'file') {
    final id = _asInt(message['id']);
    return id == 0 ? null : 'file:$id';
  }
  return null;
}

String? _receiveQuietly(TdlibTransport transport) {
  try {
    return transport.receive(timeoutSeconds: 0);
  } on Object {
    return null;
  }
}

Map<String, dynamic>? _tryDecode(String raw) {
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } on FormatException {
    return null;
  }
}

/// Sends one decoded request object. Production wiring encodes it to JSON
/// and hands it to a transport.
typedef TdlibRequestSender = void Function(Map<String, Object?> request);

/// Progress snapshot for one local file id, parsed from a TDLib file object.
class TdlibFileProgress {
  const TdlibFileProgress({
    required this.localId,
    required this.size,
    required this.expectedSize,
    required this.downloadOffset,
    required this.downloadedPrefixSize,
    required this.downloadedSize,
    this.uploadedSize = 0,
    required this.remoteId,
    required this.remoteUniqueId,
    required this.isDownloadingCompleted,
    required this.isDownloadingActive,
    required this.isUploadingCompleted,
    this.canBeDeleted = true,
    this.canBeDownloaded = true,
    this.localPath = '',
  });

  factory TdlibFileProgress.fromFileJson(Map<String, dynamic> file) {
    final local = _asMap(file['local']) ?? const <String, dynamic>{};
    final remote = _asMap(file['remote']) ?? const <String, dynamic>{};
    return TdlibFileProgress(
      localId: _asInt(file['id']),
      size: _asInt(file['size']),
      expectedSize: _asInt(file['expected_size']),
      downloadOffset: _asInt(local['download_offset']),
      downloadedPrefixSize: _asInt(local['downloaded_prefix_size']),
      downloadedSize: _asInt(local['downloaded_size']),
      uploadedSize: _asInt(remote['uploaded_size']),
      remoteId: _asString(remote['id']),
      remoteUniqueId: _asString(remote['unique_id']),
      isDownloadingCompleted: _asBool(local['is_downloading_completed']) ||
          _asBool(remote['is_downloading_completed']),
      isDownloadingActive: _asBool(local['is_downloading_active']),
      isUploadingCompleted: _asBool(remote['is_uploading_completed']),
      canBeDeleted: local.containsKey('can_be_deleted')
          ? _asBool(local['can_be_deleted'])
          : true,
      canBeDownloaded: local.containsKey('can_be_downloaded')
          ? _asBool(local['can_be_downloaded'])
          : true,
      localPath: _asString(local['path']),
    );
  }

  /// Local int32 file id. Never persisted as a durable reference.
  final int localId;
  final int size;
  final int expectedSize;

  /// Offset the current download starts from. [downloadedPrefixSize] is
  /// measured from this offset.
  final int downloadOffset;
  final int downloadedPrefixSize;
  final int downloadedSize;
  final int uploadedSize;
  final String remoteId;
  final String remoteUniqueId;
  final bool isDownloadingCompleted;
  final bool isDownloadingActive;
  final bool isUploadingCompleted;
  final bool canBeDeleted;
  final bool canBeDownloaded;
  final String localPath;

  /// True when the local file resides inside TDLib's managed cache and can be
  /// read via `readFilePart`.
  bool get isInCache => canBeDeleted;
}

/// Routes decoded TDLib JSON between request futures and update listeners.
class UpdateRouter {
  UpdateRouter(
    Stream<Map<String, dynamic>> source, {
    required TdlibRequestSender sender,
    Duration requestTimeout = const Duration(seconds: 30),
  })  : _sender = sender,
        _requestTimeout = requestTimeout {
    _subscription = source.listen(handleDecoded);
  }

  /// Wires a transport receive loop and a JSON sender in one call.
  factory UpdateRouter.fromTransport(TdlibTransport transport) {
    return UpdateRouter(
      tdlibDecodedUpdates(transport),
      sender: (request) => transport.send(jsonEncode(request)),
    );
  }

  /// Wires a background [TdlibIsolateSession] receive stream and sender.
  factory UpdateRouter.fromIsolate(TdlibIsolateSession session) {
    return UpdateRouter(
      session.decodedUpdates,
      sender: session.sendMap,
    );
  }

  final TdlibRequestSender _sender;
  final Duration _requestTimeout;
  final Map<String, _PendingRequest> _pending = {};
  final Map<int, TdlibFileProgress> _fileProgress = {};
  final List<_FileWaiter> _waiters = [];
  final List<_ProgressObserver> _sendProgressObservers = [];
  final LinkedHashMap<int, Map<String, dynamic>> _sendOutcomes =
      LinkedHashMap<int, Map<String, dynamic>>();
  final Map<int, List<Completer<Map<String, dynamic>>>> _sendWaiters = {};
  final StreamController<Map<String, dynamic>> _updates =
      StreamController<Map<String, dynamic>>.broadcast();
  late final StreamSubscription<Map<String, dynamic>> _subscription;
  int _counter = 0;
  bool _closed = false;

  static const int maxSendOutcomeEntries = 256;

  /// Decoded objects that did not complete a pending request.
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  /// Latest parsed progress per local file id.
  Map<int, TdlibFileProgress> get fileProgress =>
      Map<int, TdlibFileProgress>.unmodifiable(_fileProgress);

  TdlibFileProgress? fileProgressFor(int localId) => _fileProgress[localId];

  /// Sends [request] with a fresh `@extra` and completes when the matching
  /// response arrives. Flood errors complete with [FloodWaitException];
  /// other errors complete with a sanitized [GatewayFailure]. Unanswered
  /// requests time out after the router's request timeout.
  Future<Map<String, dynamic>> sendRequest(
    Map<String, Object?> request,
  ) {
    if (_closed) {
      return Future<Map<String, dynamic>>.error(
        const GatewayFailure('update router is closed'),
      );
    }
    final extra = 'orbit-${++_counter}';
    final copy = Map<String, Object?>.from(request)..['@extra'] = extra;
    final pending = _PendingRequest(Completer<Map<String, dynamic>>());
    _pending[extra] = pending;
    pending.timer = Timer(_requestTimeout, () => _expirePending(extra));
    _sendOrFail(extra, copy, pending.completer);
    return pending.completer.future;
  }

  void _expirePending(String extra) {
    final pending = _pending.remove(extra);
    if (pending == null || pending.completer.isCompleted) return;
    pending.completer.completeError(
      const GatewayFailure('tdlib request timed out'),
    );
  }

  void _sendOrFail(
    String extra,
    Map<String, Object?> copy,
    Completer<Map<String, dynamic>> completer,
  ) {
    try {
      _sender(copy);
    } on Object {
      final pending = _pending.remove(extra);
      pending?.timer?.cancel();
      if (!completer.isCompleted) {
        completer.completeError(
          const GatewayFailure('tdlib transport send failed'),
        );
      }
    }
  }

  /// Routes one decoded object. Responses complete their pending request;
  /// everything else is broadcast on [updates].
  void handleDecoded(Map<String, dynamic> message) {
    if (_closed) return;
    final type = message['@type'];
    if (type == 'updateFile') _recordFile(message);
    if (type == 'file') {
      _storeProgress(TdlibFileProgress.fromFileJson(message));
    }
    if (type == 'updateMessageSendSucceeded' ||
        type == 'updateMessageSendFailed') {
      _recordSendOutcome(message);
    }
    final extra = message['@extra'];
    final pending = extra is String ? _pending.remove(extra) : null;
    if (pending != null) {
      pending.timer?.cancel();
      _completePending(pending.completer, message);
      return;
    }
    _updates.add(message);
  }

  void _recordSendOutcome(Map<String, dynamic> message) {
    final oldMessageId = _asInt(message['old_message_id']);
    if (oldMessageId == 0) return;
    final waiters = _sendWaiters.remove(oldMessageId);
    if (waiters != null && waiters.isNotEmpty) {
      for (final waiter in waiters) {
        if (!waiter.isCompleted) waiter.complete(message);
      }
      return;
    }
    _sendOutcomes.remove(oldMessageId);
    _sendOutcomes[oldMessageId] = message;
    while (_sendOutcomes.length > maxSendOutcomeEntries) {
      _sendOutcomes.remove(_sendOutcomes.keys.first);
    }
  }

  /// Removes and returns a buffered `updateMessageSendSucceeded` or
  /// `updateMessageSendFailed` update for [oldMessageId], if present.
  Map<String, dynamic>? consumeSendOutcome(int oldMessageId) =>
      _sendOutcomes.remove(oldMessageId);

  /// Waits for `updateMessageSendSucceeded` or `updateMessageSendFailed` for
  /// [oldMessageId]. Consumes an already-buffered outcome immediately so
  /// updates arriving before this call cannot race. Inactivity [timeout]
  /// resets whenever [localFileId]'s `uploadedSize` advances, capped by a hard
  /// safety ceiling (`timeout * 8` when `timeout < 5s`, otherwise
  /// `timeout * 16`).
  Future<Map<String, dynamic>> waitForMessageSendOutcome({
    required int oldMessageId,
    required int localFileId,
    required Duration timeout,
    void Function(int failedMessageId)? onFailedMessageId,
  }) async {
    final buffered = _sendOutcomes.remove(oldMessageId);
    if (buffered != null) {
      _notifyFailedMessageId(buffered, onFailedMessageId);
      return resolveMessageSendOutcome(buffered);
    }
    if (_closed) {
      throw const GatewayFailure('update router is closed');
    }

    final completer = Completer<Map<String, dynamic>>();
    _sendWaiters.putIfAbsent(oldMessageId, () => []).add(completer);

    final start = DateTime.now();
    final maxTotal =
        timeout < const Duration(seconds: 5) ? timeout * 8 : timeout * 16;
    final hardDeadline = start.add(maxTotal);
    var inactivityDeadline = start.add(timeout);
    var lastUploaded = _fileProgress[localFileId]?.uploadedSize ?? 0;

    Timer? inactivityTimer;
    Timer? hardTimer;
    _ProgressObserver? observer;

    void failTimeout() {
      if (!completer.isCompleted) {
        completer.completeError(
          const GatewayFailure('timed out waiting for message send outcome'),
        );
      }
    }

    void armInactivityTimer() {
      inactivityTimer?.cancel();
      final remaining = inactivityDeadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        failTimeout();
        return;
      }
      inactivityTimer = Timer(remaining, failTimeout);
    }

    void resetInactivity() {
      final refreshed = DateTime.now().add(timeout);
      inactivityDeadline =
          refreshed.isBefore(hardDeadline) ? refreshed : hardDeadline;
      armInactivityTimer();
    }

    hardTimer = Timer(maxTotal, failTimeout);
    armInactivityTimer();

    if (localFileId != 0) {
      observer = _ProgressObserver(localFileId, (progress) {
        if (progress.uploadedSize > lastUploaded) {
          lastUploaded = progress.uploadedSize;
          resetInactivity();
        }
      });
      _sendProgressObservers.add(observer);
    }

    try {
      final event = await completer.future;
      _notifyFailedMessageId(event, onFailedMessageId);
      return resolveMessageSendOutcome(event);
    } finally {
      inactivityTimer?.cancel();
      hardTimer.cancel();
      if (observer != null) {
        _sendProgressObservers.remove(observer);
      }
      final waiters = _sendWaiters[oldMessageId];
      if (waiters != null) {
        waiters.remove(completer);
        if (waiters.isEmpty) _sendWaiters.remove(oldMessageId);
      }
    }
  }

  void _completePending(
    Completer<Map<String, dynamic>> completer,
    Map<String, dynamic> message,
  ) {
    if (completer.isCompleted) return;
    if (message['@type'] == 'error') {
      completer.completeError(tdlibExceptionForError(message));
    } else {
      completer.complete(message);
    }
  }

  void _recordFile(Map<String, dynamic> message) {
    final file = _asMap(message['file']);
    if (file == null) return;
    _storeProgress(TdlibFileProgress.fromFileJson(file));
  }

  static const int maxFileProgressEntries = 2000;

  void _storeProgress(TdlibFileProgress progress) {
    _fileProgress.remove(progress.localId);
    _fileProgress[progress.localId] = progress;
    while (_fileProgress.length > maxFileProgressEntries) {
      _fileProgress.remove(_fileProgress.keys.first);
    }
    for (final waiter in [..._waiters]) {
      _satisfyWaiter(waiter, progress);
    }
    for (final observer in [..._sendProgressObservers]) {
      if (observer.localId == progress.localId) {
        observer.onProgress(progress);
      }
    }
  }

  void _satisfyWaiter(_FileWaiter waiter, TdlibFileProgress progress) {
    if (waiter.localId != progress.localId || !waiter.test(progress)) return;
    if (waiter.completer.isCompleted) return;
    waiter.completer.complete(progress);
  }

  /// Completes with the first progress for [localId] matching [test], using
  /// the cached snapshot when it already matches.
  Future<TdlibFileProgress> waitForFileProgress(
    int localId,
    bool Function(TdlibFileProgress progress) test, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final cached = _fileProgress[localId];
    if (cached != null && test(cached)) return cached;
    final waiter = _FileWaiter(localId, test, Completer<TdlibFileProgress?>());
    _waiters.add(waiter);
    try {
      final result = await waiter.completer.future.timeout(timeout);
      return result!;
    } on TimeoutException {
      throw const GatewayFailure('timed out waiting for file progress');
    } finally {
      _waiters.remove(waiter);
    }
  }

  /// Waits for the first progress update for [localId] matching [test] (using
  /// the cached snapshot when it already matches), or returns `null` when
  /// [timeout] elapses. Always cancels its timer and removes its waiter on
  /// completion. Throws [GatewayFailure] if the router is closed while waiting.
  Future<TdlibFileProgress?> awaitFileProgress(
    int localId,
    bool Function(TdlibFileProgress progress) test, {
    required Duration timeout,
  }) async {
    final cached = _fileProgress[localId];
    if (cached != null && test(cached)) return cached;
    if (_closed) {
      throw const GatewayFailure('update router is closed');
    }
    final waiter = _FileWaiter(localId, test, Completer<TdlibFileProgress?>());
    _waiters.add(waiter);
    final timer = Timer(timeout, () {
      if (!waiter.completer.isCompleted) {
        waiter.completer.complete(null);
      }
    });
    try {
      return await waiter.completer.future;
    } finally {
      timer.cancel();
      _waiters.remove(waiter);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _subscription.cancel();
    for (final pending in _pending.values) {
      pending.timer?.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer
            .completeError(const GatewayFailure('update router closed'));
      }
    }
    _pending.clear();
    for (final waiter in _waiters) {
      if (!waiter.completer.isCompleted) {
        waiter.completer
            .completeError(const GatewayFailure('update router closed'));
      }
    }
    _waiters.clear();
    _sendProgressObservers.clear();
    for (final waiters in _sendWaiters.values) {
      for (final waiter in waiters) {
        if (!waiter.isCompleted) {
          waiter.completeError(const GatewayFailure('update router closed'));
        }
      }
    }
    _sendWaiters.clear();
    _sendOutcomes.clear();
    await _updates.close();
  }
}

class _PendingRequest {
  _PendingRequest(this.completer);

  final Completer<Map<String, dynamic>> completer;
  Timer? timer;
}

class _FileWaiter {
  _FileWaiter(this.localId, this.test, this.completer);

  final int localId;
  final bool Function(TdlibFileProgress progress) test;
  final Completer<TdlibFileProgress?> completer;
}

class _ProgressObserver {
  _ProgressObserver(this.localId, this.onProgress);

  final int localId;
  final void Function(TdlibFileProgress progress) onProgress;
}

final RegExp _floodPattern = RegExp(
  r'FLOOD_(?:PREMIUM_)?WAIT_(\d+)|retry\s+after\s+(\d+)',
  caseSensitive: false,
);
final RegExp _windowsPathPattern = RegExp(r'[A-Za-z]:\\[^\s]*');
final RegExp _unixPathPattern = RegExp(r'/(?:[^\s/]+/)+[^\s/]*');
final RegExp _whitespacePattern = RegExp(r'\s+');

/// Extracts flood-wait seconds from a TDLib error message, clamped to
/// `[0, 86400]`.
int parseFloodWaitSeconds(String message) {
  final match = _floodPattern.firstMatch(message);
  final raw = match?.group(1) ?? match?.group(2);
  final parsed = raw == null ? 0 : int.tryParse(raw) ?? 0;
  if (parsed < 0) return 0;
  return parsed > 86400 ? 86400 : parsed;
}

/// Extracts a TDLib error payload from either a nested `error` map or flat
/// `error_code` / `error_message` fields.
Map<String, dynamic> extractTdlibError(Map<String, dynamic> container) {
  final nested = _asMap(container['error']);
  if (nested != null) return nested;
  return <String, dynamic>{
    'code': container['error_code'],
    'message': container['error_message'],
  };
}

/// Extracts the committed message from `updateMessageSendSucceeded`, or throws
/// the mapped [FloodWaitException] / [GatewayFailure] for
/// `updateMessageSendFailed`.
Map<String, dynamic> resolveMessageSendOutcome(Map<String, dynamic> event) {
  final type = event['@type'];
  if (type == 'updateMessageSendSucceeded') {
    final message = _asMap(event['message']);
    if (message == null) {
      throw const GatewayFailure('send succeeded event has no message');
    }
    return message;
  }
  if (type == 'updateMessageSendFailed') {
    throw tdlibExceptionForError(extractTdlibError(event));
  }
  throw const GatewayFailure('unexpected message send outcome');
}

void _notifyFailedMessageId(
  Map<String, dynamic> event,
  void Function(int failedMessageId)? onFailedMessageId,
) {
  if (onFailedMessageId == null ||
      event['@type'] != 'updateMessageSendFailed') {
    return;
  }
  final failedId = _asInt(_asMap(event['message'])?['id']);
  if (failedId != 0) onFailedMessageId(failedId);
}

/// Maps one TDLib error object to the exception callers branch on.
///
/// Flood errors (`420` and `429`) carry seconds in the message. Other errors
/// keep only the code and a truncated, path-free slice of the server message.
Exception tdlibExceptionForError(Map<String, dynamic> error) {
  final code = _asInt(error['code']);
  final rawMessage = _asString(error['message']);
  if (code == 420 || code == 429) {
    return FloodWaitException(parseFloodWaitSeconds(rawMessage));
  }
  final message = _sanitizeServerMessage(rawMessage);
  return GatewayFailure('tdlib error $code: $message');
}

String _sanitizeServerMessage(String message) {
  var cleaned = message.replaceAll(_windowsPathPattern, '<path>');
  cleaned = cleaned.replaceAll(_unixPathPattern, '<path>');
  cleaned = cleaned.replaceAll(_whitespacePattern, ' ').trim();
  if (cleaned.isEmpty) cleaned = '(no message)';
  return cleaned.length > 120 ? cleaned.substring(0, 120) : cleaned;
}

Map<String, dynamic>? _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

int _asInt(Object? value) => value is int ? value : 0;

String _asString(Object? value) => value is String ? value : '';

bool _asBool(Object? value) => value is bool ? value : false;
