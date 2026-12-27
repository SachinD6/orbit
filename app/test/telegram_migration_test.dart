import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/telegram_migration.dart';
import 'package:orbit/vault/vault_environment.dart';
import 'package:orbit/vault/vault_service.dart';

import 'sqlcipher_host.dart';

class _RecordingGateway implements TelegramGateway {
  _RecordingGateway(this.inner);

  final FakeGateway inner;
  final List<({String uploadId, int partNumber, int partCount, int size})>
      sends = [];

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    final ref = await inner.sendPart(uploadId, partNumber, partCount, bytes);
    sends.add(
      (
        uploadId: uploadId,
        partNumber: partNumber,
        partCount: partCount,
        size: bytes.length,
      ),
    );
    return ref;
  }

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) =>
      inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      inner.listPartRefs(uploadId);
}

HybridClock Function() _clock() {
  var tick = 0;
  return () {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'migration-test',
    );
  };
}

Uint8List _bytes(int length, int seed) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = (i * 31 + seed) & 0xff;
  }
  return out;
}

void main() {
  ensureHostSqlCipherForTests();

  test(
      'migrates local encrypted files and metadata to Telegram and recovers on reopen',
      () async {
    final support =
        Directory.systemTemp.createTempSync('orbit-telegram-migration-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(17)));
    final store = InMemoryTelegramCredentialStore();
    await store.saveParityChatId('old-parity');

    final localEnv = await VaultEnvironment.open(
      support: support,
      session: session,
      credentialStore: store,
    );
    final clock = _clock();
    final localVault = VaultService(
      db: localEnv.db,
      gateway: localEnv.gateway,
      metadataGateway: localEnv.metadata,
      session: session,
      clockFactory: clock,
      appDirectory: support,
    );

    final folderId = await localVault.createFolder(null, 'Docs');
    final smallBytes = _bytes(1800, 3);
    final smallNode =
        await localVault.importFile(folderId, 'small.bin', smallBytes);
    final copyNode = await localVault.duplicate(smallNode);
    final bundledA = _bytes(900, 5);
    final bundledB = _bytes(700, 9);
    final bundledNodes = await localVault.importFilesBundled([
      (parentId: folderId, name: 'a.txt', bytes: bundledA),
      (parentId: folderId, name: 'b.txt', bytes: bundledB),
    ]);
    final bigBytes = _bytes(5000, 13);
    final bigUpload = await uploadFile(
      plaintext: bigBytes,
      fileKey: generateMasterKey(random: Random(19)),
      wrappingKey: session.filewrapKey,
      dedupSecret: session.dedupKey,
      blockSize: 1024,
      partBlockCount: 2,
      uploadId: 'multipart-upload',
      nodeId: 'node-big-0123456789abcdef',
      gateway: localEnv.gateway,
      clockFactory: clock,
    );
    expect(bigUpload.parts.length, greaterThan(1));
    final bigNode = await localVault.finalizeImport(
      parentId: null,
      name: 'big.bin',
      version: bigUpload.version,
      parts: bigUpload.parts,
      clock: clock(),
    );

    // Local source is readable before the migration.
    expect(await localVault.readFileBytes(smallNode), smallBytes);
    expect(await localVault.readFileBytes(copyNode), smallBytes);
    expect(await localVault.readFileBytes(bundledNodes[0]), bundledA);
    expect(await localVault.readFileBytes(bundledNodes[1]), bundledB);
    expect(await localVault.readFileBytes(bigNode), bigBytes);

    final oldNodes = await localEnv.db.allNodes();
    final oldVersions = await localEnv.db.allVersionsWithParts();
    final oldBundles = await localEnv.db.allBundles();
    final oldEntries = await localEnv.db.allBundleEntries();
    final oldOps = await localVault.operations();
    final oldMetadataCount =
        (await LocalMetadataGateway(localEnv.root).loadStoredMessages()).length;
    final oldRemoteIds = {
      for (final version in oldVersions)
        for (final part in version.parts) part.remoteFileId,
    };
    final oldPartCount = oldVersions.fold<int>(
      0,
      (total, version) => total + version.parts.length,
    );
    expect(oldRemoteIds.length, lessThan(oldPartCount));

    final target = _RecordingGateway(FakeGateway(chatId: 'tg-chat-1'));
    final metadataByChat = <String, InMemoryMetadataGateway>{};
    InMemoryMetadataGateway metadataFor(String chatId) =>
        metadataByChat.putIfAbsent(chatId, InMemoryMetadataGateway.new);
    var closed = false;
    final openedChatIds = <String?>[];
    Future<TelegramGatewayBundle> opener({
      required Directory support,
      required VaultSession session,
      required Directory root,
      required TelegramAppCredentials credentials,
      required String? chatId,
    }) async {
      openedChatIds.add(chatId);
      if (chatId == null) {
        return TelegramGatewayBundle(
          gateway: target,
          buildMetadata: metadataFor,
          onClose: () async => closed = true,
        );
      }
      return TelegramGatewayBundle(
        gateway: target,
        buildMetadata: metadataFor,
        onClose: () async {},
      );
    }

    final progress = <(int, int)>[];
    final result = await migrateLocalVaultToTelegram(
      session: session,
      db: localEnv.db,
      vaultRoot: localEnv.root,
      localGateway: localEnv.gateway,
      credentialStore: store,
      credentials: const TelegramAppCredentials(
        apiId: 4242,
        apiHash: 'test-hash',
      ),
      environmentOpener: opener,
      support: support,
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(result.chatId, 'tg-chat-1');
    expect(result.partCount, oldRemoteIds.length);
    expect(closed, isTrue);
    expect(openedChatIds, [null]);
    expect(progress.first, (0, oldRemoteIds.length));
    expect(progress.last, (oldRemoteIds.length, oldRemoteIds.length));
    expect(target.sends, hasLength(oldRemoteIds.length));
    expect(
      target.sends.map((send) => send.uploadId).toSet(),
      containsAll(['multipart-upload']),
    );
    expect(await store.readPendingRestore(), isTrue);
    expect(await store.readBackend(), vaultBackendTelegram);
    expect(await store.readChatId(), 'tg-chat-1');
    expect(await store.readParityChatId(), isNull);

    // The local database and files stay untouched until the clean reopen.
    final localEntry =
        oldVersions.firstWhere((v) => v.version.id == bigUpload.version.id);
    expect(
      (await localEnv.db.versionWithParts(localEntry.version.id))!
          .parts
          .every((part) => part.chatId == 'local'),
      isTrue,
    );
    expect(await localVault.readFileBytes(smallNode), smallBytes);
    expect(await localVault.readFileBytes(bigNode), bigBytes);
    final localAfter =
        await LocalMetadataGateway(localEnv.root).loadStoredMessages();
    expect(localAfter, hasLength(oldMetadataCount));
    await localEnv.close();

    final reopened = await VaultEnvironment.open(
      support: support,
      session: session,
      credentialStore: store,
      telegramEnvironmentOpener: opener,
      intent: VaultOpenIntent.reopen,
    );
    addTearDown(reopened.close);

    expect(openedChatIds, [null, 'tg-chat-1']);
    expect(await store.readPendingRestore(), isFalse);
    final restoredMetadata = metadataFor('tg-chat-1');
    expect(
      (await restoredMetadata.loadStoredMessages()).length,
      oldMetadataCount + 1,
    );
    final restoredSync = MetadataSync(
      gateway: restoredMetadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: session.vaultId,
    );
    final snapshot = await restoredSync.loadLatestSnapshot();
    expect(snapshot, isNotNull);
    expect(snapshot!.nodes.map((node) => node.id).toSet(),
        oldNodes.map((node) => node.id).toSet());
    expect(snapshot.versions.map((entry) => entry.version.id).toSet(),
        oldVersions.map((entry) => entry.version.id).toSet());
    expect(snapshot.bundles.map((bundle) => bundle.id).toList(),
        oldBundles.map((bundle) => bundle.id).toList());
    expect(
      snapshot.entries
          .map((entry) =>
              '${entry.versionId}:${entry.bundleId}:${entry.bundleOffset}:${entry.length}')
          .toSet(),
      oldEntries
          .map((entry) =>
              '${entry.versionId}:${entry.bundleId}:${entry.bundleOffset}:${entry.length}')
          .toSet(),
    );
    expect(snapshot.opCount, oldOps.length);
    expect(snapshot.appliedOpIds, oldOps.map((op) => op.id).toList());
    expect(await restoredSync.loadOps(), hasLength(oldOps.length));

    final restoredDbVersions = await reopened.db.allVersionsWithParts();
    expect(restoredDbVersions.map((entry) => entry.version.id).toSet(),
        oldVersions.map((entry) => entry.version.id).toSet());
    for (final entry in restoredDbVersions) {
      for (final part in entry.parts) {
        expect(part.chatId, 'tg-chat-1');
        expect(part.remoteFileId, startsWith('rfile-tg-chat-1-'));
      }
    }

    final restoredVault = VaultService(
      db: reopened.db,
      gateway: reopened.gateway,
      metadataGateway: reopened.metadata,
      session: session,
      clockFactory: clock,
      appDirectory: support,
    );
    expect(await restoredVault.readFileBytes(smallNode), smallBytes);
    expect(await restoredVault.readFileBytes(copyNode), smallBytes);
    expect(await restoredVault.readFileBytes(bundledNodes[0]), bundledA);
    expect(await restoredVault.readFileBytes(bundledNodes[1]), bundledB);
    expect(await restoredVault.readFileBytes(bigNode), bigBytes);
  }, skip: hostSqlCipherSkipReason);

  test('opening a local vault clears a stale pending restore flag', () async {
    final support = Directory.systemTemp.createTempSync('orbit-stale-pending-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(23)));
    final store = InMemoryTelegramCredentialStore();
    await store.setPendingRestore();
    var openerCalled = false;
    Future<TelegramGatewayBundle> opener({
      required Directory support,
      required VaultSession session,
      required Directory root,
      required TelegramAppCredentials credentials,
      required String? chatId,
    }) async {
      openerCalled = true;
      throw StateError('telegram opener should not run');
    }

    final env = await VaultEnvironment.open(
      support: support,
      session: session,
      credentialStore: store,
      telegramEnvironmentOpener: opener,
      intent: VaultOpenIntent.reopen,
    );
    addTearDown(env.close);

    expect(openerCalled, isFalse);
    expect(env.gateway, isA<LocalGateway>());
    expect(await store.readPendingRestore(), isFalse);
  }, skip: hostSqlCipherSkipReason);

  test('pending restore without a clean reopen recovers on next open',
      () async {
    final support =
        Directory.systemTemp.createTempSync('orbit-telegram-recovery-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(29)));
    final store = InMemoryTelegramCredentialStore();
    final localEnv = await VaultEnvironment.open(
      support: support,
      session: session,
      credentialStore: store,
    );
    final clock = _clock();
    final localVault = VaultService(
      db: localEnv.db,
      gateway: localEnv.gateway,
      metadataGateway: localEnv.metadata,
      session: session,
      clockFactory: clock,
      appDirectory: support,
    );
    final bytes = _bytes(1500, 21);
    final node = await localVault.importFile(null, 'note.bin', bytes);
    final oldVersions = await localEnv.db.allVersionsWithParts();
    final oldChatIds = {
      for (final version in oldVersions)
        for (final part in version.parts) part.chatId,
    };
    expect(oldChatIds, {'local'});

    final target = _RecordingGateway(FakeGateway(chatId: 'tg-recover'));
    final metadata = InMemoryMetadataGateway();
    Future<TelegramGatewayBundle> opener({
      required Directory support,
      required VaultSession session,
      required Directory root,
      required TelegramAppCredentials credentials,
      required String? chatId,
    }) async =>
        TelegramGatewayBundle(
          gateway: target,
          buildMetadata: (_) => metadata,
        );
    await migrateLocalVaultToTelegram(
      session: session,
      db: localEnv.db,
      vaultRoot: localEnv.root,
      localGateway: localEnv.gateway,
      credentialStore: store,
      credentials: const TelegramAppCredentials(
        apiId: 4242,
        apiHash: 'test-hash',
      ),
      environmentOpener: opener,
      support: support,
    );
    // Simulate process death before the clean reopen: DB still has local refs.
    final staleDb = await localEnv.db.allVersionsWithParts();
    expect(
      staleDb.every(
        (entry) => entry.parts.every((part) => part.chatId == 'local'),
      ),
      isTrue,
    );
    await localEnv.close();

    final recovered = await VaultEnvironment.open(
      support: support,
      session: session,
      credentialStore: store,
      telegramEnvironmentOpener: opener,
      intent: VaultOpenIntent.reopen,
    );
    addTearDown(recovered.close);

    expect(await store.readPendingRestore(), isFalse);
    final recoveredVersions = await recovered.db.allVersionsWithParts();
    expect(
      recoveredVersions.every(
        (entry) =>
            entry.parts.isNotEmpty &&
            entry.parts.every((part) => part.chatId == 'tg-recover'),
      ),
      isTrue,
    );
    final recoveredVault = VaultService(
      db: recovered.db,
      gateway: recovered.gateway,
      metadataGateway: recovered.metadata,
      session: session,
      clockFactory: clock,
      appDirectory: support,
    );
    expect(await recoveredVault.readFileBytes(node), bytes);
  }, skip: hostSqlCipherSkipReason);

  test('migration ignores Stage-1 pending_upload parts and nodes', () async {
    final support =
        Directory.systemTemp.createTempSync('orbit-telegram-mig-pending-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(37)));
    final store = InMemoryTelegramCredentialStore();
    final localEnv = await VaultEnvironment.open(
      support: support,
      session: session,
      credentialStore: store,
    );
    addTearDown(localEnv.close);
    final clock = _clock();
    final localVault = VaultService(
      db: localEnv.db,
      gateway: localEnv.gateway,
      metadataGateway: localEnv.metadata,
      session: session,
      clockFactory: clock,
      appDirectory: support,
    );
    final syncedNode =
        await localVault.importFile(null, 'synced.bin', _bytes(1000, 3));
    final stageClock = clock();
    await localVault.stageLocalEncryptedBatch([
      (
        nodeId: 'pending-mig-node',
        parentId: null,
        name: 'pending.bin',
        version: FileVersion(
          id: 'version-pending-mig',
          nodeId: 'pending-mig-node',
          size: 256,
          blockSize: importBlockSize,
          partBlockCount: importPartBlockCount,
          totalBlocks: 1,
          wrappedFileKey: generateMasterKey(random: Random(41)),
          dedupHash: 'dedup-pending-mig',
          createdClock: stageClock,
        ),
        jobId: '0123456789abcdef0123456789abcdef',
        clock: stageClock,
        plaintextForThumb: null,
      ),
    ]);

    final target = _RecordingGateway(FakeGateway(chatId: 'tg-skip-pending'));
    final metadata = InMemoryMetadataGateway();
    final result = await migrateLocalVaultToTelegram(
      session: session,
      db: localEnv.db,
      vaultRoot: localEnv.root,
      localGateway: localEnv.gateway,
      credentialStore: store,
      credentials: const TelegramAppCredentials(
        apiId: 4242,
        apiHash: 'test-hash',
      ),
      environmentOpener: ({
        required support,
        required session,
        required root,
        required credentials,
        required chatId,
      }) async =>
          TelegramGatewayBundle(
        gateway: target,
        buildMetadata: (_) => metadata,
      ),
      support: support,
    );

    expect(result.partCount, 1);
    final sync = MetadataSync(
      gateway: metadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: session.vaultId,
    );
    final snapshot = await sync.loadLatestSnapshot();
    expect(snapshot, isNotNull);
    expect(snapshot!.nodes.map((node) => node.id).toSet(), {syncedNode});
    expect(
      snapshot.versions.map((entry) => entry.version.id).toList(),
      hasLength(1),
    );
    expect(
      snapshot.versions.single.parts
          .every((part) => part.chatId != pendingUploadChatId),
      isTrue,
    );
  }, skip: hostSqlCipherSkipReason);
}
