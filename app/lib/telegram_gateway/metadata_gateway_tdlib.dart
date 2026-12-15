import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../vault/metadata_sync.dart';
import 'gateway.dart';
import 'part_envelope.dart';
import 'tdlib_gateway.dart';
import 'tdlib_transport.dart';

/// [MetadataGateway] over the vault chat. Metadata messages are documents
/// with no part caption, so part documents in the same chat are separable:
/// their captions start with the part header marker and are skipped here.
class TdlibMetadataGateway implements MetadataGateway, MutableMetadataGateway {
  TdlibMetadataGateway({
    required UpdateRouter router,
    required String vaultChatId,
    required Directory tempDirectory,
    Duration uploadTimeout = const Duration(seconds: 60),
    Duration downloadTimeout = const Duration(seconds: 60),
    Duration pollInterval = const Duration(milliseconds: 100),
  })  : _router = router,
        _vaultChatId = vaultChatId,
        _tempDirectory = tempDirectory,
        _uploadTimeout = uploadTimeout,
        _downloadTimeout = downloadTimeout,
        _pollInterval = pollInterval;

  final UpdateRouter _router;
  final String _vaultChatId;
  final Directory _tempDirectory;
  final Duration _uploadTimeout;
  final Duration _downloadTimeout;
  final Duration _pollInterval;
  final Random _random = Random.secure();

  @override
  Future<void> postMessage(List<int> bytes) async {
    final file = _writeTemp(bytes);
    try {
      await sendTdlibDocument(
        router: _router,
        chatId: _requireChatId(),
        path: file.path,
        caption: '',
        timeout: _uploadTimeout,
      );
    } finally {
      _deleteQuietly(file);
    }
  }

  @override
  Future<List<Uint8List>> loadMessages() async => [
        for (final message in await loadStoredMessages()) message.bytes,
      ];

  @override
  Future<List<StoredMetadataMessage>> loadStoredMessages() async {
    final messages = await fetchTdlibChatHistory(
      router: _router,
      chatId: _requireChatId(),
    );
    final documents = [
      for (final message in messages)
        if (_isMetadataDocument(message)) message,
    ];
    final oldestFirst = documents.reversed.toList();
    return [
      for (final message in oldestFirst)
        StoredMetadataMessage(
          id: '${tdlibAsInt(message['id'])}',
          bytes: await _downloadDocument(message),
        ),
    ];
  }

  @override
  Future<void> deleteMessages(Iterable<String> ids) async {
    final messageIds = [
      for (final id in ids)
        if (int.tryParse(id) case final parsed? when parsed > 0) parsed,
    ];
    if (messageIds.isEmpty) return;
    await _router.sendRequest({
      '@type': 'deleteMessages',
      'chat_id': _requireChatId(),
      'message_ids': messageIds,
      'revoke': true,
    });
  }

  bool _isMetadataDocument(Map<String, dynamic> message) {
    if (tdlibMessageDocument(message) == null) return false;
    return !tdlibMessageCaption(message).startsWith(partHeaderMarker);
  }

  Future<Uint8List> _downloadDocument(Map<String, dynamic> message) async {
    final document = tdlibMessageDocument(message)!;
    final localId = tdlibAsInt(document['id']);
    if (localId == 0) {
      throw const GatewayFailure('metadata document has no local file');
    }
    final size = tdlibAsInt(document['size']);
    return downloadTdlibRange(
      router: _router,
      localFileId: localId,
      offset: 0,
      limit: 0,
      expectedSize: size > 0 ? size : null,
      timeout: _downloadTimeout,
      pollInterval: _pollInterval,
    );
  }

  File _writeTemp(List<int> bytes) {
    final file = File(
      p.join(_tempDirectory.path, 'orbit-meta-${_randomHex()}.bin'),
    );
    try {
      _tempDirectory.createSync(recursive: true);
      file.writeAsBytesSync(bytes, flush: true);
    } on FileSystemException {
      _deleteQuietly(file);
      throw const GatewayFailure('temp metadata write failed');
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

  int _requireChatId() {
    final chatId = int.tryParse(_vaultChatId);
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
