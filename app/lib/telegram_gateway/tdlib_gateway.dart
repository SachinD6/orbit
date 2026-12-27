import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../transfers/adaptive_scheduler.dart';
import 'gateway.dart';
import 'part_envelope.dart';
import 'tdlib_transport.dart';

/// Block facts for one part, supplied by whoever split the ciphertext.
/// The gateway owns the header conventions (file id and version id derive
/// from the upload id); the caller owns block size and block count because
/// only it knows the version layout.
typedef PartBlockInfoFor = ({int blockSize, int blockCount}) Function({
  required int partNumber,
  required int partCount,
  required int partSize,
});

/// Maximum message ids sent in one TDLib `deleteMessages` request.
const int tdlibMaxDeleteBatchSize = 100;

/// Maximum byte count read per TDLib `readFilePart` request so the base64
/// JSON response stays well under [TdJsonClient.maxStringBytes] (8 MiB).
const int maxReadFilePartBytes = 2 * 1024 * 1024;

const int _maxLocalIdCacheEntries = 2000;

/// Title of the supergroup channel that holds one vault's ciphertext.
const String orbitVaultChannelTitle = 'Orbit Vault';

/// Result of sending one document and waiting for its upload to finish.
class TdlibSentDocument {
  const TdlibSentDocument({
    required this.message,
    required this.messageId,
    required this.localFileId,
    required this.remoteId,
    required this.remoteUniqueId,
    required this.size,
  });

  final Map<String, dynamic> message;
  final int messageId;

  /// Local int32 file id. Never persisted as a durable reference.
  final int localFileId;
  final String remoteId;
  final String remoteUniqueId;
  final int size;
}

/// Production [TelegramGateway] over TDLib. Telegram holds ciphertext only;
/// captions carry encrypted [PartHeader]s. Only remote file ids, unique ids,
/// chat ids, and message ids are treated as durable references.
class TdlibGateway
    implements TelegramGateway, PartDeletionGateway, StreamingDownloadGateway {
  TdlibGateway({
    required UpdateRouter router,
    required String vaultId,
    required List<int> metadataKey,
    required Directory tempDirectory,
    required PartBlockInfoFor blockInfoFor,
    String channelTitle = orbitVaultChannelTitle,
    String? vaultChatId,
    PartNonceSource? nonceSource,
    AdaptiveUploadScheduler? rateLimiter,
    Duration uploadTimeout = const Duration(seconds: 60),
    Duration downloadTimeout = const Duration(seconds: 60),
    Duration pollInterval = const Duration(milliseconds: 40),
    int historyMaxPages = 50,
    int historyMaxMessages = 2000,
  })  : _router = router,
        _vaultId = vaultId,
        _metadataKey = Uint8List.fromList(metadataKey),
        _tempDirectory = tempDirectory,
        _blockInfoFor = blockInfoFor,
        _channelTitle = channelTitle,
        _vaultChatId = vaultChatId,
        _nonceSource = nonceSource,
        _rateLimiter = rateLimiter,
        _uploadTimeout = uploadTimeout,
        _downloadTimeout = downloadTimeout,
        _pollInterval = pollInterval,
        _historyMaxPages = historyMaxPages,
        _historyMaxMessages = historyMaxMessages {
    if (metadataKey.length != 32) {
      throw ArgumentError.value(metadataKey.length, 'metadataKey');
    }
    if (historyMaxPages <= 0) {
      throw ArgumentError.value(historyMaxPages, 'historyMaxPages');
    }
    if (historyMaxMessages <= 0) {
      throw ArgumentError.value(historyMaxMessages, 'historyMaxMessages');
    }
    if (channelTitle.trim().isEmpty) {
      throw ArgumentError.value(channelTitle, 'channelTitle');
    }
  }

  final UpdateRouter _router;
  final String _vaultId;
  final Uint8List _metadataKey;
  final Directory _tempDirectory;
  final PartBlockInfoFor _blockInfoFor;
  final String _channelTitle;
  final PartNonceSource? _nonceSource;
  final AdaptiveUploadScheduler? _rateLimiter;
  final Duration _uploadTimeout;
  final Duration _downloadTimeout;
  final Duration _pollInterval;
  final int _historyMaxPages;
  final int _historyMaxMessages;
  final Random _random = Random.secure();
  final Map<String, int> _localIdByRemoteId = {};
  final TdlibDownloadCoordinator _downloadCoordinator =
      TdlibDownloadCoordinator();

  String? _vaultChatId;
  int? _captionLengthMaxCache;

  Future<T> _runWrite<T>(Future<T> Function() action) {
    final limiter = _rateLimiter;
    if (limiter == null) return action();
    return limiter.runGuardedWrite(action);
  }

  Future<T> _runRead<T>(
    Future<T> Function() action, {
    bool Function()? isCancelled,
  }) {
    final limiter = _rateLimiter;
    if (limiter == null) return action();
    return limiter.runGuardedRead(action, isCancelled: isCancelled);
  }

  @override
  Future<String> createVaultChannel() async {
    return _runWrite(() async {
      final response = await _router.sendRequest({
        '@type': 'createNewSupergroupChat',
        'title': _channelTitle,
        'is_forum': false,
        'is_channel': true,
        'description': 'Encrypted vault storage',
        'location': {
          '@type': 'chatLocation',
          'location': {
            '@type': 'location',
            'latitude': 0.0,
            'longitude': 0.0,
          },
        },
        'message_auto_delete_time': 0,
        'for_import': false,
      });
      final chatId = response['id'];
      if (chatId is! int) {
        throw const GatewayFailure('created channel has no chat id');
      }
      _vaultChatId = chatId.toString();
      return _vaultChatId!;
    });
  }

  /// Points this gateway at an existing vault channel, for example one
  /// found by trial decryption on a new device. A later
  /// [createVaultChannel] replaces it again.
  void setVaultChatId(String chatId) {
    if (chatId.trim().isEmpty) {
      throw ArgumentError.value(chatId, 'chatId');
    }
    _vaultChatId = chatId.trim();
  }

  /// Chat ids of channels titled exactly [_channelTitle] whose
  /// type is a supergroup channel, in the order the main chat list
  /// returns them. Pages `getChats` with the last chat of each full page
  /// as the next offset, as td_api requires. Duplicates across pages
  /// keep only their first occurrence.
  Future<List<String>> listVaultChannelCandidates({
    int pageLimit = 100,
    int maxPages = 50,
  }) async {
    if (pageLimit <= 0) {
      throw ArgumentError.value(pageLimit, 'pageLimit');
    }
    if (maxPages <= 0) {
      throw ArgumentError.value(maxPages, 'maxPages');
    }
    final candidates = <String>[];
    final seen = <String>{};
    var offsetOrder = 0;
    var offsetChatId = 0;
    for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
      final page = await _vaultCandidatePage(
        offsetOrder: offsetOrder,
        offsetChatId: offsetChatId,
        pageLimit: pageLimit,
      );
      for (final chat in page.chats) {
        final chatId = tdlibAsInt(chat['id']);
        if (chatId == 0 || !seen.add('$chatId')) continue;
        if (_isVaultChannel(chat)) candidates.add('$chatId');
      }
      final next = page.nextOffset;
      if (next == null) return candidates;
      offsetOrder = next.order;
      offsetChatId = next.chatId;
    }
    return candidates;
  }

  /// Finds `Orbit Vault` channel candidates. It asks TDLib to search known
  /// chats and then the server by title, then pages the main chat list, and
  /// returns every hit deduped in first-seen order.
  Future<List<String>> findVaultChannelCandidates({int limit = 50}) async {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit');
    }
    final found = <String>[];
    final seen = <String>{};
    for (final type in const ['searchChats', 'searchChatsOnServer']) {
      final Map<String, dynamic> response;
      try {
        response = await _runRead(
          () => _router.sendRequest({
            '@type': type,
            'query': _channelTitle,
            'type_filter': {'@type': 'searchChatTypeFilterChannel'},
            'limit': limit,
          }),
        );
      } on FloodWaitException {
        rethrow;
      } on AdaptiveSchedulerAborted {
        rethrow;
      } on Object {
        continue;
      }
      final ids = _chatListIds(response).take(limit);
      for (final chatId in ids) {
        if (chatId == 0 || !seen.add('$chatId')) continue;
        final Map<String, dynamic> chat;
        try {
          chat = await _getChat(chatId);
        } on FloodWaitException {
          rethrow;
        } on AdaptiveSchedulerAborted {
          rethrow;
        } on Object {
          continue;
        }
        if (_isVaultChannel(chat)) found.add('$chatId');
      }
    }
    final foundIds = found.toSet();
    for (final chatId in await listVaultChannelCandidates()) {
      if (foundIds.add(chatId)) found.add(chatId);
    }
    return found;
  }

  Future<
      ({
        List<Map<String, dynamic>> chats,
        ({int chatId, int order})? nextOffset
      })> _vaultCandidatePage({
    required int offsetOrder,
    required int offsetChatId,
    required int pageLimit,
  }) async {
    final response = await _sendChatListPage(
      offsetOrder: offsetOrder,
      offsetChatId: offsetChatId,
      pageLimit: pageLimit,
    );
    final chatIds = _chatListIds(response);
    final chats = <Map<String, dynamic>>[];
    for (final chatId in chatIds) {
      chats.add(await _getChat(chatId));
    }
    ({int chatId, int order})? nextOffset;
    if (chatIds.length == pageLimit && chatIds.isNotEmpty) {
      final lastId = chatIds.last;
      final order = _mainListOrder(chats.last);
      if (order != null && (order != offsetOrder || lastId != offsetChatId)) {
        nextOffset = (chatId: lastId, order: order);
      }
    }
    return (chats: chats, nextOffset: nextOffset);
  }

  Future<Map<String, dynamic>> _sendChatListPage({
    required int offsetOrder,
    required int offsetChatId,
    required int pageLimit,
  }) async {
    try {
      return await _runRead(
        () => _router.sendRequest({
          '@type': 'getChats',
          'chat_list': {'@type': 'chatListMain'},
          'limit': pageLimit,
          'offset_order': offsetOrder,
          'offset_chat_id': offsetChatId,
        }),
      );
    } on FloodWaitException {
      rethrow;
    } on AdaptiveSchedulerAborted {
      rethrow;
    } on Object {
      throw const GatewayFailure('could not list chats');
    }
  }

  Future<Map<String, dynamic>> _getChat(int chatId) async {
    try {
      return await _runRead(
        () => _router.sendRequest({
          '@type': 'getChat',
          'chat_id': chatId,
        }),
      );
    } on FloodWaitException {
      rethrow;
    } on AdaptiveSchedulerAborted {
      rethrow;
    } on Object {
      throw const GatewayFailure('could not read chat');
    }
  }

  bool _isVaultChannel(Map<String, dynamic> chat) {
    if (tdlibAsString(chat['title']) != _channelTitle) return false;
    final type = tdlibAsMap(chat['type']);
    return type?['@type'] == 'chatTypeSupergroup' &&
        type?['is_channel'] == true;
  }

  int? _mainListOrder(Map<String, dynamic> chat) {
    final positions = chat['positions'];
    if (positions is! List) return null;
    for (final raw in positions) {
      final position = tdlibAsMap(raw);
      if (position == null) continue;
      if (tdlibAsMap(position['list'])?['@type'] != 'chatListMain') {
        continue;
      }
      final order = tdlibAsInt64(position['order']);
      return order == 0 ? null : order;
    }
    return null;
  }

  List<int> _chatListIds(Map<String, dynamic> response) {
    final raw = response['chat_ids'];
    if (raw is! List) return const <int>[];
    return [
      for (final item in raw)
        if (item is int && item != 0) item,
    ];
  }

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    final chatId = _requireChatId();
    final header = _buildHeader(uploadId, partNumber, partCount, bytes.length);
    final caption = _encodeHeader(header);
    return _runWrite(() async {
      await _assertCaptionFits(caption);
      final file = await _writeTempPart(bytes);
      try {
        final sent = await sendTdlibDocument(
          router: _router,
          chatId: chatId,
          path: file.path,
          caption: caption,
          timeout: _uploadTimeout,
        );
        return _partRefFor(header, chatId, sent, bytes.length);
      } finally {
        _deleteQuietly(file);
      }
    });
  }

  PartRef _partRefFor(
    PartHeader header,
    int chatId,
    TdlibSentDocument sent,
    int partSize,
  ) {
    return PartRef(
      versionId: header.versionId,
      partNumber: header.partNumber,
      chatId: chatId.toString(),
      messageId: sent.messageId,
      remoteFileId: sent.remoteId,
      remoteUniqueId: sent.remoteUniqueId,
      offset: 0,
      size: partSize,
      blockCount: header.blockCount,
    );
  }

  PartHeader _buildHeader(
    String uploadId,
    int partNumber,
    int partCount,
    int partSize,
  ) {
    final info = _blockInfoFor(
      partNumber: partNumber,
      partCount: partCount,
      partSize: partSize,
    );
    return PartHeader(
      formatVersion: partHeaderFormatVersion,
      vaultId: _vaultId,
      uploadId: uploadId,
      fileId: uploadId,
      versionId: 'version-$uploadId',
      partNumber: partNumber,
      partCount: partCount,
      blockSize: info.blockSize,
      partSize: partSize,
      blockCount: info.blockCount,
    );
  }

  String _encodeHeader(PartHeader header) {
    return encodePartHeader(header, _metadataKey, nonceSource: _nonceSource);
  }

  Future<void> _assertCaptionFits(String caption) async {
    final maxLength = await captionLengthMax();
    if (caption.length > maxLength) {
      throw const GatewayFailure('part caption exceeds telegram limit');
    }
  }

  Future<File> _writeTempPart(List<int> bytes) async {
    final file = File(
      p.join(_tempDirectory.path, 'orbit-part-${_randomHex()}.bin'),
    );
    try {
      await _tempDirectory.create(recursive: true);
      await file.writeAsBytes(bytes);
    } on FileSystemException {
      _deleteQuietly(file);
      throw const GatewayFailure('temp part write failed');
    }
    return file;
  }

  String _randomHex() {
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) =>
      downloadRangeWithOptions(remoteFileId, offset, limit);

  @override
  Future<Uint8List> downloadRangeWithOptions(
    String remoteFileId,
    int offset,
    int limit, {
    DownloadRangeOptions options = const DownloadRangeOptions(),
  }) async {
    if (offset < 0 || limit < 0) {
      throw const GatewayFailure('negative download range');
    }
    if (limit == 0) return Uint8List(0);
    Future<Map<String, dynamic>> sendDownload(Map<String, dynamic> request) =>
        _runRead(
          () => _router.sendRequest(request),
          isCancelled: options.isCancelled,
        );
    var localId = await _runRead(
      () => _resolveLocalId(remoteFileId),
      isCancelled: options.isCancelled,
    );
    try {
      return await downloadTdlibRange(
        router: _router,
        localFileId: localId,
        offset: offset,
        limit: limit,
        timeout: _downloadTimeout,
        pollInterval: _pollInterval,
        priority: options.priority,
        readAheadBytes: options.readAheadBytes,
        keepWarm: options.keepWarm,
        expectedSize: options.partSize,
        isCancelled: options.isCancelled,
        coordinator: _downloadCoordinator,
        guardDownloadRequest: sendDownload,
      );
    } on FloodWaitException {
      rethrow;
    } on _TdlibDownloadCancelledException {
      throw const GatewayFailure('download cancelled');
    } on Object catch (error) {
      final canRefresh =
          error is _TdlibDownloadAbortedException || error is GatewayFailure;
      final chatId = options.chatId;
      final messageId = options.messageId;
      if (!canRefresh ||
          options.isCancelled?.call() == true ||
          chatId == null ||
          messageId == null ||
          messageId <= 0) {
        if (error is _TdlibDownloadAbortedException) {
          throw const GatewayFailure('download aborted by tdlib');
        }
        rethrow;
      }
      final refreshedId = await _runRead(
        () => _refreshLocalIdFromMessage(
          chatId: chatId,
          messageId: messageId,
          remoteFileId: remoteFileId,
        ),
        isCancelled: options.isCancelled,
      );
      if (refreshedId == null || refreshedId == 0) {
        if (error is _TdlibDownloadAbortedException) {
          throw const GatewayFailure('download aborted by tdlib');
        }
        rethrow;
      }
      localId = refreshedId;
      try {
        return await downloadTdlibRange(
          router: _router,
          localFileId: localId,
          offset: offset,
          limit: limit,
          timeout: _downloadTimeout,
          pollInterval: _pollInterval,
          priority: options.priority,
          readAheadBytes: options.readAheadBytes,
          keepWarm: options.keepWarm,
          expectedSize: options.partSize,
          isCancelled: options.isCancelled,
          coordinator: _downloadCoordinator,
          guardDownloadRequest: sendDownload,
          skipFastPath: true,
        );
      } on _TdlibDownloadCancelledException {
        throw const GatewayFailure('download cancelled');
      } on _TdlibDownloadAbortedException {
        throw const GatewayFailure('download aborted by tdlib');
      }
    }
  }

  @override
  Future<void> cancelDownload(String remoteFileId) async {
    final localId = _localIdByRemoteId[remoteFileId];
    if (localId == null || localId == 0) return;
    if (_downloadCoordinator.hasActive(localId)) return;
    await _cancelIfActive(_router, localId);
  }

  Future<int?> _refreshLocalIdFromMessage({
    required String chatId,
    required int messageId,
    required String remoteFileId,
  }) async {
    final parsedChatId = int.tryParse(chatId);
    if (parsedChatId == null || parsedChatId == 0) return null;
    try {
      final response = await _router.sendRequest({
        '@type': 'getMessage',
        'chat_id': parsedChatId,
        'message_id': messageId,
      });
      final document = tdlibMessageDocument(response);
      final freshId = tdlibAsInt(document?['id']);
      if (freshId == 0) return null;
      _localIdByRemoteId.remove(remoteFileId);
      _localIdByRemoteId[remoteFileId] = freshId;
      while (_localIdByRemoteId.length > _maxLocalIdCacheEntries) {
        _localIdByRemoteId.remove(_localIdByRemoteId.keys.first);
      }
      return freshId;
    } on FloodWaitException {
      rethrow;
    } on Object {
      return null;
    }
  }

  Future<int> _resolveLocalId(String remoteFileId) async {
    final cached = _localIdByRemoteId.remove(remoteFileId);
    if (cached != null) {
      _localIdByRemoteId[remoteFileId] = cached;
      return cached;
    }
    final response = await _router.sendRequest({
      '@type': 'getRemoteFile',
      'remote_file_id': remoteFileId,
      'file_type': null,
    });
    final localId = tdlibAsInt(response['id']);
    if (localId == 0) {
      throw const GatewayFailure('remote file has no local file');
    }
    _localIdByRemoteId[remoteFileId] = localId;
    while (_localIdByRemoteId.length > _maxLocalIdCacheEntries) {
      _localIdByRemoteId.remove(_localIdByRemoteId.keys.first);
    }
    return localId;
  }

  @override
  Future<int> captionLengthMax() async {
    final cached = _captionLengthMaxCache;
    if (cached != null) return cached;
    try {
      final response = await _router.sendRequest(const {
        '@type': 'getOption',
        'name': 'message_caption_length_max',
      });
      final value = tdlibAsInt64(response['value']);
      if (value > 0) {
        _captionLengthMaxCache = value;
        return value;
      }
    } on Object {
      // Any failure falls back to the conservative plain-account default.
    }
    return 1024;
  }

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) async {
    final byNumber = <int, PartRef>{};
    int? expectedPartCount;
    await fetchTdlibChatHistory(
      router: _router,
      chatId: _requireChatId(),
      maxPages: _historyMaxPages,
      maxMessages: _historyMaxMessages,
      guardPageRequest: _runRead,
      stopWhen: (message) {
        final header = _decodeHeader(tdlibMessageCaption(message));
        if (header == null ||
            header.uploadId != uploadId ||
            header.vaultId != _vaultId) {
          return false;
        }
        if (header.partCount > 0) {
          expectedPartCount ??= header.partCount;
        }
        final ref = _partRefFromMessage(message, uploadId);
        if (ref != null) byNumber.putIfAbsent(ref.partNumber, () => ref);
        final expected = expectedPartCount;
        return expected != null && byNumber.length >= expected;
      },
    );
    return byNumber.values.toList()
      ..sort((a, b) => a.partNumber.compareTo(b.partNumber));
  }

  PartRef? _partRefFromMessage(Map<String, dynamic> message, String uploadId) {
    final header = _decodeHeader(tdlibMessageCaption(message));
    if (header == null || header.uploadId != uploadId) return null;
    if (header.vaultId != _vaultId) return null;
    return _refFromHeaderAndMessage(header, message);
  }

  PartRef? _refFromHeaderAndMessage(
    PartHeader header,
    Map<String, dynamic> message,
  ) {
    if (message['sending_state'] != null) return null;
    final document = tdlibMessageDocument(message);
    final remote = tdlibAsMap(document?['remote']);
    final remoteId = tdlibAsString(remote?['id']);
    final messageId = tdlibAsInt(message['id']);
    if (document == null || remoteId.isEmpty || messageId == 0) return null;
    return PartRef(
      versionId: header.versionId,
      partNumber: header.partNumber,
      chatId: tdlibAsInt(message['chat_id']).toString(),
      messageId: messageId,
      remoteFileId: remoteId,
      remoteUniqueId: tdlibAsString(remote?['unique_id']),
      offset: 0,
      size: header.partSize,
      blockCount: header.blockCount,
    );
  }

  PartHeader? _decodeHeader(String caption) {
    try {
      return decodePartHeader(caption, _metadataKey);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> deletePartRefs(Iterable<PartRef> refs) async {
    final grouped = <int, List<int>>{};
    for (final ref in refs) {
      final chatId = int.tryParse(ref.chatId);
      if (chatId == null || chatId == 0) {
        throw ArgumentError.value(ref.chatId, 'ref.chatId');
      }
      if (ref.messageId <= 0) {
        throw ArgumentError.value(ref.messageId, 'ref.messageId');
      }
      final messageIds = grouped.putIfAbsent(chatId, () => <int>[]);
      if (!messageIds.contains(ref.messageId)) {
        messageIds.add(ref.messageId);
      }
    }
    for (final entry in grouped.entries) {
      final ids = entry.value;
      for (var start = 0;
          start < ids.length;
          start += tdlibMaxDeleteBatchSize) {
        final end = start + tdlibMaxDeleteBatchSize < ids.length
            ? start + tdlibMaxDeleteBatchSize
            : ids.length;
        await _runWrite(
          () => _router.sendRequest({
            '@type': 'deleteMessages',
            'chat_id': entry.key,
            'message_ids': ids.sublist(start, end),
            'revoke': true,
          }),
        );
      }
    }
  }

  int _requireChatId() {
    final chatId = int.tryParse(_vaultChatId ?? '');
    if (chatId == null) {
      throw const GatewayFailure('vault channel is not available');
    }
    return chatId;
  }

  void _deleteQuietly(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // A leftover temp file is harmless; nothing references it.
    }
  }
}

/// Sends one local file as a document, then waits until its remote id is
/// present and the upload has completed. Shared by parts and metadata.
Future<TdlibSentDocument> sendTdlibDocument({
  required UpdateRouter router,
  required int chatId,
  required String path,
  required String caption,
  Duration timeout = const Duration(seconds: 60),
}) async {
  final response = await router.sendRequest({
    '@type': 'sendMessage',
    'chat_id': chatId,
    'input_message_content': {
      '@type': 'inputMessageDocument',
      'document': {
        '@type': 'inputDocument',
        'document': {'@type': 'inputFileLocal', 'path': path},
        'thumbnail': null,
        'disable_content_type_detection': true,
      },
      'caption': {
        '@type': 'formattedText',
        'text': caption,
        'entities': <Object>[],
      },
    },
  });
  final sendingState = tdlibAsMap(response['sending_state']);
  final sendingStateType = sendingState?['@type'];
  if (sendingStateType == 'messageSendingStateFailed') {
    _bestEffortDeletePendingMessage(
      router,
      chatId: chatId,
      messageId: tdlibAsInt(response['id']),
    );
    throw tdlibExceptionForError(extractTdlibError(sendingState!));
  }

  final sent = _parseSentDocument(response);
  if (sendingStateType == 'messageSendingStatePending') {
    var failedMessageId = sent.messageId;
    final Map<String, dynamic> committed;
    try {
      committed = await router.waitForMessageSendOutcome(
        oldMessageId: sent.messageId,
        localFileId: sent.localFileId,
        timeout: timeout,
        onFailedMessageId: (id) {
          if (id != 0) failedMessageId = id;
        },
      );
    } on FloodWaitException {
      _bestEffortDeletePendingMessage(
        router,
        chatId: chatId,
        messageId: failedMessageId,
      );
      rethrow;
    } on GatewayFailure {
      _bestEffortDeletePendingMessage(
        router,
        chatId: chatId,
        messageId: failedMessageId,
      );
      rethrow;
    } on Object {
      _bestEffortDeletePendingMessage(
        router,
        chatId: chatId,
        messageId: failedMessageId,
      );
      throw const GatewayFailure('document upload did not complete');
    }
    final committedSent = _parseSentDocument(committed);
    if (committedSent.remoteId.isNotEmpty &&
        _sentAlreadyComplete(router, committedSent)) {
      return committedSent;
    }
    return _awaitUploadComplete(
      router,
      committedSent,
      timeout,
      chatId: chatId,
    );
  }

  final bufferedOutcome = router.consumeSendOutcome(sent.messageId);
  if (bufferedOutcome != null) {
    final Map<String, dynamic> resolved;
    try {
      resolved = resolveMessageSendOutcome(bufferedOutcome);
    } on Object {
      final eventFailedId =
          tdlibAsInt(tdlibAsMap(bufferedOutcome['message'])?['id']);
      _bestEffortDeletePendingMessage(
        router,
        chatId: chatId,
        messageId: eventFailedId != 0 ? eventFailedId : sent.messageId,
      );
      rethrow;
    }
    final resolvedSent = _parseSentDocument(resolved);
    return _awaitUploadComplete(
      router,
      resolvedSent,
      timeout,
      chatId: chatId,
    );
  }
  return _awaitUploadComplete(router, sent, timeout, chatId: chatId);
}

TdlibSentDocument _parseSentDocument(Map<String, dynamic> response) {
  final file = tdlibMessageDocument(response);
  if (file == null) {
    throw const GatewayFailure('sent message has no document');
  }
  final remote = tdlibAsMap(file['remote']);
  return TdlibSentDocument(
    message: response,
    messageId: tdlibAsInt(response['id']),
    localFileId: tdlibAsInt(file['id']),
    remoteId: tdlibAsString(remote?['id']),
    remoteUniqueId: tdlibAsString(remote?['unique_id']),
    size: tdlibAsInt(file['size']),
  );
}

Future<TdlibSentDocument> _awaitUploadComplete(
  UpdateRouter router,
  TdlibSentDocument sent,
  Duration timeout, {
  required int chatId,
}) async {
  if (sent.localFileId == 0) {
    throw const GatewayFailure('sent document has no local file');
  }
  final cached = router.fileProgressFor(sent.localFileId);
  if (cached != null && _uploadDone(cached)) {
    return _mergeProgress(sent, cached);
  }
  if (_sentAlreadyComplete(router, sent)) return sent;
  final progress = await _waitForUpload(
    router,
    sent.localFileId,
    timeout,
    chatId: chatId,
    messageId: sent.messageId,
  );
  return _mergeProgress(sent, progress);
}

bool _sentAlreadyComplete(UpdateRouter router, TdlibSentDocument sent) {
  final cached = router.fileProgressFor(sent.localFileId);
  if (cached != null && _uploadDone(cached)) return true;
  final remote = tdlibAsMap(tdlibMessageDocument(sent.message)?['remote']);
  return sent.remoteId.isNotEmpty &&
      tdlibAsMap(remote)?['is_uploading_completed'] == true;
}

bool _uploadDone(TdlibFileProgress progress) {
  return progress.remoteId.isNotEmpty && progress.isUploadingCompleted;
}

Future<TdlibFileProgress> _waitForUpload(
  UpdateRouter router,
  int localId,
  Duration timeout, {
  required int chatId,
  required int messageId,
}) async {
  var lastUploaded = router.fileProgressFor(localId)?.uploadedSize ?? 0;
  try {
    while (true) {
      final progress = await router.waitForFileProgress(
        localId,
        (current) =>
            _uploadDone(current) || current.uploadedSize > lastUploaded,
        timeout: timeout,
      );
      if (_uploadDone(progress)) return progress;
      lastUploaded = progress.uploadedSize;
    }
  } on Object {
    _bestEffortDeletePendingMessage(
      router,
      chatId: chatId,
      messageId: messageId,
    );
    throw const GatewayFailure('document upload did not complete');
  }
}

void _bestEffortDeletePendingMessage(
  UpdateRouter router, {
  required int chatId,
  required int messageId,
}) {
  if (chatId == 0 || messageId == 0) return;
  try {
    unawaited(
      router.sendRequest({
        '@type': 'deleteMessages',
        'chat_id': chatId,
        'message_ids': [messageId],
        'revoke': true,
      }).then<void>((_) {}, onError: (Object _, StackTrace __) {}),
    );
  } on Object {
    // Best effort only; the upload failure already decides the outcome.
  }
}

TdlibSentDocument _mergeProgress(
  TdlibSentDocument sent,
  TdlibFileProgress progress,
) {
  return TdlibSentDocument(
    message: sent.message,
    messageId: sent.messageId,
    localFileId: sent.localFileId,
    remoteId: progress.remoteId.isEmpty ? sent.remoteId : progress.remoteId,
    remoteUniqueId: progress.remoteUniqueId.isEmpty
        ? sent.remoteUniqueId
        : progress.remoteUniqueId,
    size: sent.size > 0 ? sent.size : progress.size,
  );
}

class _TdlibDownloadAbortedException implements Exception {
  const _TdlibDownloadAbortedException();
}

class _TdlibDownloadCancelledException implements Exception {
  const _TdlibDownloadCancelledException();
}

/// Coordinates concurrent ranged downloads sharing one TDLib local file id so
/// same-priority requests never thrash `downloadFile` offsets and higher
/// priority playback preempts background thumbnails cleanly.
class TdlibDownloadCoordinator {
  final Map<int, List<_ActiveRangeDownload>> _entriesByLocalId = {};
  int _nextId = 0;
  int _generation = 0;

  int get generation => _generation;

  bool hasActive(int localFileId) {
    final entries = _entriesByLocalId[localFileId];
    return entries != null && entries.isNotEmpty;
  }

  _ActiveRangeDownload _register({
    required int localFileId,
    required int offset,
    required int limit,
    required int downloadLimit,
    required int priority,
  }) {
    final entry = _ActiveRangeDownload(
      id: ++_nextId,
      offset: offset,
      limit: limit,
      downloadLimit: downloadLimit,
      priority: priority,
    );
    _entriesByLocalId.putIfAbsent(localFileId, () => []).add(entry);
    _generation++;
    return entry;
  }

  void _bumpGeneration() {
    _generation++;
  }

  List<_ActiveRangeDownload> _entriesFor(int localFileId) =>
      _entriesByLocalId[localFileId] ?? const <_ActiveRangeDownload>[];

  bool _hasHigherPriorityActive(int localFileId, int priority) {
    final entries = _entriesByLocalId[localFileId];
    if (entries == null) return false;
    for (final entry in entries) {
      if (entry.priority > priority) return true;
    }
    return false;
  }

  _ActiveRangeDownload? _cursorOwner(
    int localFileId,
    int? cursorOffset, {
    _ActiveRangeDownload? exclude,
  }) {
    if (cursorOffset == null) return null;
    final entries = _entriesByLocalId[localFileId];
    if (entries == null) return null;
    _ActiveRangeDownload? best;
    for (final entry in entries) {
      if (identical(entry, exclude)) continue;
      if (entry.offset != cursorOffset) continue;
      if (best == null ||
          entry.priority > best.priority ||
          (entry.priority == best.priority && entry.id < best.id)) {
        best = entry;
      }
    }
    return best;
  }

  _ActiveRangeDownload? _preferredWaiter(int localFileId) {
    final entries = _entriesByLocalId[localFileId];
    if (entries == null || entries.isEmpty) return null;
    _ActiveRangeDownload? best;
    for (final entry in entries) {
      if (best == null ||
          entry.priority > best.priority ||
          (entry.priority == best.priority && entry.id < best.id)) {
        best = entry;
      }
    }
    return best;
  }

  void _wakeOthers(int localFileId, {_ActiveRangeDownload? exclude}) {
    final entries = _entriesByLocalId[localFileId];
    if (entries == null) return;
    for (final entry in entries) {
      if (!identical(entry, exclude)) entry.wake();
    }
  }

  bool _unregister(int localFileId, _ActiveRangeDownload entry) {
    final entries = _entriesByLocalId[localFileId];
    if (entries == null) return true;
    entries.remove(entry);
    _generation++;
    if (entries.isEmpty) {
      _entriesByLocalId.remove(localFileId);
      return true;
    }
    for (final remaining in entries) {
      remaining.wake();
    }
    return false;
  }
}

class _ActiveRangeDownload {
  _ActiveRangeDownload({
    required this.id,
    required this.offset,
    required this.limit,
    required this.downloadLimit,
    required this.priority,
  });

  final int id;
  final int offset;
  final int limit;
  final int downloadLimit;
  final int priority;
  Completer<void>? _waiter;

  Future<void> waitSignal() {
    final existing = _waiter;
    if (existing != null && !existing.isCompleted) return existing.future;
    final created = Completer<void>();
    _waiter = created;
    return created.future;
  }

  void wake() {
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }
}

/// Downloads one range of a local file through [UpdateRouter], waits for the
/// downloaded prefix, reads the part, and verifies the exact byte length.
Future<Uint8List> downloadTdlibRange({
  required UpdateRouter router,
  required int localFileId,
  required int offset,
  required int limit,
  int? expectedSize,
  Duration timeout = const Duration(seconds: 60),
  Duration pollInterval = const Duration(milliseconds: 40),
  int priority = 1,
  int readAheadBytes = 0,
  bool keepWarm = false,
  bool Function()? isCancelled,
  Map<int, int>? activeDownloadsByLocalId,
  TdlibDownloadCoordinator? coordinator,
  Future<Map<String, dynamic>> Function(Map<String, dynamic> request)?
      guardDownloadRequest,
  bool skipFastPath = false,
}) async {
  Future<Map<String, dynamic>> sendDownloadFile(Map<String, dynamic> request) =>
      guardDownloadRequest != null
          ? guardDownloadRequest(request)
          : router.sendRequest(request);
  if (isCancelled?.call() == true) {
    throw const _TdlibDownloadCancelledException();
  }
  final clampedPriority = priority.clamp(1, 32).toInt();
  final effectiveDownloadLimit = _effectiveDownloadLimit(
    offset: offset,
    limit: limit,
    readAheadBytes: readAheadBytes,
    expectedSize: expectedSize,
  );
  final activeCoordinator = coordinator;
  _ActiveRangeDownload? self;
  if (activeCoordinator != null) {
    self = activeCoordinator._register(
      localFileId: localFileId,
      offset: offset,
      limit: limit,
      downloadLimit: effectiveDownloadLimit,
      priority: clampedPriority,
    );
  } else if (activeDownloadsByLocalId != null) {
    activeDownloadsByLocalId[localFileId] =
        (activeDownloadsByLocalId[localFileId] ?? 0) + 1;
  }

  var succeeded = false;
  var cancelled = false;
  var issuedDownload = false;
  var lastIssuedGeneration = -1;
  try {
    Future<void> runSlowPath() async {
      final deferredForHigherPriority = activeCoordinator != null &&
          activeCoordinator._hasHigherPriorityActive(
              localFileId, clampedPriority);
      if (!deferredForHigherPriority) {
        await sendDownloadFile({
          '@type': 'downloadFile',
          'file_id': localFileId,
          'priority': clampedPriority,
          'offset': offset,
          'limit': effectiveDownloadLimit,
          'synchronous': false,
        });
        issuedDownload = true;
        if (activeCoordinator != null) {
          activeCoordinator._bumpGeneration();
          lastIssuedGeneration = activeCoordinator.generation;
          if (clampedPriority > 1) {
            activeCoordinator._wakeOthers(localFileId, exclude: self);
          }
        }
      }
      await _waitForPrefix(
        router,
        localFileId,
        offset,
        limit,
        effectiveDownloadLimit,
        clampedPriority,
        expectedSize,
        timeout,
        pollInterval,
        activeDownloadsByLocalId,
        coordinator: activeCoordinator,
        self: self,
        isCancelled: isCancelled,
        issuedInitially: issuedDownload,
        initialIssuedGeneration: lastIssuedGeneration,
        sendDownloadFile: sendDownloadFile,
      );
    }

    // Fast path: reuse already downloaded cached bytes without issuing a new
    // downloadFile request while still keeping this reader refcounted.
    final cached = router.fileProgressFor(localFileId);
    final needed = _neededPrefix(cached, limit, expectedSize);
    final fastPathHit = !skipFastPath &&
        cached != null &&
        cached.canBeDeleted &&
        (cached.isDownloadingCompleted || keepWarm) &&
        _progressCovers(cached, offset, needed, limit);
    if (!fastPathHit) {
      await runSlowPath();
    }
    if (isCancelled?.call() == true) {
      cancelled = true;
      throw const _TdlibDownloadCancelledException();
    }
    final Uint8List bytes;
    if (fastPathHit) {
      Uint8List? fastBytes;
      try {
        fastBytes = await _readExactPart(
          router,
          localFileId,
          offset,
          limit,
          expectedSize,
        );
      } on GatewayFailure {
        if (isCancelled?.call() == true) {
          cancelled = true;
          throw const _TdlibDownloadCancelledException();
        }
        await runSlowPath();
        if (isCancelled?.call() == true) {
          cancelled = true;
          throw const _TdlibDownloadCancelledException();
        }
      }
      bytes = fastBytes ??
          await _readExactPart(
            router,
            localFileId,
            offset,
            limit,
            expectedSize,
          );
    } else {
      bytes = await _readExactPart(
        router,
        localFileId,
        offset,
        limit,
        expectedSize,
      );
    }
    succeeded = true;
    return bytes;
  } on _TdlibDownloadCancelledException {
    cancelled = true;
    rethrow;
  } finally {
    var isLast = true;
    if (activeCoordinator != null && self != null) {
      isLast = activeCoordinator._unregister(localFileId, self);
    } else if (activeDownloadsByLocalId != null) {
      final remaining = (activeDownloadsByLocalId[localFileId] ?? 1) - 1;
      if (remaining <= 0) {
        activeDownloadsByLocalId.remove(localFileId);
      } else {
        activeDownloadsByLocalId[localFileId] = remaining;
        isLast = false;
      }
    }
    final shouldCancel = isLast && (!keepWarm || !succeeded || cancelled);
    if (shouldCancel) {
      await _cancelIfActive(router, localFileId);
    }
  }
}

int _effectiveDownloadLimit({
  required int offset,
  required int limit,
  required int readAheadBytes,
  required int? expectedSize,
}) {
  if (limit <= 0 || readAheadBytes <= limit) return limit;
  var desired = readAheadBytes;
  if (expectedSize != null && expectedSize > offset) {
    final remaining = expectedSize - offset;
    if (desired > remaining) desired = remaining;
  }
  return desired > limit ? desired : limit;
}

Future<void> _waitForPrefix(
  UpdateRouter router,
  int localId,
  int offset,
  int limit,
  int downloadLimit,
  int priority,
  int? expectedSize,
  Duration timeout,
  Duration pollInterval,
  Map<int, int>? activeDownloadsByLocalId, {
  TdlibDownloadCoordinator? coordinator,
  _ActiveRangeDownload? self,
  bool Function()? isCancelled,
  bool issuedInitially = true,
  int initialIssuedGeneration = -1,
  Future<Map<String, dynamic>> Function(Map<String, dynamic> request)?
      sendDownloadFile,
}) async {
  final issueDownload = sendDownloadFile ?? router.sendRequest;
  final start = DateTime.now();
  final maxTotal =
      timeout < const Duration(seconds: 5) ? timeout * 8 : timeout * 16;
  final hardDeadline = start.add(maxTotal);
  var inactivityDeadline = start.add(timeout);
  var highestPrefix = 0;
  var sawConcurrent = coordinator != null
      ? coordinator._entriesFor(localId).length > 1
      : (activeDownloadsByLocalId?[localId] ?? 1) > 1;
  var issuedDownload = issuedInitially;
  var lastIssuedGeneration = initialIssuedGeneration;
  final initialProgress = router.fileProgressFor(localId);
  var sawDownloadingActive = initialProgress?.isDownloadingActive == true;

  void resetInactivityDeadline() {
    final refreshed = DateTime.now().add(timeout);
    inactivityDeadline =
        refreshed.isBefore(hardDeadline) ? refreshed : hardDeadline;
  }

  void recordProgress(int observed) {
    if (observed > highestPrefix) {
      highestPrefix = observed;
      resetInactivityDeadline();
    }
  }

  int matchingPrefix(TdlibFileProgress? progress) {
    if (progress == null || !progress.canBeDeleted) return 0;
    if (progress.isDownloadingCompleted) {
      return _neededPrefix(progress, limit, expectedSize);
    }
    if (limit > 0 &&
        progress.downloadOffset <= offset &&
        progress.downloadOffset + progress.downloadedPrefixSize > offset) {
      return progress.downloadOffset + progress.downloadedPrefixSize - offset;
    }
    return 0;
  }

  while (true) {
    if (isCancelled?.call() == true) {
      throw const _TdlibDownloadCancelledException();
    }

    final cached = router.fileProgressFor(localId);
    if (cached != null &&
        cached.isDownloadingActive &&
        (cached.downloadOffset == offset || !sawConcurrent)) {
      sawDownloadingActive = true;
    }

    if (coordinator != null && self != null) {
      final activeEntries = coordinator._entriesFor(localId);
      if (activeEntries.length > 1) {
        sawConcurrent = true;
      }
      final neededNow = _neededPrefix(cached, limit, expectedSize);
      final covered = _progressCovers(cached, offset, neededNow, limit);
      if (!covered) {
        final owner = coordinator._cursorOwner(
          localId,
          cached?.downloadOffset,
          exclude: self,
        );
        final higherActive =
            coordinator._hasHigherPriorityActive(localId, priority);
        if (higherActive) {
          resetInactivityDeadline();
        } else if (owner != null && owner.priority >= priority) {
          // Another equal- or higher-priority download owns the active TDLib
          // cursor; wait quietly without displacing it or timing out.
          resetInactivityDeadline();
        } else {
          final winner = coordinator._preferredWaiter(localId);
          final shouldIssue = identical(winner, self) &&
              (!issuedDownload ||
                  lastIssuedGeneration != coordinator.generation) &&
              (cached == null ||
                  !cached.canBeDeleted ||
                  !cached.isDownloadingCompleted &&
                      (cached.downloadOffset != offset || !issuedDownload) ||
                  (owner != null && priority > owner.priority));
          if (shouldIssue) {
            await issueDownload({
              '@type': 'downloadFile',
              'file_id': localId,
              'priority': priority,
              'offset': offset,
              'limit': downloadLimit,
              'synchronous': false,
            });
            issuedDownload = true;
            coordinator._bumpGeneration();
            lastIssuedGeneration = coordinator.generation;
            resetInactivityDeadline();
            final afterIssue = router.fileProgressFor(localId);
            if (afterIssue?.isDownloadingActive == true) {
              sawDownloadingActive = true;
            }
          }
        }
      }
    } else {
      final activeCount = activeDownloadsByLocalId?[localId] ?? 1;
      if (activeCount > 1) {
        sawConcurrent = true;
      } else if (sawConcurrent && !issuedDownload) {
        if (cached != null &&
            !cached.isDownloadingCompleted &&
            cached.downloadOffset != offset) {
          issuedDownload = true;
          await issueDownload({
            '@type': 'downloadFile',
            'file_id': localId,
            'priority': priority,
            'offset': offset,
            'limit': downloadLimit,
            'synchronous': false,
          });
          resetInactivityDeadline();
        }
      } else if (sawConcurrent && lastIssuedGeneration == -1) {
        if (cached != null &&
            !cached.isDownloadingCompleted &&
            cached.downloadOffset != offset) {
          lastIssuedGeneration = 1;
          await issueDownload({
            '@type': 'downloadFile',
            'file_id': localId,
            'priority': priority,
            'offset': offset,
            'limit': downloadLimit,
            'synchronous': false,
          });
          resetInactivityDeadline();
        }
      }
    }

    final check =
        await _checkPrefix(router, localId, offset, limit, expectedSize);
    if (check.ready) return;
    recordProgress(check.observed);

    // Detect TDLib aborting the download (e.g. expired file reference) instead
    // of stalling until the full inactivity timeout.
    final afterCheck = router.fileProgressFor(localId);
    final isCursorOwner = coordinator == null || self == null
        ? !sawConcurrent
        : afterCheck != null &&
            afterCheck.downloadOffset == offset &&
            identical(
              coordinator._cursorOwner(localId, afterCheck.downloadOffset),
              self,
            );
    if (issuedDownload &&
        sawDownloadingActive &&
        isCursorOwner &&
        afterCheck != null &&
        !afterCheck.isDownloadingActive &&
        !afterCheck.isDownloadingCompleted) {
      if (afterCheck.canBeDeleted) {
        final neededAfterStop = _neededPrefix(afterCheck, limit, expectedSize);
        final queried = await _queryPrefixSize(router, localId, offset);
        final latestAfterQuery = router.fileProgressFor(localId);
        if ((latestAfterQuery?.canBeDeleted ?? true) &&
            neededAfterStop > 0 &&
            queried >= neededAfterStop) {
          return;
        }
      }
      throw const _TdlibDownloadAbortedException();
    }

    final effectiveDeadline = inactivityDeadline.isBefore(hardDeadline)
        ? inactivityDeadline
        : hardDeadline;
    final remaining = effectiveDeadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw const GatewayFailure('download prefix timed out');
    }
    final wait = remaining < pollInterval ? remaining : pollInterval;
    final progressFuture = router.awaitFileProgress(
      localId,
      (progress) {
        if (progress.isDownloadingActive &&
            (progress.downloadOffset == offset || !sawConcurrent)) {
          sawDownloadingActive = true;
        }
        final needed = _neededPrefix(progress, limit, expectedSize);
        if (_progressCovers(progress, offset, needed, limit)) return true;
        if (issuedDownload &&
            sawDownloadingActive &&
            !progress.isDownloadingActive &&
            !progress.isDownloadingCompleted &&
            progress.downloadOffset == offset) {
          return true;
        }
        return matchingPrefix(progress) > highestPrefix;
      },
      timeout: wait,
    );
    final updated = self == null
        ? await progressFuture
        : await Future.any<TdlibFileProgress?>([
            progressFuture,
            self.waitSignal().then<TdlibFileProgress?>((_) => null),
          ]);
    if (updated != null) {
      final needed = _neededPrefix(updated, limit, expectedSize);
      if (_progressCovers(updated, offset, needed, limit)) return;
      recordProgress(matchingPrefix(updated));
    }
  }
}

Future<({bool ready, int observed})> _checkPrefix(
  UpdateRouter router,
  int localId,
  int offset,
  int limit,
  int? expectedSize,
) async {
  final progress = router.fileProgressFor(localId);
  if (progress != null && !progress.canBeDeleted) {
    return (ready: false, observed: 0);
  }
  final needed = _neededPrefix(progress, limit, expectedSize);
  if (_progressCovers(progress, offset, needed, limit)) {
    return (ready: true, observed: needed);
  }
  final cachedObserved = progress != null &&
          limit > 0 &&
          progress.downloadOffset <= offset &&
          progress.downloadOffset + progress.downloadedPrefixSize > offset
      ? progress.downloadOffset + progress.downloadedPrefixSize - offset
      : 0;
  final queried = await _queryPrefixSize(router, localId, offset);
  final observed = queried > cachedObserved ? queried : cachedObserved;
  return (ready: queried >= needed && needed > 0, observed: observed);
}

int _neededPrefix(TdlibFileProgress? progress, int limit, int? expectedSize) {
  if (limit > 0) return limit;
  if (expectedSize != null && expectedSize > 0) return expectedSize;
  if (progress == null) return 0;
  return progress.size > 0 ? progress.size : progress.expectedSize;
}

bool _progressCovers(
  TdlibFileProgress? progress,
  int offset,
  int needed,
  int limit,
) {
  if (progress == null || !progress.canBeDeleted) return false;
  if (progress.isDownloadingCompleted) return true;
  if (limit == 0 || needed <= 0) return false;
  return progress.downloadOffset <= offset &&
      progress.downloadOffset + progress.downloadedPrefixSize >=
          offset + needed;
}

Future<int> _queryPrefixSize(
    UpdateRouter router, int localId, int offset) async {
  try {
    final response = await router.sendRequest({
      '@type': 'getFileDownloadedPrefixSize',
      'file_id': localId,
      'offset': offset,
    });
    return tdlibAsInt(response['size']);
  } on FloodWaitException {
    rethrow;
  } on Object {
    return 0;
  }
}

Future<Uint8List> _readExactPart(
  UpdateRouter router,
  int localId,
  int offset,
  int limit,
  int? expectedSize,
) async {
  final count = limit > 0 ? limit : (expectedSize ?? 0);
  if (count == 0) return Uint8List(0);
  if (count <= maxReadFilePartBytes) {
    final response = await router.sendRequest({
      '@type': 'readFilePart',
      'file_id': localId,
      'offset': offset,
      'count': count,
    });
    final bytes = _decodeFilePartData(response['data']);
    if (bytes.length != count) {
      throw GatewayFailure('short read: got ${bytes.length} of $count bytes');
    }
    return bytes;
  }
  final builder = BytesBuilder(copy: false);
  var readSoFar = 0;
  while (readSoFar < count) {
    final remaining = count - readSoFar;
    final chunkSize =
        remaining > maxReadFilePartBytes ? maxReadFilePartBytes : remaining;
    final response = await router.sendRequest({
      '@type': 'readFilePart',
      'file_id': localId,
      'offset': offset + readSoFar,
      'count': chunkSize,
    });
    final chunk = _decodeFilePartData(response['data']);
    if (chunk.length != chunkSize) {
      throw GatewayFailure(
        'short read: got ${chunk.length} of $chunkSize bytes',
      );
    }
    builder.add(chunk);
    readSoFar += chunk.length;
  }
  return builder.takeBytes();
}

Uint8List _decodeFilePartData(Object? data) {
  if (data is TransferableTypedData) {
    return data.materialize().asUint8List();
  }
  if (data is Uint8List) return data;
  if (data is String) return _decodeBase64(data);
  if (data is List) {
    return Uint8List.fromList(
        [for (final item in data) item is int ? item : 0]);
  }
  throw const GatewayFailure('file part has no data');
}

Uint8List _decodeBase64(String data) {
  final padding = (4 - data.length % 4) % 4;
  final normalized = padding == 0 ? data : '$data${'=' * padding}';
  try {
    return base64Decode(normalized);
  } on FormatException {
    throw const GatewayFailure('file part data is not valid base64');
  }
}

Future<void> _cancelIfActive(UpdateRouter router, int localId) async {
  final progress = router.fileProgressFor(localId);
  if (progress == null || !progress.isDownloadingActive) return;
  if (progress.isDownloadingCompleted) return;
  try {
    await router.sendRequest({
      '@type': 'cancelDownloadFile',
      'file_id': localId,
      'only_if_pending': false,
    });
  } on Object {
    // Best effort only; the download outcome is already decided.
  }
}

/// Pages the chat history, newest first, until a short or empty page, the
/// page or message cap is reached, or [stopWhen] accepts a message.
Future<List<Map<String, dynamic>>> fetchTdlibChatHistory({
  required UpdateRouter router,
  required int chatId,
  int pageLimit = 100,
  int maxPages = 50,
  int maxMessages = 2000,
  bool Function(Map<String, dynamic> message)? stopWhen,
  Future<Map<String, dynamic>> Function(
    Future<Map<String, dynamic>> Function() request,
  )? guardPageRequest,
}) async {
  if (pageLimit <= 0) throw ArgumentError.value(pageLimit, 'pageLimit');
  if (maxPages <= 0) throw ArgumentError.value(maxPages, 'maxPages');
  if (maxMessages <= 0) {
    throw ArgumentError.value(maxMessages, 'maxMessages');
  }
  final all = <Map<String, dynamic>>[];
  var fromMessageId = 0;
  for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
    final remaining = maxMessages - all.length;
    if (remaining <= 0) return all;
    final limit = pageLimit < remaining ? pageLimit : remaining;
    Future<Map<String, dynamic>> fetchPage() => router.sendRequest({
          '@type': 'getChatHistory',
          'chat_id': chatId,
          'from_message_id': fromMessageId,
          'offset': 0,
          'limit': limit,
          'only_local': false,
        });
    final response = guardPageRequest != null
        ? await guardPageRequest(fetchPage)
        : await fetchPage();
    final page = _messagePage(response);
    if (page.isEmpty) return all;
    for (final message in page) {
      if (all.length >= maxMessages) return all;
      all.add(message);
      if (stopWhen?.call(message) ?? false) return all;
    }
    if (page.length < limit) return all;
    final lastId = tdlibAsInt(page.last['id']);
    if (lastId == 0 || lastId == fromMessageId) return all;
    fromMessageId = lastId;
  }
  return all;
}

List<Map<String, dynamic>> _messagePage(Map<String, dynamic> response) {
  final raw = response['messages'];
  if (raw is! List) return const <Map<String, dynamic>>[];
  return [
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

/// Caption text of a message, or an empty string when it carries none.
String tdlibMessageCaption(Map<String, dynamic> message) {
  final caption = tdlibAsMap(tdlibAsMap(message['content'])?['caption']);
  return tdlibAsString(caption?['text']);
}

/// File object of a messageDocument message, or null. TDLib 1.8.72 nests
/// it as content.document (Document).document (File).
Map<String, dynamic>? tdlibMessageDocument(Map<String, dynamic> message) {
  final document = tdlibAsMap(tdlibAsMap(message['content'])?['document']);
  return tdlibAsMap(document?['document']);
}

Map<String, dynamic>? tdlibAsMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

int tdlibAsInt(Object? value) => value is int ? value : 0;

int tdlibAsInt64(Object? value) {
  if (value is int) return value;
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

String tdlibAsString(Object? value) => value is String ? value : '';
