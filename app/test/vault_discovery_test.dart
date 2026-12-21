import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/telegram_gateway/metadata_gateway_tdlib.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';
import 'package:orbit/telegram_gateway/tdlib_gateway.dart';
import 'package:orbit/telegram_gateway/tdlib_transport.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_environment.dart';

import 'sqlcipher_host.dart';

({int blockSize, int blockCount}) _blockInfo({
  required int partNumber,
  required int partCount,
  required int partSize,
}) =>
    (blockSize: 262144, blockCount: 1);

VaultSession _session(int seed) => VaultSession.fromMasterKey(
      Uint8List.fromList(List<int>.generate(32, (i) => seed + i)),
    );

Map<String, dynamic> _error(int code, String message) =>
    {'@type': 'error', 'code': code, 'message': message};

Map<String, dynamic> _file({
  required int id,
  required int size,
}) {
  return {
    '@type': 'file',
    'id': id,
    'size': size,
    'expected_size': size,
    'local': {
      '@type': 'localFile',
      'downloaded_size': size,
      'downloaded_prefix_size': size,
      'is_downloading_completed': true,
      'is_downloading_active': false,
    },
    'remote': {
      '@type': 'remoteFile',
      'id': 'remote-$id',
      'unique_id': 'unique-$id',
      'is_uploading_completed': true,
      'is_downloading_completed': true,
    },
  };
}

Map<String, dynamic> _chatJson({
  required int id,
  required int order,
  String title = 'Orbit Vault',
  bool isChannel = true,
}) {
  return {
    '@type': 'chat',
    'id': id,
    'title': title,
    'type': {
      '@type': 'chatTypeSupergroup',
      'supergroup_id': id,
      'is_channel': isChannel,
    },
    'positions': [
      {
        'list': {'@type': 'chatListMain'},
        'order': order,
        'is_pinned': false,
      },
    ],
  };
}

/// Scripted TDLib answers for discovery and metadata trial loads. Chat
/// list pages are served in queue order, as the sequential paging loop
/// asks for them. Metadata documents are served per chat.
class _Script {
  _Script({
    Map<int, Map<String, dynamic>>? chats,
    List<List<int>>? chatPages,
    Map<int, List<Uint8List>>? metadataByChat,
    List<int>? searchChatIds,
    this.createdChatId = 999,
    this.failGetChats = false,
  })  : chats = chats ?? const {},
        searchChatIds = searchChatIds ?? const [],
        chatPages = [
          for (final page in chatPages ?? const []) [...page]
        ],
        metadataByChat = metadataByChat ?? const {} {
    var nextLocalId = 5000;
    for (final entry in this.metadataByChat.entries) {
      for (var i = 0; i < entry.value.length; i++) {
        final localId = ++nextLocalId;
        localIdByChatMessage['${entry.key}:$i'] = localId;
        bytesByLocalId[localId] = entry.value[i];
      }
    }
  }

  final Map<int, Map<String, dynamic>> chats;
  final List<List<int>> chatPages;
  final Map<int, List<Uint8List>> metadataByChat;
  final List<int> searchChatIds;
  final int createdChatId;
  final bool failGetChats;
  final Map<String, int> localIdByChatMessage = {};
  final Map<int, Uint8List> bytesByLocalId = {};

  List<Map<String, dynamic>> respond(Map<String, dynamic> request) {
    switch (request['@type']) {
      case 'searchChats':
      case 'searchChatsOnServer':
        return [
          {
            '@type': 'chats',
            'total_count': searchChatIds.length,
            'chat_ids': searchChatIds,
          },
        ];
      case 'getChats':
        return _chatsPage();
      case 'getChat':
        return _chat(request['chat_id'] as int);
      case 'getChatHistory':
        return _history(request);
      case 'downloadFile':
        return _download(request['file_id'] as int);
      case 'getFileDownloadedPrefixSize':
        return _prefixSize(request['file_id'] as int);
      case 'readFilePart':
        return _readPart(request);
      case 'cancelDownloadFile':
        return const [];
      case 'createNewSupergroupChat':
        return [
          {'@type': 'chat', 'id': createdChatId, 'title': 'Orbit Vault'},
        ];
      default:
        return const [];
    }
  }

  List<Map<String, dynamic>> _chatsPage() {
    if (failGetChats) return [_error(500, 'chat list unavailable')];
    final page = chatPages.isEmpty ? const <int>[] : chatPages.removeAt(0);
    return [
      {
        '@type': 'chats',
        'total_count': page.length,
        'chat_ids': page,
      },
    ];
  }

  List<Map<String, dynamic>> _chat(int chatId) {
    final chat = chats[chatId];
    return chat == null ? [_error(404, 'unknown chat')] : [chat];
  }

  List<Map<String, dynamic>> _history(Map<String, dynamic> request) {
    final chatId = request['chat_id'] as int;
    if ((request['from_message_id'] as int) != 0) {
      return [
        {'@type': 'messages', 'messages': const <Object>[]},
      ];
    }
    final messages = metadataByChat[chatId] ?? const <Uint8List>[];
    return [
      {
        '@type': 'messages',
        'messages': [
          for (var i = messages.length - 1; i >= 0; i--)
            _documentMessage(
              chatId: chatId,
              index: i,
              bytes: messages[i],
            ),
        ],
      },
    ];
  }

  Map<String, dynamic> _documentMessage({
    required int chatId,
    required int index,
    required Uint8List bytes,
  }) {
    final localId = localIdByChatMessage['$chatId:$index']!;
    final file = _file(id: localId, size: bytes.length);
    final document = <String, dynamic>{
      '@type': 'document',
      'file_name': 'orbit-meta-legacy.bin',
      'mime_type': 'application/octet-stream',
      'document': file,
    };
    return {
      '@type': 'message',
      'id': 8000 + localId,
      'chat_id': chatId,
      'content': {
        '@type': 'messageDocument',
        'document': document,
        'caption': {
          '@type': 'formattedText',
          'text': '',
          'entities': <Object>[],
        },
      },
    };
  }

  List<Map<String, dynamic>> _download(int localId) {
    final bytes = bytesByLocalId[localId];
    if (bytes == null) return [_error(404, 'unknown file')];
    return [_file(id: localId, size: bytes.length)];
  }

  List<Map<String, dynamic>> _prefixSize(int localId) {
    return [
      {
        '@type': 'fileDownloadedPrefixSize',
        'downloaded_prefix_size': bytesByLocalId[localId]?.length ?? 0,
      },
    ];
  }

  List<Map<String, dynamic>> _readPart(Map<String, dynamic> request) {
    final bytes = bytesByLocalId[request['file_id'] as int];
    if (bytes == null) return [_error(404, 'unknown file')];
    final offset = request['offset'] as int;
    final count = request['count'] as int;
    return [
      {
        '@type': 'filePart',
        'data': base64Encode(bytes.sublist(offset, offset + count)),
      },
    ];
  }
}

/// Records sent requests and delivers scripted responses to the router,
/// echoing `@extra` on responses like a real TDLib client would.
class _ScriptedTransport implements TdlibTransport {
  _ScriptedTransport(this.script);

  final _Script script;
  UpdateRouter? router;
  final List<Map<String, dynamic>> sent = [];

  bool get isAvailable => true;

  List<Map<String, dynamic>> requestsOfType(String type) => [
        for (final request in sent)
          if (request['@type'] == type) request,
      ];

  @override
  void send(String request) {
    final decoded = jsonDecode(request) as Map<String, dynamic>;
    sent.add(decoded);
    for (final output in script.respond(decoded)) {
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
  void close() {}
}

class _Harness {
  _Harness.make(this.script) {
    transport = _ScriptedTransport(script);
    router = UpdateRouter(
      const Stream<Map<String, dynamic>>.empty(),
      sender: (request) => transport.send(jsonEncode(request)),
    );
    transport.router = router;
    tempDir = Directory.systemTemp.createTempSync('orbit-discovery-test-');
  }

  final _Script script;
  late final _ScriptedTransport transport;
  late final UpdateRouter router;
  late final Directory tempDir;

  TdlibGateway gatewayFor(VaultSession session, {String? vaultChatId}) {
    return TdlibGateway(
      router: router,
      vaultId: session.vaultId,
      metadataKey: session.metadataKey,
      tempDirectory: tempDir,
      blockInfoFor: _blockInfo,
      vaultChatId: vaultChatId,
      downloadTimeout: const Duration(seconds: 5),
      pollInterval: const Duration(milliseconds: 10),
    );
  }

  Future<void> dispose() async {
    await router.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  }
}

class _RecordingMetadataGateway implements MetadataGateway {
  final List<Uint8List> messages = [];

  @override
  Future<void> postMessage(List<int> bytes) async {
    messages.add(Uint8List.fromList(bytes));
  }

  @override
  Future<List<Uint8List>> loadMessages() async =>
      [for (final message in messages) Uint8List.fromList(message)];
}

Future<Uint8List> _opMessageFor(VaultSession session) async {
  final recorder = _RecordingMetadataGateway();
  final sync = MetadataSync(
    gateway: recorder,
    metadataKey: session.metadataKey,
    snapshotKey: session.snapshotKey,
    vaultId: session.vaultId,
  );
  await sync.appendOp(
    const OrbitOp(
      id: 'op-1',
      clock: HybridClock(
        physicalMillis: 1800000000000,
        counter: 0,
        deviceId: 'discovery-test',
      ),
      deviceId: 'discovery-test',
      kind: OpKind.createFolder,
      nodeId: 'node-1',
      name: 'Folder',
    ),
  );
  return recorder.messages.single;
}

void main() {
  ensureHostSqlCipherForTests();

  group('TdlibGateway.listVaultChannelCandidates', () {
    test('pages the main list and keeps only vault channels', () async {
      final harness = _Harness.make(
        _Script(
          chats: {
            111: _chatJson(id: 111, order: 104),
            222: _chatJson(id: 222, order: 103, isChannel: false),
            333: _chatJson(id: 333, order: 102),
            444: _chatJson(id: 444, order: 101, title: 'Other Vault'),
          },
          chatPages: [
            [111, 222],
            [333, 444],
          ],
        ),
      );
      addTearDown(harness.dispose);

      final candidates = await harness
          .gatewayFor(_session(7))
          .listVaultChannelCandidates(pageLimit: 2);

      expect(candidates, ['111', '333']);
      final chatLists = harness.transport.requestsOfType('getChats');
      expect(chatLists, hasLength(3));
      expect(chatLists.first['chat_list'], {'@type': 'chatListMain'});
      expect(chatLists.first['limit'], 2);
      expect(chatLists.first['offset_order'], 0);
      expect(chatLists.first['offset_chat_id'], 0);
      expect(chatLists[1]['offset_chat_id'], 222);
      expect(chatLists[1]['offset_order'], 103);
    });

    test('a getChats failure throws GatewayFailure', () async {
      final harness = _Harness.make(_Script(failGetChats: true));
      addTearDown(harness.dispose);

      await expectLater(
        harness.gatewayFor(_session(7)).listVaultChannelCandidates(),
        throwsA(isA<GatewayFailure>()),
      );
    });

    test(
        'findVaultChannelCandidates accumulates search hits and the main list scan',
        () async {
      final harness = _Harness.make(
        _Script(
          chats: {
            555: _chatJson(id: 555, order: 100),
            556: _chatJson(id: 556, order: 99, title: 'Other Vault'),
            777: _chatJson(id: 777, order: 98),
          },
          searchChatIds: const [555, 556],
          chatPages: const [
            [777],
          ],
        ),
      );
      addTearDown(harness.dispose);

      final ids =
          await harness.gatewayFor(_session(11)).findVaultChannelCandidates();

      expect(ids, ['555', '777']);
      expect(harness.transport.requestsOfType('searchChats'), hasLength(1));
      expect(
        harness.transport.requestsOfType('searchChatsOnServer'),
        hasLength(1),
      );
      expect(harness.transport.requestsOfType('getChats'), hasLength(1));
    });

    test('findVaultChannelCandidates falls back to main list scan', () async {
      final harness = _Harness.make(
        _Script(
          chats: {777: _chatJson(id: 777, order: 100)},
          chatPages: const [
            [777],
          ],
        ),
      );
      addTearDown(harness.dispose);

      final ids =
          await harness.gatewayFor(_session(12)).findVaultChannelCandidates();

      expect(ids, ['777']);
      expect(harness.transport.requestsOfType('searchChats'), hasLength(1));
      expect(
        harness.transport.requestsOfType('searchChatsOnServer'),
        hasLength(1),
      );
      expect(harness.transport.requestsOfType('getChats'), hasLength(1));
    });
  });

  group('VaultEnvironment trial restore', () {
    Future<Directory> tempSupport() async {
      final support = await Directory.systemTemp.createTemp('orbit-disc-');
      addTearDown(() {
        if (support.existsSync()) support.deleteSync(recursive: true);
      });
      return support;
    }

    Future<InMemoryTelegramCredentialStore> telegramStore({
      String? chatId,
    }) async {
      final store = InMemoryTelegramCredentialStore();
      await store.saveCredentials(
        apiId: 4242,
        apiHash: 'hash',
        chatId: chatId,
        backend: vaultBackendTelegram,
      );
      return store;
    }

    Future<VaultEnvironment> openWith(
      _Harness harness, {
      required Directory support,
      required VaultSession session,
      required InMemoryTelegramCredentialStore store,
      required List<String> metadataChatIds,
      List<String?>? openerChatIds,
      VaultOpenIntent intent = VaultOpenIntent.reopen,
    }) {
      return VaultEnvironment.open(
        support: support,
        session: session,
        credentialStore: store,
        intent: intent,
        telegramEnvironmentOpener: ({
          required support,
          required session,
          required root,
          required credentials,
          required chatId,
        }) async {
          openerChatIds?.add(chatId);
          return TelegramGatewayBundle(
            gateway: harness.gatewayFor(session, vaultChatId: chatId),
            buildMetadata: (resolvedChatId) {
              metadataChatIds.add(resolvedChatId);
              return TdlibMetadataGateway(
                router: harness.router,
                vaultChatId: resolvedChatId,
                tempDirectory: harness.tempDir,
                downloadTimeout: const Duration(seconds: 5),
                pollInterval: const Duration(milliseconds: 10),
              );
            },
          );
        },
      );
    }

    test('first candidate fails auth, second decrypts and is persisted',
        () async {
      final support = await tempSupport();
      final session = _session(7);
      final harness = _Harness.make(
        _Script(
          chats: {
            111: _chatJson(id: 111, order: 30),
            222: _chatJson(id: 222, order: 20),
          },
          chatPages: [
            [111, 222],
          ],
          metadataByChat: {
            111: [await _opMessageFor(_session(99))],
            222: [await _opMessageFor(session)],
          },
        ),
      );
      addTearDown(harness.dispose);
      final store = await telegramStore();
      final metadataChatIds = <String>[];

      final env = await openWith(
        harness,
        support: support,
        session: session,
        store: store,
        metadataChatIds: metadataChatIds,
      );
      addTearDown(env.close);

      expect(await store.readChatId(), '222');
      expect(metadataChatIds.last, '222');
      expect(
        harness.transport.requestsOfType('createNewSupergroupChat'),
        isEmpty,
      );
      final historyChats = [
        for (final request
            in harness.transport.requestsOfType('getChatHistory'))
          request['chat_id'],
      ];
      expect(historyChats, containsAll(<Object>[111, 222]));
      expect(historyChats.indexOf(111), lessThan(historyChats.indexOf(222)));

      // The part gateway adopted the discovered channel, so part history
      // reads from 222 without a stored chat id ever reaching it.
      await (env.gateway as TdlibGateway).listPartRefs('any-upload');
      final lastHistory =
          harness.transport.requestsOfType('getChatHistory').last;
      expect(lastHistory['chat_id'], 222);
    }, skip: hostSqlCipherSkipReason);

    test('an empty candidate never wins over a decrypting vault', () async {
      final support = await tempSupport();
      final session = _session(7);
      final harness = _Harness.make(
        _Script(
          chats: {
            111: _chatJson(id: 111, order: 30),
            222: _chatJson(id: 222, order: 20),
          },
          chatPages: [
            [111, 222],
          ],
          metadataByChat: {
            222: [await _opMessageFor(session)],
          },
        ),
      );
      addTearDown(harness.dispose);
      final store = await telegramStore();
      final metadataChatIds = <String>[];

      final env = await openWith(
        harness,
        support: support,
        session: session,
        store: store,
        metadataChatIds: metadataChatIds,
      );
      addTearDown(env.close);

      expect(await store.readChatId(), '222');
      expect(metadataChatIds.last, '222');
    }, skip: hostSqlCipherSkipReason);

    test('createNew intent provisions without trial-decrypting candidates',
        () async {
      final support = await tempSupport();
      final session = _session(7);
      final harness = _Harness.make(
        _Script(
          chats: {
            111: _chatJson(id: 111, order: 30),
          },
          chatPages: [
            [111],
          ],
          metadataByChat: {
            111: [await _opMessageFor(_session(99))],
          },
          createdChatId: 999,
        ),
      );
      addTearDown(harness.dispose);
      final store = await telegramStore();
      final metadataChatIds = <String>[];

      final env = await openWith(
        harness,
        support: support,
        session: session,
        store: store,
        metadataChatIds: metadataChatIds,
        intent: VaultOpenIntent.createNew,
      );
      addTearDown(env.close);

      expect(
        harness.transport.requestsOfType('createNewSupergroupChat'),
        hasLength(1),
      );
      expect(await store.readChatId(), '999');
      expect(metadataChatIds, ['999']);
    }, skip: hostSqlCipherSkipReason);

    test('a stored chat id that fails auth falls back to a discovered channel',
        () async {
      final support = await tempSupport();
      final session = _session(7);
      final harness = _Harness.make(
        _Script(
          chats: {
            111: _chatJson(id: 111, order: 30),
            222: _chatJson(id: 222, order: 20),
          },
          chatPages: [
            [111, 222],
          ],
          metadataByChat: {
            111: [await _opMessageFor(_session(99))],
            222: [await _opMessageFor(session)],
          },
        ),
      );
      addTearDown(harness.dispose);
      final store = await telegramStore(chatId: '111');
      final metadataChatIds = <String>[];

      final env = await openWith(
        harness,
        support: support,
        session: session,
        store: store,
        metadataChatIds: metadataChatIds,
      );
      addTearDown(env.close);

      expect(await store.readChatId(), '222');
      expect(metadataChatIds.last, '222');
      expect(
        harness.transport.requestsOfType('createNewSupergroupChat'),
        isEmpty,
      );
    }, skip: hostSqlCipherSkipReason);

    test('a stored chat id skips discovery entirely', () async {
      final support = await tempSupport();
      final session = _session(7);
      final harness = _Harness.make(_Script(failGetChats: true));
      addTearDown(harness.dispose);
      final store = await telegramStore(chatId: '555');
      final metadataChatIds = <String>[];
      final openerChatIds = <String?>[];

      final env = await openWith(
        harness,
        support: support,
        session: session,
        store: store,
        metadataChatIds: metadataChatIds,
        openerChatIds: openerChatIds,
      );
      addTearDown(env.close);

      expect(openerChatIds, ['555']);
      expect(metadataChatIds, ['555']);
      expect(harness.transport.requestsOfType('getChats'), isEmpty);
      expect(
        harness.transport.requestsOfType('createNewSupergroupChat'),
        isEmpty,
      );
    }, skip: hostSqlCipherSkipReason);
  });
}
