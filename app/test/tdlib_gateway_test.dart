import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:orbit/core_models/models.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/telegram_gateway/metadata_gateway_tdlib.dart';
import 'package:orbit/telegram_gateway/part_envelope.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';
import 'package:orbit/telegram_gateway/tdlib_gateway.dart';
import 'package:orbit/telegram_gateway/tdlib_isolate_transport.dart';
import 'package:orbit/telegram_gateway/tdlib_transport.dart';
import 'package:orbit/transfers/adaptive_scheduler.dart';

const _chatId = 777001;
const _vaultId = '0123456789abcdef0123456789abcdef';
const _uploadId = 'fedcba9876543210fedcba9876543210';
const _otherUploadId = '00112233445566778899aabbccddeeff';

final _key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
final _nonce = Uint8List.fromList(List<int>.generate(24, (i) => i * 3));

typedef _Responder = List<Map<String, dynamic>> Function(
  Map<String, dynamic> request,
);

({int blockSize, int blockCount}) _blockInfo({
  required int partNumber,
  required int partCount,
  required int partSize,
}) =>
    (blockSize: 262144, blockCount: 1);

PartHeader _header({
  required int partNumber,
  String uploadId = _uploadId,
  int partSize = 4,
}) {
  return PartHeader(
    formatVersion: partHeaderFormatVersion,
    vaultId: _vaultId,
    uploadId: uploadId,
    fileId: uploadId,
    versionId: 'version-$uploadId',
    partNumber: partNumber,
    partCount: 3,
    blockSize: 262144,
    partSize: partSize,
    blockCount: 1,
  );
}

String _captionFor(int partNumber, {String uploadId = _uploadId}) {
  return encodePartHeader(
    _header(partNumber: partNumber, uploadId: uploadId),
    _key,
    nonceSource: () => _nonce,
  );
}

Map<String, dynamic> _option(int value) =>
    {'@type': 'optionValueInteger', 'value': value};

Map<String, dynamic> _error(int code, String message) =>
    {'@type': 'error', 'code': code, 'message': message};

Map<String, dynamic> _file({
  required int id,
  String remoteId = 'remote-1',
  String uniqueId = 'unique-1',
  int size = 0,
  int prefix = 0,
  int downloadOffset = 0,
  bool uploadingDone = false,
  bool downloadingDone = false,
  bool downloadingActive = false,
  bool? canBeDeleted,
}) {
  return {
    '@type': 'file',
    'id': id,
    'size': size,
    'expected_size': size,
    'local': {
      '@type': 'localFile',
      'downloaded_size': prefix,
      'download_offset': downloadOffset,
      'downloaded_prefix_size': prefix,
      'is_downloading_completed': downloadingDone,
      'is_downloading_active': downloadingActive,
      if (canBeDeleted != null) 'can_be_deleted': canBeDeleted,
    },
    'remote': {
      '@type': 'remoteFile',
      'id': remoteId,
      'unique_id': uniqueId,
      'is_uploading_completed': uploadingDone,
      'is_downloading_completed': downloadingDone,
    },
  };
}

Map<String, dynamic> _updateFile(Map<String, dynamic> file) =>
    {'@type': 'updateFile', 'file': file};

Map<String, dynamic> _documentMessage({
  required int id,
  required int localId,
  required String caption,
  String remoteId = 'remote-1',
  String uniqueId = 'unique-1',
  int size = 4,
  bool uploadingDone = true,
  String fileName = 'part.bin',
}) {
  final file = _file(
    id: localId,
    remoteId: remoteId,
    uniqueId: uniqueId,
    size: size,
    uploadingDone: uploadingDone,
  );
  final document = <String, dynamic>{
    '@type': 'document',
    'file_name': fileName,
    'mime_type': 'application/octet-stream',
    'document': file,
  };
  return {
    '@type': 'message',
    'id': id,
    'chat_id': _chatId,
    'content': {
      '@type': 'messageDocument',
      'document': document,
      'caption': {
        '@type': 'formattedText',
        'text': caption,
        'entities': <Object>[],
      },
    },
  };
}

Map<String, dynamic> _filePart(List<int> bytes) =>
    {'@type': 'filePart', 'data': base64Encode(bytes)};

Map<String, dynamic> _channelChat({
  required int id,
  required String title,
  bool isChannel = true,
}) {
  return {
    '@type': 'chat',
    'id': id,
    'title': title,
    'type': {
      '@type': 'chatTypeSupergroup',
      'is_channel': isChannel,
    },
    'positions': [
      {
        '@type': 'chatPosition',
        'list': {'@type': 'chatListMain'},
        'order': 100,
      },
    ],
  };
}

PartRef _partRef({required String chatId, required int messageId}) {
  return PartRef(
    versionId: 'version-$_uploadId',
    partNumber: 1,
    chatId: chatId,
    messageId: messageId,
    remoteFileId: 'remote-$messageId',
    remoteUniqueId: 'unique-$messageId',
    offset: 0,
    size: 4,
    blockCount: 1,
  );
}

String _requestCaption(Map<String, dynamic> request) {
  final content = request['input_message_content'] as Map<String, dynamic>;
  final caption = content['caption'] as Map<String, dynamic>;
  return caption['text'] as String;
}

String _requestPath(Map<String, dynamic> request) {
  final content = request['input_message_content'] as Map<String, dynamic>;
  final document = content['document'] as Map<String, dynamic>;
  final file = document['document'] as Map<String, dynamic>;
  return file['path'] as String;
}

/// Scripted transport. Records every request and delivers the responder's
/// decoded objects to the bound router, echoing `@extra` on responses.
class _FakeTransport implements TdlibTransport {
  _FakeTransport({this.responder});

  _Responder? responder;
  UpdateRouter? router;
  final List<Map<String, dynamic>> sent = [];
  bool closed = false;

  bool get isAvailable => !closed;

  List<Map<String, dynamic>> requestsOfType(String type) => [
        for (final request in sent)
          if (request['@type'] == type) request,
      ];

  @override
  void send(String request) {
    final decoded = jsonDecode(request) as Map<String, dynamic>;
    sent.add(decoded);
    for (final output in responder?.call(decoded) ?? const []) {
      _deliver(decoded, output);
    }
  }

  void _deliver(Map<String, dynamic> request, Map<String, dynamic> output) {
    if (router == null) return;
    final copy = Map<String, dynamic>.from(output);
    final type = copy['@type'];
    final isUpdate = type is String && type.startsWith('update');
    if (!isUpdate && copy['@extra'] == null) {
      copy['@extra'] = request['@extra'];
    }
    router!.handleDecoded(copy);
  }

  @override
  String? receive({double timeoutSeconds = 1.0}) => null;

  @override
  String? execute(String request) => null;

  @override
  void close() => closed = true;
}

class _Harness {
  _Harness(this.transport, this.router, this.gateway, this.tempDir);

  factory _Harness.make(
    _Responder responder, {
    String? vaultChatId = '$_chatId',
    String channelTitle = orbitVaultChannelTitle,
    Duration downloadTimeout = const Duration(seconds: 5),
    Duration? requestTimeout,
  }) {
    final transport = _FakeTransport(responder: responder);
    final router = UpdateRouter(
      const Stream<Map<String, dynamic>>.empty(),
      sender: (request) => transport.send(jsonEncode(request)),
      requestTimeout: requestTimeout ?? const Duration(seconds: 30),
    );
    transport.router = router;
    final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-test-');
    final gateway = TdlibGateway(
      router: router,
      vaultId: _vaultId,
      metadataKey: _key,
      tempDirectory: tempDir,
      blockInfoFor: _blockInfo,
      channelTitle: channelTitle,
      vaultChatId: vaultChatId,
      nonceSource: () => _nonce,
      downloadTimeout: downloadTimeout,
      pollInterval: const Duration(milliseconds: 10),
    );
    return _Harness(transport, router, gateway, tempDir);
  }

  final _FakeTransport transport;
  final UpdateRouter router;
  final TdlibGateway gateway;
  final Directory tempDir;

  Future<void> dispose() async {
    await router.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  }
}

void main() {
  group('UpdateRouter', () {
    test('completes out of order responses and ignores unknowns', () async {
      final sentRequests = <Map<String, Object?>>[];
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: sentRequests.add,
      );
      addTearDown(router.close);
      final updates = <Map<String, dynamic>>[];
      final subscription = router.updates.listen(updates.add);
      addTearDown(subscription.cancel);

      final first = router.sendRequest({'@type': 'getOption', 'name': 'a'});
      final second = router.sendRequest({'@type': 'getOption', 'name': 'b'});
      final firstExtra = sentRequests[0]['@extra'];
      final secondExtra = sentRequests[1]['@extra'];

      router.handleDecoded({
        '@type': 'optionValueInteger',
        'value': 2,
        '@extra': secondExtra,
      });
      expect(await second, containsPair('value', 2));

      router.handleDecoded({
        '@type': 'updateNewMessage',
        'message': {'id': 1},
      });
      router.handleDecoded({
        '@type': 'optionValueInteger',
        'value': 99,
        '@extra': 'orbit-404',
      });
      router.handleDecoded({
        '@type': 'optionValueInteger',
        'value': 1,
        '@extra': firstExtra,
      });
      expect(await first, containsPair('value', 1));

      await pumpEventQueue();
      expect(updates, hasLength(2));
      expect(updates.first['@type'], 'updateNewMessage');
    });

    test('caps flood wait seconds at one day', () async {
      final sentRequests = <Map<String, Object?>>[];
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: sentRequests.add,
      );
      addTearDown(router.close);

      final pending = router.sendRequest({'@type': 'getOption'});
      final assertion = expectLater(
        pending,
        throwsA(
          isA<FloodWaitException>().having(
            (error) => error.waitSeconds,
            'waitSeconds',
            86400,
          ),
        ),
      );
      router.handleDecoded({
        '@type': 'error',
        'code': 420,
        'message': 'FLOOD_PREMIUM_WAIT_9999999',
        '@extra': sentRequests.single['@extra'],
      });
      await assertion;
    });
  });

  group('TdlibGateway', () {
    test('createVaultChannel sends neutral fields and stores the chat id',
        () async {
      final harness = _Harness.make(
        (request) => request['@type'] == 'createNewSupergroupChat'
            ? [
                {'@type': 'chat', 'id': _chatId, 'title': 'Orbit Vault'},
              ]
            : const [],
        vaultChatId: null,
      );
      addTearDown(harness.dispose);

      final chatId = await harness.gateway.createVaultChannel();

      expect(chatId, '$_chatId');
      final request = harness.transport.sent.single;
      expect(request['@type'], 'createNewSupergroupChat');
      expect(request['title'], 'Orbit Vault');
      expect(request['description'], 'Encrypted vault storage');
      expect(request['is_channel'], isTrue);
      expect(request['is_forum'], isFalse);
      expect(request['message_auto_delete_time'], 0);
      expect(request['for_import'], isFalse);
      expect(request.containsKey('username'), isFalse);
      final location = request['location'] as Map<String, dynamic>;
      expect(location['@type'], 'chatLocation');
    });

    test('createVaultChannel uses custom channel title for a private channel',
        () async {
      final harness = _Harness.make(
        (request) => request['@type'] == 'createNewSupergroupChat'
            ? [
                {'@type': 'chat', 'id': _chatId, 'title': 'Orbit Parity'},
              ]
            : const [],
        vaultChatId: null,
        channelTitle: 'Orbit Parity',
      );
      addTearDown(harness.dispose);

      final chatId = await harness.gateway.createVaultChannel();

      expect(chatId, '$_chatId');
      final request = harness.transport.sent.single;
      expect(request['title'], 'Orbit Parity');
      expect(request['is_channel'], isTrue);
      expect(request.containsKey('username'), isFalse);
    });

    test('custom channel title filters channel candidates', () async {
      final chats = {
        1001: _channelChat(id: 1001, title: 'Orbit Parity'),
        1002: _channelChat(id: 1002, title: 'Orbit Vault'),
        1003: _channelChat(id: 1003, title: 'Orbit Parity', isChannel: false),
      };
      final harness = _Harness.make(
        (request) {
          switch (request['@type']) {
            case 'getChats':
              return [
                {
                  '@type': 'chats',
                  'chat_ids': [1001, 1002, 1003],
                },
              ];
            case 'getChat':
              return [chats[request['chat_id']]!];
            case 'searchChats':
            case 'searchChatsOnServer':
              return [
                {
                  '@type': 'chats',
                  'chat_ids': [1002, 1001],
                },
              ];
            default:
              return const [];
          }
        },
        channelTitle: 'Orbit Parity',
      );
      addTearDown(harness.dispose);

      final listed = await harness.gateway.listVaultChannelCandidates();
      expect(listed, ['1001']);

      final found = await harness.gateway.findVaultChannelCandidates();
      expect(found, ['1001']);
      final searches = harness.transport.requestsOfType('searchChats').single;
      expect(searches['query'], 'Orbit Parity');
    });

    test('deletePartRefs groups refs by chat and revokes messages', () async {
      final harness = _Harness.make((request) {
        if (request['@type'] == 'deleteMessages') {
          return [
            {'@type': 'ok'}
          ];
        }
        return const [];
      });
      addTearDown(harness.dispose);

      await harness.gateway.deletePartRefs([
        _partRef(chatId: '10', messageId: 5),
        _partRef(chatId: '10', messageId: 3),
        _partRef(chatId: '20', messageId: 7),
        _partRef(chatId: '10', messageId: 5),
      ]);

      final requests = harness.transport.requestsOfType('deleteMessages');
      expect(requests, hasLength(2));
      expect(requests[0]['chat_id'], 10);
      expect(requests[0]['message_ids'], [5, 3]);
      expect(requests[0]['revoke'], isTrue);
      expect(requests[1]['chat_id'], 20);
      expect(requests[1]['message_ids'], [7]);
      expect(requests[1]['revoke'], isTrue);

      await harness.gateway.deletePartRefs(const []);
      expect(harness.transport.requestsOfType('deleteMessages'), hasLength(2));
    });

    test('deletePartRefs rejects malformed refs before sending', () async {
      final harness = _Harness.make((_) => const []);
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.deletePartRefs([
          _partRef(chatId: 'not-a-chat', messageId: 1),
        ]),
        throwsArgumentError,
      );
      await expectLater(
        harness.gateway.deletePartRefs([
          _partRef(chatId: '10', messageId: 0),
        ]),
        throwsArgumentError,
      );
      expect(harness.transport.requestsOfType('deleteMessages'), isEmpty);
    });

    test('sendPart captions, uploads, and deletes the temp file', () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(1024)];
          case 'sendMessage':
            return [
              _documentMessage(
                id: 9001,
                localId: 41,
                caption: _requestCaption(request),
                remoteId: '',
                uniqueId: '',
                uploadingDone: false,
              ),
              _updateFile(_file(id: 41, uploadingDone: true)),
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      final ref = await harness.gateway.sendPart(_uploadId, 2, 3, [1, 2, 3, 4]);

      expect(ref.versionId, 'version-$_uploadId');
      expect(ref.partNumber, 2);
      expect(ref.chatId, '$_chatId');
      expect(ref.messageId, 9001);
      expect(ref.remoteFileId, 'remote-1');
      expect(ref.remoteUniqueId, 'unique-1');
      expect(ref.size, 4);
      expect(ref.blockCount, 1);

      final request = harness.transport.requestsOfType('sendMessage').single;
      expect(request['chat_id'], _chatId);
      final content = request['input_message_content'] as Map<String, dynamic>;
      expect(content['@type'], 'inputMessageDocument');
      final document = content['document'] as Map<String, dynamic>;
      expect(document['@type'], 'inputDocument');
      final file = document['document'] as Map<String, dynamic>;
      expect(file['@type'], 'inputFileLocal');
      final path = file['path'] as String;
      expect(path, startsWith(harness.tempDir.path));
      expect(p.basename(path), startsWith('orbit-part-'));
      expect(p.basename(path), endsWith('.bin'));
      expect(harness.tempDir.listSync(), isEmpty);

      final caption = _requestCaption(request);
      expect(caption, startsWith('o1:'));
      final header = decodePartHeader(caption, _key)!;
      expect(header.vaultId, _vaultId);
      expect(header.uploadId, _uploadId);
      expect(header.fileId, _uploadId);
      expect(header.versionId, 'version-$_uploadId');
      expect(header.partNumber, 2);
      expect(header.partCount, 3);
    });

    test('flood error becomes FloodWaitException with parsed seconds',
        () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(1024)];
          case 'sendMessage':
            return [_error(420, 'FLOOD_WAIT_7')];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.sendPart(_uploadId, 1, 1, [1]),
        throwsA(
          isA<FloodWaitException>().having(
            (error) => error.waitSeconds,
            'waitSeconds',
            7,
          ),
        ),
      );
      expect(harness.tempDir.listSync(), isEmpty);
    });

    test('other errors become GatewayFailure without the temp path', () async {
      String? sentPath;
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(1024)];
          case 'sendMessage':
            sentPath = _requestPath(request);
            return [_error(500, 'could not open $sentPath backend exploded')];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      Object? caught;
      try {
        await harness.gateway.sendPart(_uploadId, 1, 1, [1]);
      } on Object catch (error) {
        caught = error;
      }

      expect(caught, isA<GatewayFailure>());
      final message = (caught! as GatewayFailure).message;
      expect(message, contains('500'));
      expect(message, contains('backend exploded'));
      expect(message, contains('<path>'));
      expect(message, isNot(contains(sentPath)));
      expect(message, isNot(contains(harness.tempDir.path)));
      expect(harness.tempDir.listSync(), isEmpty);
    });

    test('caption over the limit throws before sending', () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(10)];
          case 'sendMessage':
            return [
              _documentMessage(
                id: 1,
                localId: 1,
                caption: _requestCaption(request),
              ),
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.sendPart(_uploadId, 1, 1, [1]),
        throwsA(isA<GatewayFailure>()),
      );
      expect(harness.transport.requestsOfType('sendMessage'), isEmpty);
      expect(harness.tempDir.listSync(), isEmpty);
    });

    test('captionLengthMax falls back to 1024 on failure', () async {
      final harness = _Harness.make(
        (request) => request['@type'] == 'getOption'
            ? [_error(404, 'unknown option')]
            : const [],
      );
      addTearDown(harness.dispose);

      expect(await harness.gateway.captionLengthMax(), 1024);
    });

    test('downloadRange resolves, waits for prefix, and reads exact bytes',
        () async {
      final stored = [1, 2, 3, 4, 5];
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [
              _file(
                  id: 77, remoteId: 'remote-9', uniqueId: 'unique-9', size: 5),
            ];
          case 'downloadFile':
            return [
              _file(id: 77, size: 5, downloadingActive: true),
              _updateFile(
                  _file(id: 77, size: 5, prefix: 3, downloadingActive: true)),
            ];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 3},
            ];
          case 'readFilePart':
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            return [_filePart(stored.sublist(offset, offset + count))];
          case 'cancelDownloadFile':
            return [_file(id: 77, size: 5, prefix: 3, downloadingDone: true)];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      final bytes = await harness.gateway.downloadRange('remote-9', 2, 3);

      expect(bytes, [3, 4, 5]);
      final download = harness.transport.requestsOfType('downloadFile').single;
      expect(download['file_id'], 77);
      expect(download['offset'], 2);
      expect(download['limit'], 3);
      expect(download['priority'], 1);
      expect(download['synchronous'], isFalse);
      final read = harness.transport.requestsOfType('readFilePart').single;
      expect(read['offset'], 2);
      expect(read['count'], 3);
      final cancel =
          harness.transport.requestsOfType('cancelDownloadFile').single;
      expect(cancel['only_if_pending'], isFalse);
      expect(cancel.containsKey('only_active'), isFalse);
    });

    test('downloadRange short read fails after a ready prefix', () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 77, remoteId: 'remote-9', size: 5)];
          case 'downloadFile':
            return [
              _file(id: 77, size: 5),
              _updateFile(_file(id: 77, size: 5, prefix: 3)),
            ];
          case 'readFilePart':
            return [
              _filePart([9, 9])
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.downloadRange('remote-9', 0, 3),
        throwsA(
          isA<GatewayFailure>().having(
            (error) => error.message,
            'message',
            contains('short read'),
          ),
        ),
      );
    });

    test('downloadRange prefix timeout fails and cancels', () async {
      final harness = _Harness.make(
        (request) {
          switch (request['@type']) {
            case 'getRemoteFile':
              return [_file(id: 77, remoteId: 'remote-9', size: 5)];
            case 'downloadFile':
              return [_file(id: 77, size: 5, downloadingActive: true)];
            case 'getFileDownloadedPrefixSize':
              return [
                {'@type': 'fileDownloadedPrefixSize', 'size': 0},
              ];
            case 'cancelDownloadFile':
              return [_file(id: 77, size: 5)];
            default:
              return const [];
          }
        },
        downloadTimeout: const Duration(milliseconds: 120),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.downloadRange('remote-9', 0, 3),
        throwsA(
          isA<GatewayFailure>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
      expect(
          harness.transport.requestsOfType('cancelDownloadFile'), hasLength(1));
    });

    test('downloadRange ignores cached prefix from a different download offset',
        () async {
      final harness = _Harness.make(
        (request) {
          switch (request['@type']) {
            case 'getRemoteFile':
              return [_file(id: 77, remoteId: 'remote-9', size: 10)];
            case 'downloadFile':
              return [
                _file(
                  id: 77,
                  size: 10,
                  prefix: 4,
                  downloadOffset: 0,
                  downloadingActive: true,
                ),
              ];
            case 'getFileDownloadedPrefixSize':
              return [
                {'@type': 'fileDownloadedPrefixSize', 'size': 0},
              ];
            case 'cancelDownloadFile':
              return [
                {'@type': 'ok'}
              ];
            default:
              return const [];
          }
        },
        downloadTimeout: const Duration(milliseconds: 120),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.downloadRange('remote-9', 6, 4),
        throwsA(
          isA<GatewayFailure>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
    });

    test('downloadRange treats a fully downloaded file as ready at any offset',
        () async {
      final stored = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [
              _file(
                id: 77,
                remoteId: 'remote-9',
                size: 10,
                prefix: 0,
                downloadingDone: true,
              ),
            ];
          case 'downloadFile':
            return [
              _file(
                id: 77,
                size: 10,
                prefix: 0,
                downloadOffset: 6,
                downloadingDone: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 0},
            ];
          case 'readFilePart':
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            return [_filePart(stored.sublist(offset, offset + count))];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      final bytes = await harness.gateway.downloadRange('remote-9', 6, 4);
      expect(bytes, [6, 7, 8, 9]);
    });

    test('downloadRange requests getRemoteFile with a null file type',
        () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 77, remoteId: 'remote-9', size: 5)];
          case 'downloadFile':
            return [_file(id: 77, size: 5)];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 5},
            ];
          case 'readFilePart':
            return [
              _filePart([1, 2, 3, 4, 5])
            ];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'}
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      await harness.gateway.downloadRange('remote-9', 0, 5);
      final request = harness.transport.requestsOfType('getRemoteFile').single;
      expect(request.containsKey('file_type'), isTrue);
      expect(request['file_type'], isNull);
    });

    test('listPartRefs pages twice, skips foreign captions, and sorts',
        () async {
      final page1 = <Map<String, dynamic>>[
        for (var id = 200; id >= 101; id--) _historyEntry(id),
      ];
      final page2 = [
        _documentMessage(
          id: 100,
          localId: 9100,
          caption: _captionFor(3),
          remoteId: 'remote-part-3',
          uniqueId: 'unique-part-3',
        ),
        _documentMessage(
          id: 99,
          localId: 9099,
          caption: 'plain foreign caption',
          remoteId: 'remote-foreign',
          uniqueId: 'unique-foreign',
        ),
      ];
      final harness = _Harness.make((request) {
        if (request['@type'] != 'getChatHistory') return const [];
        final from = request['from_message_id'] as int;
        if (from == 0) {
          return [
            {'@type': 'messages', 'messages': page1},
          ];
        }
        if (from == 101) {
          return [
            {'@type': 'messages', 'messages': page2},
          ];
        }
        return const [];
      });
      addTearDown(harness.dispose);

      final refs = await harness.gateway.listPartRefs(_uploadId);

      expect(refs.map((ref) => ref.partNumber), [1, 2, 3]);
      expect(refs.map((ref) => ref.remoteFileId),
          ['remote-150', 'remote-199', 'remote-part-3']);
      expect(refs.map((ref) => ref.messageId), [150, 199, 100]);
      final history = harness.transport.requestsOfType('getChatHistory');
      expect(history, hasLength(2));
      expect(history[0]['from_message_id'], 0);
      expect(history[0]['limit'], 100);
      expect(history[0]['only_local'], isFalse);
      expect(history[1]['from_message_id'], 101);
    });

    test('listPartRefs stops after finding every part of the upload', () async {
      final messages = [
        _documentMessage(
          id: 300,
          localId: 9300,
          caption: _captionFor(1),
          remoteId: 'remote-part-1',
        ),
        _documentMessage(
          id: 299,
          localId: 9299,
          caption: _captionFor(2),
          remoteId: 'remote-part-2',
        ),
        _documentMessage(
          id: 298,
          localId: 9298,
          caption: _captionFor(3),
          remoteId: 'remote-part-3',
        ),
        for (var id = 297; id >= 200; id--) _historyEntry(id),
      ];
      final harness = _Harness.make((request) {
        if (request['@type'] != 'getChatHistory') return const [];
        if (request['from_message_id'] as int != 0) return const [];
        return [
          {'@type': 'messages', 'messages': messages},
        ];
      });
      addTearDown(harness.dispose);

      final refs = await harness.gateway.listPartRefs(_uploadId);

      expect(refs.map((ref) => ref.partNumber), [1, 2, 3]);
      expect(harness.transport.requestsOfType('getChatHistory'), hasLength(1));
    });

    test('downloadRange getRemoteFile timeout fails without hanging', () async {
      final harness = _Harness.make(
        (_) => const [],
        requestTimeout: const Duration(milliseconds: 30),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.downloadRange('remote-missing', 0, 3),
        throwsA(
          isA<GatewayFailure>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
    });

    test('downloadRange wait survives a lost prefix-size response', () async {
      final harness = _Harness.make(
        (request) {
          switch (request['@type']) {
            case 'getRemoteFile':
              return [_file(id: 77, remoteId: 'remote-9', size: 5)];
            case 'downloadFile':
              return [_file(id: 77, size: 5, downloadingActive: true)];
            case 'cancelDownloadFile':
              return [_file(id: 77, size: 5)];
            default:
              return const [];
          }
        },
        requestTimeout: const Duration(milliseconds: 20),
        downloadTimeout: const Duration(milliseconds: 100),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.downloadRange('remote-9', 0, 3),
        throwsA(
          isA<GatewayFailure>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
      expect(
        harness.transport.requestsOfType('cancelDownloadFile'),
        hasLength(1),
      );
    });
  });

  test('fetchTdlibChatHistory caps pages and messages', () async {
    final transport = _FakeTransport(responder: (request) {
      final from = request['from_message_id'] as int;
      final limit = request['limit'] as int;
      final start = from == 0 ? 1000 : from - 1;
      return [
        {
          '@type': 'messages',
          'messages': [
            for (var i = 0; i < limit; i++) _historyEntry(start - i),
          ],
        },
      ];
    });
    final router = UpdateRouter(
      const Stream<Map<String, dynamic>>.empty(),
      sender: (request) => transport.send(jsonEncode(request)),
    );
    transport.router = router;
    addTearDown(router.close);

    final messages = await fetchTdlibChatHistory(
      router: router,
      chatId: _chatId,
      pageLimit: 100,
      maxPages: 2,
      maxMessages: 150,
    );

    expect(messages, hasLength(150));
    final requests = transport.requestsOfType('getChatHistory');
    expect(requests, hasLength(2));
    expect(requests.map((request) => request['limit']), [100, 50]);
  });

  group('TdlibMetadataGateway', () {
    test('metadata round trip returns messages in posted order', () async {
      final stored = <Uint8List>[];
      final localIds = <int>[];
      final deleteRequests = <Map<String, dynamic>>[];
      final postedCaptions = <String>[];
      var nextLocalId = 500;
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'deleteMessages':
            deleteRequests.add(request);
            return [
              {'@type': 'ok'},
            ];
          case 'sendMessage':
            final path = _requestPath(request);
            final bytes = Uint8List.fromList(File(path).readAsBytesSync());
            postedCaptions.add(_requestCaption(request));
            stored.add(bytes);
            final localId = ++nextLocalId;
            localIds.add(localId);
            return [
              _documentMessage(
                id: 6000 + stored.length,
                localId: localId,
                caption: _requestCaption(request),
                fileName: p.basename(path),
                remoteId: 'meta-remote-${stored.length}',
                size: bytes.length,
              ),
            ];
          case 'getChatHistory':
            final from = request['from_message_id'] as int;
            if (from != 0) return const [];
            return [
              {
                '@type': 'messages',
                'messages': _metadataHistory(stored, localIds),
              },
            ];
          case 'downloadFile':
            final localId = request['file_id'] as int;
            final index = localIds.indexOf(localId);
            final bytes = stored[index];
            return [
              _file(
                id: localId,
                size: bytes.length,
                prefix: bytes.length,
                downloadingDone: true,
              ),
            ];
          case 'readFilePart':
            final localId = request['file_id'] as int;
            final bytes = stored[localIds.indexOf(localId)];
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            return [_filePart(bytes.sublist(offset, offset + count))];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);
      final metadata = TdlibMetadataGateway(
        router: harness.router,
        vaultChatId: '$_chatId',
        tempDirectory: harness.tempDir,
        pollInterval: const Duration(milliseconds: 10),
      );

      await metadata.postMessage([1, 2, 3]);
      await metadata.postMessage([9, 8]);
      expect(postedCaptions, [orbitMetadataCaption, orbitMetadataCaption]);
      expect(harness.tempDir.listSync(), isEmpty);

      final loaded = await metadata.loadMessages();

      expect(loaded, [
        [1, 2, 3],
        [9, 8],
      ]);

      final refs = await metadata.loadStoredMessages();
      expect(refs.map((message) => message.id), ['6001', '6002']);
      await metadata.deleteMessages(['6001', '6002']);
      expect(deleteRequests, hasLength(1));
      expect(deleteRequests.single['chat_id'], _chatId);
      expect(deleteRequests.single['message_ids'], [6001, 6002]);
      expect(deleteRequests.single['revoke'], isTrue);
    });

    test('loadStoredMessages skips unrelated and oversized documents',
        () async {
      final downloads = <int>[];
      final files = <int, List<int>>{
        11: [1, 2, 3, 4],
        10: [5, 6],
        12: [7, 8, 9, 10, 11],
      };
      final history = [
        _documentMessage(
          id: 706,
          localId: 15,
          caption: '',
          fileName: 'notes.pdf',
          size: 1,
        ),
        _documentMessage(
          id: 705,
          localId: 14,
          caption: 'o1:garbage',
          fileName: 'orbit-part-x.bin',
          size: 1,
        ),
        _documentMessage(
          id: 704,
          localId: 13,
          caption: 'forwarded file',
          fileName: 'orbit-meta-other.bin',
          size: 1,
        ),
        _documentMessage(
          id: 703,
          localId: 12,
          caption: orbitMetadataCaption,
          fileName: 'orbit-meta-big.bin',
          size: 5,
        ),
        _documentMessage(
          id: 702,
          localId: 10,
          caption: '',
          fileName: 'orbit-meta-legacy.bin',
          size: 2,
        ),
        _documentMessage(
          id: 701,
          localId: 11,
          caption: orbitMetadataCaption,
          fileName: 'metadata.bin',
          size: 4,
        ),
      ];
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getChatHistory':
            if (request['from_message_id'] as int != 0) return const [];
            return [
              {'@type': 'messages', 'messages': history},
            ];
          case 'downloadFile':
            final localId = request['file_id'] as int;
            downloads.add(localId);
            final bytes = files[localId]!;
            return [
              _file(
                id: localId,
                size: bytes.length,
                prefix: bytes.length,
                downloadingDone: true,
              ),
            ];
          case 'readFilePart':
            final localId = request['file_id'] as int;
            final bytes = files[localId]!;
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            return [_filePart(bytes.sublist(offset, offset + count))];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);
      final metadata = TdlibMetadataGateway(
        router: harness.router,
        vaultChatId: '$_chatId',
        tempDirectory: harness.tempDir,
        maxDocumentBytes: 4,
        pollInterval: const Duration(milliseconds: 10),
      );

      final loaded = await metadata.loadMessages();

      expect(loaded, [
        [1, 2, 3, 4],
        [5, 6],
      ]);
      expect(downloads, [11, 10]);
    });

    test('loadStoredMessages caps document count and aggregate bytes',
        () async {
      final downloads = <int>[];
      final files = <int, List<int>>{
        21: [1, 2, 3, 4],
        20: [5, 6, 7, 8],
        19: [9, 10, 11, 12],
      };
      final history = [
        for (var i = 0; i < 3; i++)
          _documentMessage(
            id: 720 - i,
            localId: 21 - i,
            caption: orbitMetadataCaption,
            fileName: 'orbit-meta-$i.bin',
            size: 4,
          ),
      ];
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getChatHistory':
            if (request['from_message_id'] as int != 0) return const [];
            return [
              {'@type': 'messages', 'messages': history},
            ];
          case 'downloadFile':
            final localId = request['file_id'] as int;
            downloads.add(localId);
            final bytes = files[localId]!;
            return [
              _file(
                id: localId,
                size: bytes.length,
                prefix: bytes.length,
                downloadingDone: true,
              ),
            ];
          case 'readFilePart':
            final localId = request['file_id'] as int;
            final bytes = files[localId]!;
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            return [_filePart(bytes.sublist(offset, offset + count))];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);
      final metadata = TdlibMetadataGateway(
        router: harness.router,
        vaultChatId: '$_chatId',
        tempDirectory: harness.tempDir,
        maxDocumentCount: 2,
        maxTotalBytes: 6,
        pollInterval: const Duration(milliseconds: 10),
      );

      final loaded = await metadata.loadStoredMessages();

      expect(loaded.map((message) => message.id), ['720']);
      expect(loaded.single.bytes, [1, 2, 3, 4]);
      expect(downloads, [21]);
    });

    test('deleteMessages times out on a lost response', () async {
      final harness = _Harness.make(
        (_) => const [],
        requestTimeout: const Duration(milliseconds: 30),
      );
      addTearDown(harness.dispose);
      final metadata = TdlibMetadataGateway(
        router: harness.router,
        vaultChatId: '$_chatId',
        tempDirectory: harness.tempDir,
      );

      await expectLater(
        metadata.deleteMessages(['6001']),
        throwsA(
          isA<GatewayFailure>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
    });

    test('deleteMessages batches requests at 100 ids', () async {
      final batches = <List<int>>[];
      final harness = _Harness.make((request) {
        if (request['@type'] == 'deleteMessages') {
          batches.add(List<int>.from(request['message_ids'] as List));
          return [
            {'@type': 'ok'},
          ];
        }
        return const [];
      });
      addTearDown(harness.dispose);
      final metadata = TdlibMetadataGateway(
        router: harness.router,
        vaultChatId: '$_chatId',
        tempDirectory: harness.tempDir,
      );

      await metadata.deleteMessages([for (var i = 1; i <= 250; i++) '$i']);
      expect(batches.map((b) => b.length).toList(), [100, 100, 50]);
    });
  });

  group('TdlibGateway reliability guards', () {
    test('deletePartRefs batches requests at 100 message ids', () async {
      final batches = <List<int>>[];
      final harness = _Harness.make((request) {
        if (request['@type'] == 'deleteMessages') {
          batches.add(List<int>.from(request['message_ids'] as List));
          return [
            {'@type': 'ok'},
          ];
        }
        return const [];
      });
      addTearDown(harness.dispose);

      await harness.gateway.deletePartRefs([
        for (var i = 1; i <= 250; i++) _partRef(chatId: '10', messageId: i),
      ]);
      expect(batches.map((b) => b.length).toList(), [100, 100, 50]);
    });

    test('readFilePart chunks large downloads into <= 2 MiB reads', () async {
      const totalSize = maxReadFilePartBytes + 123;
      final stored =
          Uint8List.fromList(List<int>.generate(totalSize, (i) => i % 251));
      final reads = <(int, int)>[];
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 88, remoteId: 'big-remote', size: totalSize)];
          case 'downloadFile':
            return [
              _file(
                id: 88,
                size: totalSize,
                prefix: totalSize,
                downloadingDone: true,
              ),
            ];
          case 'readFilePart':
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            reads.add((offset, count));
            return [_filePart(stored.sublist(offset, offset + count))];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      final bytes =
          await harness.gateway.downloadRange('big-remote', 0, totalSize);
      expect(bytes, stored);
      expect(reads, [
        (0, maxReadFilePartBytes),
        (maxReadFilePartBytes, 123),
      ]);
    });

    test('concurrent downloadRange refcounts cancelDownloadFile', () async {
      final stored = [10, 20, 30, 40, 50, 60];
      var readCount = 0;
      var cancelCount = 0;
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final pendingReads = <Map<String, dynamic>>[];
      transport.responder = (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 99, remoteId: 'shared-remote', size: 6)];
          case 'downloadFile':
            return [
              _file(id: 99, size: 6, prefix: 6, downloadingActive: true),
            ];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 3},
            ];
          case 'readFilePart':
            readCount++;
            pendingReads.add(request);
            return const [];
          case 'cancelDownloadFile':
            cancelCount++;
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-ref-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 10),
      );

      final first = gateway.downloadRange('shared-remote', 0, 3);
      final second = gateway.downloadRange('shared-remote', 3, 3);
      for (var i = 0; i < 50 && readCount < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(readCount, 2);

      // Complete first read while second is still active: must not cancel yet.
      router.handleDecoded({
        ..._filePart(stored.sublist(0, 3)),
        '@extra': pendingReads[0]['@extra'],
      });
      expect(await first, [10, 20, 30]);
      expect(cancelCount, 0);

      // Complete second read: refcount drops to 0 and cancels once.
      router.handleDecoded({
        ..._filePart(stored.sublist(3, 6)),
        '@extra': pendingReads[1]['@extra'],
      });
      expect(await second, [40, 50, 60]);
      expect(cancelCount, 1);
    });

    test('listVaultChannelCandidates stops at maxPages', () async {
      var pagesRequested = 0;
      final harness = _Harness.make((request) {
        if (request['@type'] == 'getChats') {
          pagesRequested++;
          return [
            {
              '@type': 'chats',
              'chat_ids': [1000 + pagesRequested],
            },
          ];
        }
        if (request['@type'] == 'getChat') {
          final id = request['chat_id'] as int;
          return [
            {
              '@type': 'chat',
              'id': id,
              'title': 'Orbit Vault',
              'type': {
                '@type': 'chatTypeSupergroup',
                'is_channel': true,
              },
              'positions': [
                {
                  '@type': 'chatPosition',
                  'list': {'@type': 'chatListMain'},
                  'order': 10000 - id,
                },
              ],
            },
          ];
        }
        return const [];
      });
      addTearDown(harness.dispose);

      final result = await harness.gateway.listVaultChannelCandidates(
        pageLimit: 1,
        maxPages: 3,
      );
      expect(pagesRequested, 3);
      expect(result, ['1001', '1002', '1003']);
    });

    test('downloadRange decodes TransferableTypedData, Uint8List, and base64',
        () async {
      final rawBytes = Uint8List.fromList([1, 2, 3, 4, 5]);
      final paddedBase64 = base64Encode(rawBytes);
      expect(paddedBase64, endsWith('='));
      final unpaddedBase64 = paddedBase64.replaceAll('=', '');
      final cases = <(String, Object)>[
        ('transferable', TransferableTypedData.fromList([rawBytes])),
        ('uint8list', rawBytes),
        ('base64-padded', paddedBase64),
        ('base64-unpadded', unpaddedBase64),
      ];
      for (final (label, data) in cases) {
        final harness = _Harness.make((request) {
          switch (request['@type']) {
            case 'getRemoteFile':
              return [_file(id: 91, remoteId: label, size: rawBytes.length)];
            case 'downloadFile':
              return [
                _file(
                  id: 91,
                  size: rawBytes.length,
                  prefix: rawBytes.length,
                  downloadingDone: true,
                ),
              ];
            case 'readFilePart':
              return [
                {'@type': 'filePart', 'data': data},
              ];
            default:
              return const [];
          }
        });
        addTearDown(harness.dispose);
        final result = await harness.gateway.downloadRange(
          label,
          0,
          rawBytes.length,
        );
        expect(result, rawBytes, reason: label);
      }
    });

    test('downloadRange wakes immediately on updateFile instead of polling',
        () async {
      final stored = [11, 22, 33, 44];
      final transport = _FakeTransport(responder: (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 55, remoteId: 'fast-wake', size: 4)];
          case 'downloadFile':
            return [_file(id: 55, size: 4, downloadingActive: true)];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 0},
            ];
          case 'readFilePart':
            return [_filePart(stored)];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'}
            ];
          default:
            return const [];
        }
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-wake-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        // Deliberately huge poll interval so passing fast proves event wake.
        pollInterval: const Duration(seconds: 2),
        downloadTimeout: const Duration(seconds: 5),
      );

      final stopwatch = Stopwatch()..start();
      final downloadFuture = gateway.downloadRange('fast-wake', 0, 4);
      Timer(const Duration(milliseconds: 15), () {
        router.handleDecoded(
          _updateFile(
            _file(
              id: 55,
              size: 4,
              downloadOffset: 0,
              prefix: 4,
              downloadingActive: true,
            ),
          ),
        );
      });
      final bytes = await downloadFuture;
      stopwatch.stop();
      expect(bytes, stored);
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(
        transport.requestsOfType('getFileDownloadedPrefixSize'),
        hasLength(1),
      );
    });

    test('downloadRange extends deadline while prefix makes forward progress',
        () async {
      final stored = [10, 20, 30, 40];
      final transport = _FakeTransport(responder: (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 66, remoteId: 'slow-progress', size: 4)];
          case 'downloadFile':
            return [
              _file(
                id: 66,
                size: 4,
                downloadOffset: 0,
                prefix: 0,
                downloadingActive: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 0},
            ];
          case 'readFilePart':
            return [_filePart(stored)];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-prog-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 20),
        downloadTimeout: const Duration(milliseconds: 120),
      );

      final sw = Stopwatch()..start();
      final downloadFuture = gateway.downloadRange('slow-progress', 0, 4);
      final timers = <Timer>[
        for (var step = 1; step <= 4; step++)
          Timer(Duration(milliseconds: step * 65), () {
            router.handleDecoded(
              _updateFile(
                _file(
                  id: 66,
                  size: 4,
                  downloadOffset: 0,
                  prefix: step,
                  downloadingActive: true,
                ),
              ),
            );
          }),
      ];
      addTearDown(() {
        for (final timer in timers) {
          timer.cancel();
        }
      });

      final bytes = await downloadFuture;
      sw.stop();
      expect(bytes, stored);
      expect(sw.elapsed, greaterThan(const Duration(milliseconds: 180)));
    });

    test(
        'displaced concurrent download re-issues downloadFile once and recovers',
        () async {
      final stored = [0, 1, 2, 3, 4, 5, 6, 7];
      final downloadOffsets = <int>[];
      var readCount = 0;
      var secondFinished = false;
      final pendingReads = <Map<String, dynamic>>[];
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      transport.responder = (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 71, remoteId: 'displaced-remote', size: 8)];
          case 'downloadFile':
            final offset = request['offset'] as int;
            downloadOffsets.add(offset);
            final reissuedFirst = offset == 0 && secondFinished;
            return [
              _file(
                id: 71,
                size: 8,
                downloadOffset: offset,
                prefix: reissuedFirst ? 4 : (offset == 4 ? 4 : 0),
                downloadingActive: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            final offset = request['offset'] as int;
            final size = offset == 4
                ? 4
                : (secondFinished &&
                        downloadOffsets.where((o) => o == 0).length >= 2
                    ? 4
                    : 0);
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': size},
            ];
          case 'readFilePart':
            readCount++;
            pendingReads.add(request);
            return const [];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-disp-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 10),
        downloadTimeout: const Duration(milliseconds: 250),
      );

      final first = gateway.downloadRange('displaced-remote', 0, 4);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final second = gateway.downloadRange('displaced-remote', 4, 4);
      for (var i = 0; i < 50 && readCount < 1; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(readCount, 1);
      // Let first observe concurrency before second completes.
      await Future<void>.delayed(const Duration(milliseconds: 25));

      secondFinished = true;
      router.handleDecoded({
        ..._filePart(stored.sublist(4, 8)),
        '@extra': pendingReads[0]['@extra'],
      });
      expect(await second, [4, 5, 6, 7]);

      for (var i = 0; i < 50 && readCount < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(readCount, 2);
      router.handleDecoded({
        ..._filePart(stored.sublist(0, 4)),
        '@extra': pendingReads[1]['@extra'],
      });
      expect(await first, [0, 1, 2, 3]);
      expect(downloadOffsets.where((o) => o == 0), hasLength(2));
      expect(downloadOffsets.where((o) => o == 4), hasLength(1));
    });

    test('sendPart waits for updateMessageSendSucceeded and returns final id',
        () async {
      final transport = _FakeTransport(responder: (request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(1024)];
          case 'sendMessage':
            return [
              {
                ..._documentMessage(
                  id: 9001,
                  localId: 41,
                  caption: _requestCaption(request),
                  remoteId: '',
                  uniqueId: '',
                  uploadingDone: false,
                ),
                'sending_state': {'@type': 'messageSendingStatePending'},
              },
            ];
          default:
            return const [];
        }
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-pend-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        nonceSource: () => _nonce,
      );

      final sendFuture = gateway.sendPart(_uploadId, 1, 1, [1, 2, 3, 4]);
      await pumpEventQueue();
      router.handleDecoded({
        '@type': 'updateMessageSendSucceeded',
        'old_message_id': 9001,
        'message': _documentMessage(
          id: 555001,
          localId: 41,
          caption: _captionFor(1),
          remoteId: 'remote-final',
          uniqueId: 'unique-final',
          uploadingDone: true,
        ),
      });

      final ref = await sendFuture;
      expect(ref.messageId, 555001);
      expect(ref.remoteFileId, 'remote-final');
      expect(ref.remoteUniqueId, 'unique-final');
    });

    test('buffered updateMessageSendSucceeded arriving before await wins race',
        () async {
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (_) {},
      );
      addTearDown(router.close);

      router.handleDecoded({
        '@type': 'updateMessageSendSucceeded',
        'old_message_id': 9002,
        'message': _documentMessage(
          id: 555002,
          localId: 42,
          caption: _captionFor(1),
          remoteId: 'remote-race',
          uniqueId: 'unique-race',
          uploadingDone: true,
        ),
      });

      final committed = await router.waitForMessageSendOutcome(
        oldMessageId: 9002,
        localFileId: 42,
        timeout: const Duration(seconds: 2),
      );
      expect(committed['id'], 555002);
      expect(router.consumeSendOutcome(9002), isNull);
    });

    test('updateMessageSendFailed maps 420 and 429 to FloodWaitException',
        () async {
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (_) {},
      );
      addTearDown(router.close);

      final wait420 = router.waitForMessageSendOutcome(
        oldMessageId: 9101,
        localFileId: 51,
        timeout: const Duration(seconds: 2),
      );
      final assert420 = expectLater(
        wait420,
        throwsA(
          isA<FloodWaitException>()
              .having((e) => e.waitSeconds, 'waitSeconds', 12),
        ),
      );
      router.handleDecoded({
        '@type': 'updateMessageSendFailed',
        'old_message_id': 9101,
        'error': {'@type': 'error', 'code': 420, 'message': 'FLOOD_WAIT_12'},
      });
      await assert420;

      final wait429 = router.waitForMessageSendOutcome(
        oldMessageId: 9102,
        localFileId: 52,
        timeout: const Duration(seconds: 2),
      );
      final assert429 = expectLater(
        wait429,
        throwsA(
          isA<FloodWaitException>()
              .having((e) => e.waitSeconds, 'waitSeconds', 5),
        ),
      );
      router.handleDecoded({
        '@type': 'updateMessageSendFailed',
        'old_message_id': 9102,
        'error_code': 429,
        'error_message': 'Too Many Requests: retry after 5',
      });
      await assert429;
    });

    test('sendPart rethrows FloodWaitException on pending send failure',
        () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(1024)];
          case 'sendMessage':
            return [
              {
                ..._documentMessage(
                  id: 9201,
                  localId: 61,
                  caption: _requestCaption(request),
                  remoteId: '',
                  uniqueId: '',
                  uploadingDone: false,
                ),
                'sending_state': {'@type': 'messageSendingStatePending'},
              },
              {
                '@type': 'updateMessageSendFailed',
                'old_message_id': 9201,
                'error_code': 429,
                'error_message': 'Too Many Requests: Retry After 5',
              },
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      await expectLater(
        harness.gateway.sendPart(_uploadId, 1, 1, [1, 2, 3]),
        throwsA(
          isA<FloodWaitException>()
              .having((e) => e.waitSeconds, 'waitSeconds', 5),
        ),
      );
      expect(harness.tempDir.listSync(), isEmpty);
    });

    test('waitForMessageSendOutcome resets inactivity timeout on upload growth',
        () async {
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (_) {},
      );
      addTearDown(router.close);

      final sw = Stopwatch()..start();
      final wait = router.waitForMessageSendOutcome(
        oldMessageId: 9301,
        localFileId: 71,
        timeout: const Duration(milliseconds: 120),
      );
      final timers = <Timer>[
        for (var step = 1; step <= 3; step++)
          Timer(Duration(milliseconds: step * 70), () {
            router.handleDecoded({
              '@type': 'updateFile',
              'file': {
                '@type': 'file',
                'id': 71,
                'size': 400,
                'expected_size': 400,
                'local': {'@type': 'localFile'},
                'remote': {
                  '@type': 'remoteFile',
                  'id': '',
                  'unique_id': '',
                  'uploaded_size': step * 100,
                  'is_uploading_completed': false,
                },
              },
            });
          }),
        Timer(const Duration(milliseconds: 260), () {
          router.handleDecoded({
            '@type': 'updateMessageSendSucceeded',
            'old_message_id': 9301,
            'message': _documentMessage(
              id: 555301,
              localId: 71,
              caption: _captionFor(1),
              remoteId: 'remote-prog',
              uniqueId: 'unique-prog',
              uploadingDone: true,
            ),
          });
        }),
      ];
      addTearDown(() {
        for (final timer in timers) {
          timer.cancel();
        }
      });

      final committed = await wait;
      sw.stop();
      expect(committed['id'], 555301);
      expect(sw.elapsed, greaterThan(const Duration(milliseconds: 240)));
    });

    test('send outcome buffer caps at 256 entries with LRU eviction', () {
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (_) {},
      );
      addTearDown(router.close);

      for (var i = 1; i <= 260; i++) {
        router.handleDecoded({
          '@type': 'updateMessageSendSucceeded',
          'old_message_id': i,
          'message': _documentMessage(id: 1000 + i, localId: i, caption: ''),
        });
      }
      expect(router.consumeSendOutcome(1), isNull);
      expect(router.consumeSendOutcome(4), isNull);
      expect(router.consumeSendOutcome(5)?['old_message_id'], 5);
      expect(router.consumeSendOutcome(260)?['old_message_id'], 260);
    });
  });

  group('LocalGateway WAL', () {
    test('compacts at threshold and recovers valid + truncated tail lines',
        () async {
      final root = Directory.systemTemp.createTempSync('orbit-wal-test-');
      addTearDown(() => root.deleteSync(recursive: true));
      final gateway = await LocalGateway.open(root);
      final indexFile = File(p.join(root.path, 'gateway', 'index.json'));
      final walFile = File(p.join(root.path, 'gateway', 'index.wal'));

      final expectedRefs = <int, PartRef>{};
      for (var i = 1; i <= 505; i++) {
        expectedRefs[i] = await gateway.sendPart(
          'wal-upload',
          i,
          505,
          [i % 256],
        );
      }

      // Compaction fired at 500, leaving 5 entries in the new WAL.
      expect(indexFile.existsSync(), isTrue);
      expect(walFile.existsSync(), isTrue);
      expect(
        const LineSplitter().convert(walFile.readAsStringSync()),
        hasLength(5),
      );

      final reopened = await LocalGateway.open(root);
      final refs = await reopened.listPartRefs('wal-upload');
      expect(refs, hasLength(505));
      for (final ref in refs) {
        expect(ref.remoteFileId, expectedRefs[ref.partNumber]!.remoteFileId);
        expect(ref.messageId, expectedRefs[ref.partNumber]!.messageId);
      }

      // Append one valid WAL record and one truncated crash tail line.
      final validPartJson = {
        'versionId': '',
        'partNumber': 506,
        'chatId': localChatId,
        'messageId': 9000,
        'remoteFileId': '0123456789abcdef0123456789abcdef',
        'remoteUniqueId': 'local-0123456789abcdef0123456789abcdef',
        'offset': 0,
        'size': 1,
        'blockCount': 0,
      };
      final walGen = (jsonDecode(indexFile.readAsStringSync())
          as Map<String, dynamic>)['walGen'] as int;
      walFile.writeAsStringSync(
        '${jsonEncode({'g': walGen, 'u': 'wal-upload', 'p': validPartJson})}\n'
        '{"u":"wal-upload","p":{"versionId":"trun',
        mode: FileMode.append,
        flush: true,
      );

      final recovered = await LocalGateway.open(root);
      final recoveredRefs = await recovered.listPartRefs('wal-upload');
      expect(recoveredRefs, hasLength(506));
      expect(recoveredRefs.last.partNumber, 506);
      expect(recoveredRefs.last.messageId, 9000);
      expect(walFile.existsSync(), isFalse);

      // Next send advances past the recovered WAL message id and survives reopen.
      final next = await recovered.sendPart('wal-upload', 507, 507, [7]);
      expect(next.messageId, 9001);
      final finalOpen = await LocalGateway.open(root);
      expect(await finalOpen.listPartRefs('wal-upload'), hasLength(507));
    });

    test('fails closed on corrupt non-final WAL line', () async {
      final root = Directory.systemTemp.createTempSync('orbit-wal-corrupt-');
      addTearDown(() => root.deleteSync(recursive: true));
      final gateway = await LocalGateway.open(root);
      await gateway.sendPart('wal-upload', 1, 2, [1]);
      final walFile = File(p.join(root.path, 'gateway', 'index.wal'));
      final validLine = walFile.readAsStringSync();
      walFile.writeAsStringSync('not-json\n$validLine', flush: true);

      await expectLater(
        LocalGateway.open(root),
        throwsA(isA<GatewayFailure>()),
      );
    });

    test('retained stale-generation WAL never resurrects deleted parts',
        () async {
      final root = Directory.systemTemp.createTempSync('orbit-wal-gen-');
      addTearDown(() => root.deleteSync(recursive: true));
      final gateway = await LocalGateway.open(root);
      final walFile = File(p.join(root.path, 'gateway', 'index.wal'));

      final ref = await gateway.sendPart('del-upload', 1, 1, [1, 2, 3]);
      final staleWal = walFile.readAsStringSync();
      expect(staleWal, isNotEmpty);

      await gateway.deleteStoredParts([ref.remoteFileId]);
      // Simulate deleteQuietly failing to unlink the old WAL file.
      walFile.writeAsStringSync(staleWal, flush: true);

      final reopened = await LocalGateway.open(root);
      expect(await reopened.listPartRefs('del-upload'), isEmpty);
    });

    test('failed tail repair blocks subsequent WAL appends', () async {
      final root = Directory.systemTemp.createTempSync('orbit-wal-repair-');
      addTearDown(() => root.deleteSync(recursive: true));
      final gatewayDir = Directory(p.join(root.path, 'gateway'))
        ..createSync(recursive: true);
      final walFile = File(p.join(gatewayDir.path, 'index.wal'))
        ..writeAsStringSync('{"u":"partial"', flush: true);
      // Create a directory at index.json.tmp so atomic temp write fails.
      final blockingTmp = Directory(p.join(gatewayDir.path, 'index.json.tmp'))
        ..createSync();
      addTearDown(() {
        if (blockingTmp.existsSync()) blockingTmp.deleteSync(recursive: true);
      });

      final gateway = await LocalGateway.open(root);
      await expectLater(
        gateway.sendPart('blocked', 1, 1, [9]),
        throwsA(isA<GatewayFailure>()),
      );
      expect(walFile.readAsStringSync(), '{"u":"partial"');
    });

    test('successful checkpoint with failed WAL deletion keeps appends blocked',
        () async {
      final root = Directory.systemTemp.createTempSync('orbit-wal-unlink-');
      addTearDown(() => root.deleteSync(recursive: true));
      final gateway = await LocalGateway.open(root);
      final ref = await gateway.sendPart('u1', 1, 1, [1, 2, 3]);
      final walPath = p.join(root.path, 'gateway', 'index.wal');
      File(walPath).deleteSync();
      // Non-empty directory causes deleteQuietly to fail after index.json rename.
      Directory(p.join(walPath, 'keep')).createSync(recursive: true);

      await gateway.deleteStoredParts([ref.remoteFileId]);
      await expectLater(
        gateway.sendPart('u2', 1, 1, [4, 5, 6]),
        throwsA(isA<GatewayFailure>()),
      );
    });
  });

  group('Shared rate limiter', () {
    test(
        'FloodWait on metadata post pauses gateway writes and enforces cooldown across both',
        () async {
      var now = DateTime.utc(2026, 1, 1);
      final sleeps = <Duration>[];
      final scheduler = AdaptiveUploadScheduler(
        now: () => now,
        sleep: (duration) async {
          sleeps.add(duration);
          now = now.add(duration);
          return true;
        },
        random: Random(4),
        enableCountdownTicker: false,
      );
      addTearDown(scheduler.dispose);

      var failMetaPost = true;
      final sendTimestamps = <String, DateTime>{};
      final transport = _FakeTransport(responder: (request) {
        switch (request['@type']) {
          case 'getOption':
            return [_option(1024)];
          case 'sendMessage':
            final caption = _requestCaption(request);
            if (caption == orbitMetadataCaption && failMetaPost) {
              failMetaPost = false;
              sendTimestamps['meta-flood'] = now;
              return [_error(420, 'FLOOD_WAIT_5')];
            }
            sendTimestamps[caption] = now;
            return [
              _documentMessage(
                id: 9500,
                localId: 500,
                caption: caption,
                uploadingDone: true,
              ),
            ];
          case 'deleteMessages':
            sendTimestamps['delete-${request['chat_id']}'] = now;
            return [
              {'@type': 'ok'},
            ];
          case 'searchChats':
          case 'searchChatsOnServer':
          case 'getChats':
            sendTimestamps[request['@type'] as String] = now;
            return [
              {'@type': 'chats', 'chat_ids': <int>[]},
            ];
          default:
            return const [];
        }
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-rl-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        nonceSource: () => _nonce,
        rateLimiter: scheduler,
      );
      final metadata = TdlibMetadataGateway(
        router: router,
        vaultChatId: '$_chatId',
        tempDirectory: tempDir,
        rateLimiter: scheduler,
      );

      await metadata.postMessage([1, 2, 3]);
      expect(sleeps, isNotEmpty);
      final metaFloodTime = sendTimestamps['meta-flood']!;
      expect(
        sendTimestamps[orbitMetadataCaption]!
            .isBefore(metaFloodTime.add(const Duration(seconds: 5))),
        isFalse,
      );

      // Gateway write waits out a cooldown triggered on the shared limiter.
      scheduler.notifyFloodWait(5);
      final cooldownUntil = scheduler.currentState.cooldownUntil!;
      await gateway.sendPart(_uploadId, 1, 3, [4, 5, 6, 7]);
      expect(sleeps.length, greaterThanOrEqualTo(2));
      expect(now.isBefore(cooldownUntil), isFalse);
      expect(
        sendTimestamps[_captionFor(1)]!.isBefore(cooldownUntil),
        isFalse,
      );

      // Delete operations on both gateways also run through the shared limiter.
      scheduler.notifyFloodWait(4);
      final deleteCooldown = scheduler.currentState.cooldownUntil!;
      await metadata.deleteMessages(['101']);
      expect(
        sendTimestamps['delete-$_chatId']!.isBefore(deleteCooldown),
        isFalse,
      );

      scheduler.notifyFloodWait(4);
      final partDeleteCooldown = scheduler.currentState.cooldownUntil!;
      await gateway.deletePartRefs([_partRef(chatId: '42', messageId: 7)]);
      expect(
          sendTimestamps['delete-42']!.isBefore(partDeleteCooldown), isFalse);

      scheduler.notifyFloodWait(4);
      final searchCooldown = scheduler.currentState.cooldownUntil!;
      await gateway.findVaultChannelCandidates();
      expect(
        sendTimestamps['searchChats']!.isBefore(searchCooldown),
        isFalse,
      );
      expect(
        sendTimestamps['searchChatsOnServer']!.isBefore(searchCooldown),
        isFalse,
      );
      expect(sendTimestamps['getChats']!.isBefore(searchCooldown), isFalse);
    });

    test('hard pause aborts metadata and gateway writes, deletes, and reads',
        () async {
      final scheduler = AdaptiveUploadScheduler(
        now: () => DateTime.utc(2026, 1, 1),
        sleep: (_) async => true,
        random: Random(6),
        enableCountdownTicker: false,
      );
      addTearDown(scheduler.dispose);

      final transport = _FakeTransport(responder: (_) => const []);
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-hp-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        nonceSource: () => _nonce,
        rateLimiter: scheduler,
      );
      final metadata = TdlibMetadataGateway(
        router: router,
        vaultChatId: '$_chatId',
        tempDirectory: tempDir,
        rateLimiter: scheduler,
      );

      scheduler.notifyFloodWait(3600);
      expect(scheduler.currentState.hardPaused, isTrue);

      final isHardPaused = isA<AdaptiveSchedulerAborted>()
          .having((e) => e.hardPaused, 'hardPaused', true);

      await expectLater(metadata.postMessage([1]), throwsA(isHardPaused));
      await expectLater(metadata.deleteMessages(['1']), throwsA(isHardPaused));
      await expectLater(metadata.loadStoredMessages(), throwsA(isHardPaused));
      await expectLater(gateway.createVaultChannel(), throwsA(isHardPaused));
      await expectLater(
        gateway.sendPart(_uploadId, 1, 1, [1]),
        throwsA(isHardPaused),
      );
      await expectLater(
        gateway.deletePartRefs([_partRef(chatId: '$_chatId', messageId: 1)]),
        throwsA(isHardPaused),
      );
      await expectLater(
        gateway.findVaultChannelCandidates(),
        throwsA(isHardPaused),
      );
      await expectLater(
        gateway.listVaultChannelCandidates(),
        throwsA(isHardPaused),
      );
      await expectLater(
        gateway.downloadRange('remote-1', 0, 4),
        throwsA(isHardPaused),
      );
      expect(transport.sent, isEmpty);
    });
  });

  group('streaming downloads and recovery', () {
    test('4-way concurrent bundle offset downloads complete without deadlock',
        () async {
      final stored = List<int>.generate(16, (i) => i + 1);
      final activeOffsets = <int>{};
      final pendingReads =
          <({Map<String, dynamic> req, int offset, int count})>[];
      int? currentCursorOffset;
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      transport.responder = (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 301, remoteId: 'bundle-4way', size: 16)];
          case 'downloadFile':
            final offset = request['offset'] as int;
            currentCursorOffset = offset;
            activeOffsets.add(offset);
            return [
              _file(
                id: 301,
                size: 16,
                downloadOffset: offset,
                prefix: 4,
                downloadingActive: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            final offset = request['offset'] as int;
            final ready = currentCursorOffset == offset ? 4 : 0;
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': ready},
            ];
          case 'readFilePart':
            pendingReads.add((
              req: request,
              offset: request['offset'] as int,
              count: request['count'] as int,
            ));
            return const [];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-4way-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 15),
        downloadTimeout: const Duration(milliseconds: 250),
      );

      final futures = [
        for (var i = 0; i < 4; i++)
          gateway.downloadRange('bundle-4way', i * 4, 4),
      ];
      final completed = <bool>[false, false, false, false];
      for (var i = 0; i < 4; i++) {
        unawaited(futures[i].then((_) => completed[i] = true));
      }

      // Complete each readPart as its winner reaches readFilePart.
      for (var step = 0; step < 200 && completed.contains(false); step++) {
        while (pendingReads.isNotEmpty) {
          final item = pendingReads.removeAt(0);
          router.handleDecoded({
            ..._filePart(stored.sublist(item.offset, item.offset + item.count)),
            '@extra': item.req['@extra'],
          });
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      final results =
          await Future.wait(futures).timeout(const Duration(seconds: 2));
      expect(results, [
        [1, 2, 3, 4],
        [5, 6, 7, 8],
        [9, 10, 11, 12],
        [13, 14, 15, 16],
      ]);
      expect(activeOffsets, {0, 4, 8, 12});
    });

    test('aborted download auto-heals via getMessage and retries once',
        () async {
      final stored = [41, 42, 43, 44];
      var getMessageCalls = 0;
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      transport.responder = (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 401, remoteId: 'stale-ref', size: 4)];
          case 'downloadFile':
            final fileId = request['file_id'] as int;
            if (fileId == 401) {
              Timer(const Duration(milliseconds: 10), () {
                router.handleDecoded(
                  _updateFile(
                    _file(
                      id: 401,
                      size: 4,
                      downloadOffset: 0,
                      prefix: 0,
                      downloadingActive: false,
                    ),
                  ),
                );
              });
              return [
                _file(
                  id: 401,
                  size: 4,
                  downloadOffset: 0,
                  prefix: 0,
                  downloadingActive: true,
                ),
              ];
            }
            return [
              _file(
                id: 402,
                size: 4,
                downloadOffset: 0,
                prefix: 4,
                downloadingActive: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            final fileId = request['file_id'] as int;
            return [
              {
                '@type': 'fileDownloadedPrefixSize',
                'size': fileId == 402 ? 4 : 0,
              },
            ];
          case 'getMessage':
            getMessageCalls++;
            return [
              _documentMessage(
                id: 888,
                localId: 402,
                caption: '',
                remoteId: 'stale-ref',
                size: 4,
              ),
            ];
          case 'readFilePart':
            return [_filePart(stored)];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-heal-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 15),
        downloadTimeout: const Duration(seconds: 10),
      );

      final sw = Stopwatch()..start();
      final bytes = await gateway.downloadRangeWithOptions(
        'stale-ref',
        0,
        4,
        options: const DownloadRangeOptions(
          chatId: '$_chatId',
          messageId: 888,
          priority: 24,
        ),
      );
      sw.stop();

      expect(bytes, stored);
      expect(getMessageCalls, 1);
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 500)));
    });

    test('keepWarm read-ahead reuses local prefix and honors cancelDownload',
        () async {
      final stored = List<int>.generate(12, (i) => 100 + i);
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      transport.responder = (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 501, remoteId: 'warm-video', size: 12)];
          case 'downloadFile':
            return [
              _file(
                id: 501,
                size: 12,
                downloadOffset: request['offset'] as int,
                prefix: request['limit'] as int,
                downloadingActive: true,
              ),
            ];
          case 'readFilePart':
            final offset = request['offset'] as int;
            final count = request['count'] as int;
            return [_filePart(stored.sublist(offset, offset + count))];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-warm-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
      );

      final first = await gateway.downloadRangeWithOptions(
        'warm-video',
        0,
        4,
        options: const DownloadRangeOptions(
          priority: 32,
          readAheadBytes: 10,
          keepWarm: true,
          partSize: 12,
        ),
      );
      expect(first, stored.sublist(0, 4));
      final downloadReq = transport.requestsOfType('downloadFile').single;
      expect(downloadReq['priority'], 32);
      expect(downloadReq['limit'], 10);
      expect(transport.requestsOfType('cancelDownloadFile'), isEmpty);

      // Next chunk falls inside the already-downloaded prefix [0, 10).
      final second = await gateway.downloadRangeWithOptions(
        'warm-video',
        4,
        4,
        options: const DownloadRangeOptions(
          priority: 32,
          readAheadBytes: 10,
          keepWarm: true,
          partSize: 12,
        ),
      );
      expect(second, stored.sublist(4, 8));
      expect(transport.requestsOfType('downloadFile'), hasLength(1));
      expect(transport.requestsOfType('cancelDownloadFile'), isEmpty);

      await gateway.cancelDownload('warm-video');
      expect(transport.requestsOfType('cancelDownloadFile'), hasLength(1));
    });

    test('isCancelled aborts pending download and cancels TDLib transfer',
        () async {
      var cancelled = false;
      final transport = _FakeTransport(responder: (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 601, remoteId: 'cancel-me', size: 10)];
          case 'downloadFile':
            return [
              _file(
                id: 601,
                size: 10,
                downloadOffset: 0,
                prefix: 0,
                downloadingActive: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 0},
            ];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-cncl-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 15),
        downloadTimeout: const Duration(seconds: 10),
      );

      Timer(const Duration(milliseconds: 25), () => cancelled = true);
      final sw = Stopwatch()..start();
      await expectLater(
        gateway.downloadRangeWithOptions(
          'cancel-me',
          0,
          4,
          options: DownloadRangeOptions(
            priority: 32,
            isCancelled: () => cancelled,
          ),
        ),
        throwsA(
          isA<GatewayFailure>().having(
            (e) => e.message,
            'message',
            contains('cancelled'),
          ),
        ),
      );
      sw.stop();
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(transport.requestsOfType('cancelDownloadFile'), hasLength(1));
    });

    test('two equal-priority same-offset readers elect one abort owner',
        () async {
      final stored = [71, 72, 73, 74];
      var getMessageCalls = 0;
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      transport.responder = (request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [_file(id: 701, remoteId: 'same-offset-abort', size: 4)];
          case 'downloadFile':
            final fileId = request['file_id'] as int;
            if (fileId == 701) {
              Timer(const Duration(milliseconds: 15), () {
                router.handleDecoded(
                  _updateFile(
                    _file(
                      id: 701,
                      size: 4,
                      downloadOffset: 0,
                      prefix: 0,
                      downloadingActive: false,
                    ),
                  ),
                );
              });
              return [
                _file(
                  id: 701,
                  size: 4,
                  downloadOffset: 0,
                  prefix: 0,
                  downloadingActive: true,
                ),
              ];
            }
            return [
              _file(
                id: 702,
                size: 4,
                downloadOffset: 0,
                prefix: 4,
                downloadingActive: true,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            final fileId = request['file_id'] as int;
            return [
              {
                '@type': 'fileDownloadedPrefixSize',
                'size': fileId == 702 ? 4 : 0,
              },
            ];
          case 'getMessage':
            getMessageCalls++;
            return [
              _documentMessage(
                id: 901,
                localId: 702,
                caption: '',
                remoteId: 'same-offset-abort',
                size: 4,
              ),
            ];
          case 'readFilePart':
            return [_filePart(stored)];
          case 'cancelDownloadFile':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-owner-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 15),
        downloadTimeout: const Duration(seconds: 10),
      );

      final sw = Stopwatch()..start();
      const opts = DownloadRangeOptions(
        chatId: '$_chatId',
        messageId: 901,
        priority: 4,
      );
      final results = await Future.wait([
        gateway.downloadRangeWithOptions(
          'same-offset-abort',
          0,
          4,
          options: opts,
        ),
        gateway.downloadRangeWithOptions(
          'same-offset-abort',
          0,
          4,
          options: opts,
        ),
      ]).timeout(const Duration(seconds: 2));
      sw.stop();

      expect(results, [stored, stored]);
      expect(getMessageCalls, greaterThanOrEqualTo(1));
      expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('downloadRangeWithOptions cancels promptly while awaiting cooldown',
        () async {
      final scheduler = AdaptiveUploadScheduler(
        maxFastConcurrency: 2,
        maxHeavyConcurrency: 1,
        enableCountdownTicker: false,
      );
      addTearDown(scheduler.dispose);
      scheduler.notifyFloodWait(30);

      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-cool-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        rateLimiter: scheduler,
      );

      var cancelled = false;
      Timer(const Duration(milliseconds: 40), () => cancelled = true);
      final sw = Stopwatch()..start();
      await expectLater(
        gateway.downloadRangeWithOptions(
          'cool-remote',
          0,
          4,
          options: DownloadRangeOptions(isCancelled: () => cancelled),
        ),
        throwsA(isA<AdaptiveSchedulerAborted>()),
      );
      sw.stop();
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(transport.sent, isEmpty);
    });

    test('non-cache file skips fast path and waits for can_be_deleted',
        () async {
      final stored = [5, 6, 7, 8];
      final callOrder = <String>[];
      var readCount = 0;
      final transport = _FakeTransport();
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      transport.responder = (request) {
        final type = request['@type'] as String;
        callOrder.add(type);
        switch (type) {
          case 'getRemoteFile':
            return [
              _file(
                id: 801,
                remoteId: 'non-cache-file',
                size: 4,
                prefix: 4,
                downloadingDone: true,
                canBeDeleted: false,
              ),
            ];
          case 'downloadFile':
            Timer(const Duration(milliseconds: 20), () {
              router.handleDecoded(
                _updateFile(
                  _file(
                    id: 801,
                    remoteId: 'non-cache-file',
                    size: 4,
                    prefix: 4,
                    downloadingDone: true,
                    canBeDeleted: true,
                  ),
                ),
              );
            });
            return [
              _file(
                id: 801,
                remoteId: 'non-cache-file',
                size: 4,
                prefix: 4,
                downloadingDone: true,
                canBeDeleted: false,
              ),
            ];
          case 'getFileDownloadedPrefixSize':
            // Deliberately lies and reports full size while outside cache.
            return [
              {'@type': 'fileDownloadedPrefixSize', 'size': 4},
            ];
          case 'readFilePart':
            readCount++;
            return [_filePart(stored)];
          default:
            return const [];
        }
      };
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-cache-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        pollInterval: const Duration(milliseconds: 10),
        downloadTimeout: const Duration(seconds: 2),
      );

      final bytes = await gateway.downloadRange('non-cache-file', 0, 4);
      expect(bytes, stored);
      expect(readCount, 1);
      expect(
        callOrder.indexOf('downloadFile'),
        lessThan(callOrder.indexOf('readFilePart')),
      );
      expect(
        transport.requestsOfType('getFileDownloadedPrefixSize'),
        isEmpty,
      );
    });

    test('fastPathHit falls back to downloadFile once on cache read error',
        () async {
      final stored = [9, 8, 7, 6];
      final cases = <String>[
        'File is not inside the cache',
        'Failed to read the file',
      ];
      for (final errorMessage in cases) {
        var readAttempts = 0;
        final harness = _Harness.make((request) {
          switch (request['@type']) {
            case 'getRemoteFile':
              return [
                _file(
                  id: 802,
                  remoteId: 'evicted-$errorMessage',
                  size: 4,
                  prefix: 4,
                  downloadingDone: true,
                  canBeDeleted: true,
                ),
              ];
            case 'readFilePart':
              readAttempts++;
              if (readAttempts == 1) {
                return [_error(400, errorMessage)];
              }
              return [_filePart(stored)];
            case 'downloadFile':
              return [
                _file(
                  id: 802,
                  remoteId: 'evicted-$errorMessage',
                  size: 4,
                  prefix: 4,
                  downloadingDone: true,
                  canBeDeleted: true,
                ),
              ];
            default:
              return const [];
          }
        });
        addTearDown(harness.dispose);

        final bytes = await harness.gateway.downloadRange(
          'evicted-$errorMessage',
          0,
          4,
        );
        expect(bytes, stored, reason: errorMessage);
        expect(readAttempts, 2, reason: errorMessage);
        expect(
          harness.transport.requestsOfType('downloadFile'),
          hasLength(1),
          reason: errorMessage,
        );
      }
    });

    test('upload timeout deletes pending message instead of cancelUploadFile',
        () async {
      final harness = _Harness.make(
        (request) {
          switch (request['@type']) {
            case 'getOption':
              return [_option(1024)];
            case 'sendMessage':
              return [
                _documentMessage(
                  id: 9401,
                  localId: 841,
                  caption: _requestCaption(request),
                  remoteId: '',
                  uniqueId: '',
                  uploadingDone: false,
                ),
              ];
            case 'deleteMessages':
              return [
                {'@type': 'ok'},
              ];
            default:
              return const [];
          }
        },
      );
      addTearDown(harness.dispose);

      final tempFile = File(p.join(harness.tempDir.path, 'part.bin'))
        ..writeAsBytesSync([1, 2, 3]);
      await expectLater(
        sendTdlibDocument(
          router: harness.router,
          chatId: _chatId,
          path: tempFile.path,
          caption: _captionFor(1),
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(isA<GatewayFailure>()),
      );
      await pumpEventQueue();

      final sendReq = harness.transport.requestsOfType('sendMessage').single;
      final content = sendReq['input_message_content'] as Map<String, dynamic>;
      final document = content['document'] as Map<String, dynamic>;
      expect(document['disable_content_type_detection'], isTrue);
      expect(harness.transport.requestsOfType('cancelUploadFile'), isEmpty);
      final deleteReq =
          harness.transport.requestsOfType('deleteMessages').single;
      expect(deleteReq['chat_id'], _chatId);
      expect(deleteReq['message_ids'], [9401]);
      expect(deleteReq['revoke'], isTrue);
    });

    test('failed local message delete uses updateMessageSendFailed id',
        () async {
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'sendMessage':
            return [
              {
                ..._documentMessage(
                  id: 9402,
                  localId: 842,
                  caption: _requestCaption(request),
                  remoteId: '',
                  uniqueId: '',
                  uploadingDone: false,
                ),
                'sending_state': {'@type': 'messageSendingStatePending'},
              },
              {
                '@type': 'updateMessageSendFailed',
                'old_message_id': 9402,
                'message': _documentMessage(
                  id: 9499,
                  localId: 842,
                  caption: _requestCaption(request),
                  remoteId: '',
                  uniqueId: '',
                  uploadingDone: false,
                ),
                'error': {'@type': 'error', 'code': 500, 'message': 'boom'},
              },
            ];
          case 'deleteMessages':
            return [
              {'@type': 'ok'},
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      final tempFile = File(p.join(harness.tempDir.path, 'part.bin'))
        ..writeAsBytesSync([1, 2, 3]);
      await expectLater(
        sendTdlibDocument(
          router: harness.router,
          chatId: _chatId,
          path: tempFile.path,
          caption: _captionFor(1),
          timeout: const Duration(seconds: 2),
        ),
        throwsA(isA<GatewayFailure>()),
      );
      await pumpEventQueue();

      final deleteReq =
          harness.transport.requestsOfType('deleteMessages').single;
      expect(deleteReq['message_ids'], [9499]);
      expect(deleteReq['revoke'], isTrue);
    });

    test('loadStoredMessages ignores unsent and empty-remote messages',
        () async {
      final downloads = <int>[];
      final history = [
        {
          ..._documentMessage(
            id: 750,
            localId: 50,
            caption: orbitMetadataCaption,
            remoteId: 'remote-pending',
            size: 2,
          ),
          'sending_state': {'@type': 'messageSendingStatePending'},
        },
        _documentMessage(
          id: 751,
          localId: 51,
          caption: orbitMetadataCaption,
          remoteId: '',
          size: 2,
        ),
        _documentMessage(
          id: 752,
          localId: 52,
          caption: orbitMetadataCaption,
          remoteId: 'remote-ok',
          size: 2,
        ),
      ];
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getChatHistory':
            return [
              {'@type': 'messages', 'messages': history},
            ];
          case 'downloadFile':
            final localId = request['file_id'] as int;
            downloads.add(localId);
            return [
              _file(
                id: localId,
                size: 2,
                prefix: 2,
                downloadingDone: true,
              ),
            ];
          case 'readFilePart':
            return [
              _filePart([4, 5]),
            ];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);
      final metadata = TdlibMetadataGateway(
        router: harness.router,
        vaultChatId: '$_chatId',
        tempDirectory: harness.tempDir,
      );

      final loaded = await metadata.loadStoredMessages();
      expect(loaded.map((message) => message.id), ['752']);
      expect(downloads, [52]);
    });

    test('listPartRefs ignores unsent messages and uses read rate limiter',
        () async {
      var now = DateTime.utc(2026, 1, 1);
      final scheduler = AdaptiveUploadScheduler(
        now: () => now,
        sleep: (duration) async {
          now = now.add(duration);
          return true;
        },
        random: Random(8),
        enableCountdownTicker: false,
      );
      addTearDown(scheduler.dispose);

      DateTime? historySentAt;
      final transport = _FakeTransport(responder: (request) {
        if (request['@type'] != 'getChatHistory') return const [];
        historySentAt = now;
        return [
          {
            '@type': 'messages',
            'messages': [
              {
                ..._documentMessage(
                  id: 301,
                  localId: 9301,
                  caption: _captionFor(1),
                  remoteId: 'remote-unsent',
                ),
                'sending_state': {'@type': 'messageSendingStateFailed'},
              },
              _documentMessage(
                id: 300,
                localId: 9300,
                caption: _captionFor(1),
                remoteId: 'remote-sent',
              ),
            ],
          },
        ];
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-lpr-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final gateway = TdlibGateway(
        router: router,
        vaultId: _vaultId,
        metadataKey: _key,
        tempDirectory: tempDir,
        blockInfoFor: _blockInfo,
        vaultChatId: '$_chatId',
        rateLimiter: scheduler,
      );

      scheduler.notifyFloodWait(4);
      final cooldownUntil = scheduler.currentState.cooldownUntil!;
      final refs = await gateway.listPartRefs(_uploadId);
      expect(historySentAt!.isBefore(cooldownUntil), isFalse);
      expect(refs.map((r) => r.remoteFileId), ['remote-sent']);

      scheduler.notifyFloodWait(3600);
      await expectLater(
        gateway.listPartRefs(_uploadId),
        throwsA(
          isA<AdaptiveSchedulerAborted>()
              .having((e) => e.hardPaused, 'hardPaused', true),
        ),
      );
    });

    test(
        'metadata postMessage retries transient flood wait and stops on hard pause',
        () async {
      var now = DateTime.utc(2026, 1, 1);
      final scheduler = AdaptiveUploadScheduler(
        now: () => now,
        sleep: (duration) async {
          now = now.add(duration);
          return true;
        },
        random: Random(9),
        enableCountdownTicker: false,
      );
      addTearDown(scheduler.dispose);

      var attempts = 0;
      var floodHard = false;
      final transport = _FakeTransport(responder: (request) {
        if (request['@type'] != 'sendMessage') return const [];
        attempts++;
        if (floodHard) {
          return [_error(420, 'FLOOD_WAIT_3600')];
        }
        if (attempts <= 2) {
          return [_error(420, 'FLOOD_WAIT_3')];
        }
        return [
          _documentMessage(
            id: 9600,
            localId: 600,
            caption: _requestCaption(request),
            uploadingDone: true,
          ),
        ];
      });
      final router = UpdateRouter(
        const Stream<Map<String, dynamic>>.empty(),
        sender: (request) => transport.send(jsonEncode(request)),
      );
      transport.router = router;
      final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-mr-');
      addTearDown(() async {
        await router.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final metadata = TdlibMetadataGateway(
        router: router,
        vaultChatId: '$_chatId',
        tempDirectory: tempDir,
        rateLimiter: scheduler,
      );

      await metadata.postMessage([1, 2, 3]);
      expect(attempts, 3);

      attempts = 0;
      floodHard = true;
      await expectLater(
        metadata.postMessage([1, 2, 3]),
        throwsA(isA<FloodWaitException>()),
      );
      expect(attempts, 1);
      expect(scheduler.currentState.hardPaused, isTrue);
    });

    test('captionLengthMax parses int64 string value and caches it', () async {
      final harness = _Harness.make((request) {
        if (request['@type'] == 'getOption') {
          return [
            {'@type': 'optionValueInteger', 'value': '1024'},
          ];
        }
        return const [];
      });
      addTearDown(harness.dispose);

      expect(await harness.gateway.captionLengthMax(), 1024);
      expect(await harness.gateway.captionLengthMax(), 1024);
      expect(harness.transport.requestsOfType('getOption'), hasLength(1));
    });

    test('prepareTdlibMessageForTransfer decodes TDLib data payload', () {
      final raw = Uint8List.fromList([10, 20, 30, 40, 50]);
      final prepared = prepareTdlibMessageForTransfer({
        '@type': 'data',
        'data': base64Encode(raw),
      });
      final data = prepared['data'];
      expect(data, isA<TransferableTypedData>());
      expect((data as TransferableTypedData).materialize().asUint8List(), raw);
    });

    test(
        'stopped download with can_be_deleted false aborts and refreshes message',
        () async {
      final expected = Uint8List.fromList([9, 8, 7, 6]);
      var refreshed = false;
      final harness = _Harness.make((request) {
        switch (request['@type']) {
          case 'getRemoteFile':
            return [
              _file(
                id: 71,
                remoteId: 'remote-stop',
                size: 4,
                prefix: 0,
                downloadingDone: false,
                downloadingActive: true,
                canBeDeleted: false,
              ),
            ];
          case 'downloadFile':
            final localId = request['file_id'] as int;
            if (localId == 71) {
              return [
                _updateFile(
                  _file(
                    id: 71,
                    remoteId: 'remote-stop',
                    size: 4,
                    prefix: 0,
                    downloadingDone: false,
                    downloadingActive: false,
                    canBeDeleted: false,
                  ),
                ),
                _file(
                  id: 71,
                  remoteId: 'remote-stop',
                  size: 4,
                  prefix: 0,
                  downloadingDone: false,
                  downloadingActive: false,
                  canBeDeleted: false,
                ),
              ];
            }
            return [
              _file(
                id: localId,
                remoteId: 'remote-stop',
                size: 4,
                prefix: 4,
                downloadingDone: true,
                canBeDeleted: true,
              ),
            ];
          case 'getMessage':
            refreshed = true;
            return [
              _documentMessage(
                id: 8801,
                localId: 72,
                caption: _captionFor(1),
                remoteId: 'remote-stop',
                size: 4,
              ),
            ];
          case 'readFilePart':
            return [_filePart(expected)];
          default:
            return const [];
        }
      });
      addTearDown(harness.dispose);

      final bytes = await harness.gateway.downloadRangeWithOptions(
        'remote-stop',
        0,
        4,
        options: const DownloadRangeOptions(
          chatId: '$_chatId',
          messageId: 8801,
          partSize: 4,
        ),
      );
      expect(bytes, expected);
      expect(refreshed, isTrue);
    });
  });
}

Map<String, dynamic> _historyEntry(int id) {
  var caption = 'plain caption $id';
  if (id == 199) caption = _captionFor(2);
  if (id == 150) caption = _captionFor(1);
  if (id == 180) caption = _captionFor(1, uploadId: _otherUploadId);
  if (id == 170) caption = 'o1:garbage';
  return _documentMessage(
    id: id,
    localId: 9000 + id,
    caption: caption,
    remoteId: 'remote-$id',
    uniqueId: 'unique-$id',
  );
}

List<Map<String, dynamic>> _metadataHistory(
  List<Uint8List> stored,
  List<int> localIds,
) {
  final foreignPart = _documentMessage(
    id: 9999,
    localId: 4242,
    caption: _captionFor(1),
    remoteId: 'part-remote',
    size: 99,
  );
  return [
    foreignPart,
    for (var i = stored.length - 1; i >= 0; i--)
      _documentMessage(
        id: 6001 + i,
        localId: localIds[i],
        caption: '',
        fileName: 'orbit-meta-legacy-${i + 1}.bin',
        remoteId: 'meta-remote-${i + 1}',
        size: stored[i].length,
      ),
  ];
}
