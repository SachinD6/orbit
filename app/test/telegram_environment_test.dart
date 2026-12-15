import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/telegram_gateway/metadata_gateway_tdlib.dart';
import 'package:orbit/telegram_gateway/tdlib_gateway.dart';
import 'package:orbit/telegram_gateway/tdlib_transport.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_environment.dart';
import 'package:path/path.dart' as p;

import 'sqlcipher_host.dart';

class _FakeTelegramGateway implements TelegramGateway {
  _FakeTelegramGateway({this.createError});

  final Object? createError;
  var createCalls = 0;

  @override
  Future<String> createVaultChannel() async {
    createCalls++;
    final error = createError;
    if (error != null) throw error;
    return '888';
  }

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      throw UnimplementedError();

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) =>
      throw UnimplementedError();

  @override
  Future<int> captionLengthMax() async => 1024;

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) async => const [];
}

({int blockSize, int blockCount}) _blockInfo({
  required int partNumber,
  required int partCount,
  required int partSize,
}) =>
    (blockSize: 262144, blockCount: 1);

void main() {
  ensureHostSqlCipherForTests();

  Future<Directory> tempSupport() async {
    final support = await Directory.systemTemp.createTemp('orbit-tg-env-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    return support;
  }

  VaultSession session() =>
      VaultSession.fromMasterKey(generateMasterKey(random: Random(7)));

  test('telegram backend opens tdlib gateways with the stored chat id',
      () async {
    final support = await tempSupport();
    final store = InMemoryTelegramCredentialStore();
    await store.saveCredentials(
      apiId: 4242,
      apiHash: 'hash',
      chatId: '777',
      backend: vaultBackendTelegram,
    );
    final vaultSession = session();
    String? openerChatId;
    String? metadataChatId;
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));

    final env = await VaultEnvironment.open(
      support: support,
      session: vaultSession,
      credentialStore: store,
      telegramEnvironmentOpener: ({
        required support,
        required session,
        required root,
        required credentials,
        required chatId,
      }) async {
        openerChatId = chatId;
        expect(credentials.apiId, 4242);
        final router = UpdateRouter(
          const Stream<Map<String, dynamic>>.empty(),
          sender: (_) {},
        );
        final temp = Directory(p.join(root.path, 'tmp'))
          ..createSync(recursive: true);
        return TelegramGatewayBundle(
          gateway: TdlibGateway(
            router: router,
            vaultId: session.vaultId,
            metadataKey: key,
            tempDirectory: temp,
            blockInfoFor: _blockInfo,
            vaultChatId: chatId,
          ),
          buildMetadata: (resolvedChatId) {
            metadataChatId = resolvedChatId;
            return TdlibMetadataGateway(
              router: router,
              vaultChatId: resolvedChatId,
              tempDirectory: temp,
            );
          },
          onClose: router.close,
        );
      },
    );
    addTearDown(env.close);

    expect(env.gateway, isA<TdlibGateway>());
    expect(env.metadata, isA<TdlibMetadataGateway>());
    expect(openerChatId, '777');
    expect(metadataChatId, '777');
  }, skip: hostSqlCipherSkipReason);

  test('no telegram backend keeps the local gateways', () async {
    final support = await tempSupport();
    final store = InMemoryTelegramCredentialStore();
    var openerCalled = false;

    final env = await VaultEnvironment.open(
      support: support,
      session: session(),
      credentialStore: store,
      telegramEnvironmentOpener: ({
        required support,
        required session,
        required root,
        required credentials,
        required chatId,
      }) async {
        openerCalled = true;
        throw StateError('telegram opener must not run for the local path');
      },
    );
    addTearDown(env.close);

    expect(env.gateway, isA<LocalGateway>());
    expect(env.metadata, isA<LocalMetadataGateway>());
    expect(openerCalled, isFalse);
  }, skip: hostSqlCipherSkipReason);

  test('a missing chat id is provisioned and persisted before metadata',
      () async {
    final support = await tempSupport();
    final store = InMemoryTelegramCredentialStore();
    await store.saveCredentials(
      apiId: 4242,
      apiHash: 'hash',
      backend: vaultBackendTelegram,
    );
    final gateway = _FakeTelegramGateway();
    String? metadataChatId;

    final env = await VaultEnvironment.open(
      support: support,
      session: session(),
      credentialStore: store,
      telegramEnvironmentOpener: ({
        required support,
        required session,
        required root,
        required credentials,
        required chatId,
      }) async {
        expect(chatId, isNull);
        return TelegramGatewayBundle(
          gateway: gateway,
          buildMetadata: (resolvedChatId) {
            metadataChatId = resolvedChatId;
            return InMemoryMetadataGateway();
          },
        );
      },
    );
    addTearDown(env.close);

    expect(gateway.createCalls, 1);
    expect(metadataChatId, '888');
    expect(await store.readChatId(), '888');
  }, skip: hostSqlCipherSkipReason);

  test('provisioning failure propagates and persists no chat id', () async {
    final support = await tempSupport();
    final store = InMemoryTelegramCredentialStore();
    await store.saveCredentials(
      apiId: 4242,
      apiHash: 'hash',
      backend: vaultBackendTelegram,
    );
    final gateway = _FakeTelegramGateway(
      createError: const GatewayFailure('provisioning failed'),
    );

    await expectLater(
      VaultEnvironment.open(
        support: support,
        session: session(),
        credentialStore: store,
        telegramEnvironmentOpener: ({
          required support,
          required session,
          required root,
          required credentials,
          required chatId,
        }) async =>
            TelegramGatewayBundle(
          gateway: gateway,
          buildMetadata: (_) => InMemoryMetadataGateway(),
        ),
      ),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await store.readChatId(), isNull);
  }, skip: hostSqlCipherSkipReason);
}
