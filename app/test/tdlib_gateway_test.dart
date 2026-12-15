import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/metadata_gateway_tdlib.dart';
import 'package:orbit/telegram_gateway/part_envelope.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';
import 'package:orbit/telegram_gateway/tdlib_gateway.dart';
import 'package:orbit/telegram_gateway/tdlib_transport.dart';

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
  bool uploadingDone = false,
  bool downloadingDone = false,
  bool downloadingActive = false,
}) {
  return {
    '@type': 'file',
    'id': id,
    'size': size,
    'expected_size': size,
    'local': {
      '@type': 'localFile',
      'downloaded_size': prefix,
      'downloaded_prefix_size': prefix,
      'is_downloading_completed': downloadingDone,
      'is_downloading_active': downloadingActive,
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
    'file_name': 'part.bin',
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
    Duration downloadTimeout = const Duration(seconds: 5),
  }) {
    final transport = _FakeTransport(responder: responder);
    final router = UpdateRouter(
      const Stream<Map<String, dynamic>>.empty(),
      sender: (request) => transport.send(jsonEncode(request)),
    );
    transport.router = router;
    final tempDir = Directory.systemTemp.createTempSync('orbit-tdlib-test-');
    final gateway = TdlibGateway(
      router: router,
      vaultId: _vaultId,
      metadataKey: _key,
      tempDirectory: tempDir,
      blockInfoFor: _blockInfo,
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
      final location = request['location'] as Map<String, dynamic>;
      expect(location['@type'], 'chatLocation');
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
              {
                '@type': 'fileDownloadedPrefixSize',
                'downloaded_prefix_size': 3
              },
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
      expect(
          harness.transport.requestsOfType('cancelDownloadFile'), hasLength(1));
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
                {
                  '@type': 'fileDownloadedPrefixSize',
                  'downloaded_prefix_size': 0
                },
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
  });

  group('TdlibMetadataGateway', () {
    test('metadata round trip returns messages in posted order', () async {
      final stored = <Uint8List>[];
      final localIds = <int>[];
      final deleteRequests = <Map<String, dynamic>>[];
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
            stored.add(bytes);
            final localId = ++nextLocalId;
            localIds.add(localId);
            return [
              _documentMessage(
                id: 6000 + stored.length,
                localId: localId,
                caption: '',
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
        remoteId: 'meta-remote-${i + 1}',
        size: stored[i].length,
      ),
  ];
}
