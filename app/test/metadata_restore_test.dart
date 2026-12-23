import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';

const _deviceA = 'device-a';
const _blockSize = 16 * 1024;
const _fileSize = 200 * 1024;

void main() {
  test('fresh install rebuilds the vault from its phrase and the channel',
      () async {
    final dbA = OrbitDatabase.memory();
    final dbB = OrbitDatabase.memory();
    addTearDown(() async {
      await dbA.close();
      await dbB.close();
    });

    final masterKey = generateMasterKey(random: Random(11));
    final phrase = encodePhrase(masterKey);
    final sessionA = VaultSession.fromMasterKey(decodePhrase(phrase));

    final fakeGateway = FakeGateway();
    final metadata = InMemoryMetadataGateway();
    final syncA = MetadataSync(
      gateway: metadata,
      metadataKey: sessionA.metadataKey,
      snapshotKey: sessionA.snapshotKey,
      vaultId: 'vault-1',
      random: Random(22),
    );

    var tick = 0;
    HybridClock clock() {
      tick++;
      return HybridClock(
        physicalMillis: 1700000000000 + tick,
        counter: tick,
        deviceId: _deviceA,
      );
    }

    const photosId = 'node-photos-0123456789abcdef';
    const cameraId = 'node-camera-0123456789abcdef';
    final photosClock = clock();
    final cameraClock = clock();

    final photos = OrbitNode(
      id: photosId,
      parentId: null,
      name: 'Photos',
      kind: NodeKind.folder,
      createdClock: photosClock,
      updatedClock: photosClock,
    );
    final camera = OrbitNode(
      id: cameraId,
      parentId: photosId,
      name: 'camera.bin',
      kind: NodeKind.fileNode,
      createdClock: cameraClock,
      updatedClock: cameraClock,
    );
    await dbA.saveNode(photos);
    await dbA.saveNode(camera);

    final plainRandom = Random(44);
    final plain = Uint8List.fromList(
      [for (var i = 0; i < _fileSize; i++) plainRandom.nextInt(256)],
    );
    final upload = await uploadFile(
      plaintext: plain,
      fileKey: generateMasterKey(random: Random(33)),
      wrappingKey: sessionA.filewrapKey,
      dedupSecret: sessionA.dedupKey,
      blockSize: _blockSize,
      partBlockCount: 4,
      uploadId: 'upload-1',
      nodeId: cameraId,
      gateway: fakeGateway,
      clockFactory: clock,
    );
    await dbA.saveVersion(upload.version, upload.parts);

    await syncA.appendOp(
      OrbitOp(
        id: 'op-photos',
        clock: photosClock,
        deviceId: _deviceA,
        kind: OpKind.createFolder,
        nodeId: photosId,
        name: 'Photos',
      ),
    );
    await syncA.appendOp(
      OrbitOp(
        id: 'op-camera',
        clock: cameraClock,
        deviceId: _deviceA,
        kind: OpKind.putVersion,
        nodeId: cameraId,
        name: 'camera.bin',
        parentId: photosId,
        versionId: upload.version.id,
      ),
    );
    await syncA.saveSnapshot(
      VaultSnapshot(
        nodes: await dbA.allNodes(),
        versions: await dbA.allVersionsWithParts(),
        opCount: 2,
      ),
    );

    final rawMessages = await metadata.loadMessages();
    expect(rawMessages, hasLength(3));
    for (final message in rawMessages) {
      final raw = latin1.decode(message);
      expect(raw, isNot(contains('camera.bin')));
      expect(raw, isNot(contains('Photos')));
    }

    // Fresh install path: phrase -> master key -> session -> channel.
    final sessionB = VaultSession.fromMasterKey(decodePhrase(phrase));
    final syncB = MetadataSync(
      gateway: metadata,
      metadataKey: sessionB.metadataKey,
      snapshotKey: sessionB.snapshotKey,
      vaultId: 'vault-1',
      random: Random(55),
    );
    final ops = await syncB.loadOps();
    expect(ops, hasLength(2));
    expect(
      ops.map((op) => op.nodeId).toSet(),
      {photosId, cameraId},
    );
    final snapshot = await syncB.loadLatestSnapshot();
    expect(snapshot, isNotNull);
    expect(snapshot!.versions.single.parts, hasLength(upload.parts.length));

    final result = await syncB.restoreInto(dbB);
    expect(result.nodes, 2);
    expect(result.versions, 1);
    expect(result.ops, 2);

    final root = await dbB.childrenOf(null);
    expect(root.map((row) => row.id), [photosId]);
    expect(root.single.name, 'Photos');
    final children = await dbB.childrenOf(photosId);
    expect(children.map((row) => row.id), [cameraId]);
    expect(children.single.name, 'camera.bin');

    final stored = await dbB.versionWithParts(upload.version.id);
    expect(stored, isNotNull);
    expect(stored!.version.size, plain.length);
    expect(
      stored.parts.map((part) => part.remoteFileId),
      upload.parts.map((part) => part.remoteFileId),
    );
    final restoredFileKey = unwrapFileKey(
      sessionB.filewrapKey,
      stored.version.wrappedFileKey,
    );
    final reassembled = await reassemble(
      parts: stored.parts,
      version: stored.version,
      fileKey: restoredFileKey,
      gateway: fakeGateway,
    );
    expect(reassembled, plain);

    // A second restore converges instead of duplicating rows.
    await syncB.restoreInto(dbB);
    expect(await dbB.childrenOf(null), hasLength(1));
    expect(await dbB.childrenOf(photosId), hasLength(1));
  });

  test('snapshot state survives replaying only later ops', () async {
    final dbA = OrbitDatabase.memory();
    final dbB = OrbitDatabase.memory();
    addTearDown(() async {
      await dbA.close();
      await dbB.close();
    });

    final masterKey = generateMasterKey(random: Random(101));
    final session = VaultSession.fromMasterKey(masterKey);
    final metadata = InMemoryMetadataGateway();
    final syncA = MetadataSync(
      gateway: metadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: 'vault-2',
      random: Random(102),
    );

    var tick = 0;
    HybridClock clock() {
      tick++;
      return HybridClock(
        physicalMillis: 1700000100000 + tick,
        counter: tick,
        deviceId: 'device-a',
      );
    }

    final firstClock = clock();
    final secondClock = clock();
    final first = OrbitNode(
      id: 'node-first',
      parentId: null,
      name: 'First',
      kind: NodeKind.folder,
      createdClock: firstClock,
      updatedClock: firstClock,
    );
    final second = OrbitNode(
      id: 'node-second',
      parentId: null,
      name: 'Second',
      kind: NodeKind.folder,
      createdClock: secondClock,
      updatedClock: secondClock,
    );
    await dbA.saveNode(first);
    await dbA.saveNode(second);
    await syncA.appendOp(
      OrbitOp(
        id: 'op-first',
        clock: firstClock,
        deviceId: 'device-a',
        kind: OpKind.createFolder,
        nodeId: first.id,
        name: first.name,
      ),
    );
    await syncA.appendOp(
      OrbitOp(
        id: 'op-second',
        clock: secondClock,
        deviceId: 'device-a',
        kind: OpKind.createFolder,
        nodeId: second.id,
        name: second.name,
      ),
    );
    await syncA.saveSnapshot(
      VaultSnapshot(
        nodes: await dbA.allNodes(),
        versions: const [],
        opCount: 2,
      ),
    );
    final renameClock = clock();
    await syncA.appendOp(
      OrbitOp(
        id: 'op-rename-second',
        clock: renameClock,
        deviceId: 'device-a',
        kind: OpKind.rename,
        nodeId: second.id,
        name: 'Second renamed',
      ),
    );

    final result = await syncA.restoreInto(dbB);
    expect(result.nodes, 2);
    final restored = await dbB.allNodes();
    expect(restored.map((node) => node.id).toSet(), {first.id, second.id});
    expect(
      restored.singleWhere((node) => node.id == second.id).name,
      'Second renamed',
    );
  });

  test('an empty gateway restore reports foundNothing', () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(201)));
    final sync = MetadataSync(
      gateway: InMemoryMetadataGateway(),
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: 'vault-empty',
    );

    final result = await sync.restoreInto(db);

    expect(result.ops, 0);
    expect(result.hasSnapshot, isFalse);
    expect(result.foundNothing, isTrue);
  });

  test('a snapshot-only restore is not foundNothing', () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(202)));
    final metadata = InMemoryMetadataGateway();
    final sync = MetadataSync(
      gateway: metadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: 'vault-snapshot-only',
    );
    await sync.saveSnapshot(
      const VaultSnapshot(nodes: [], versions: [], opCount: 0),
    );

    final result = await sync.restoreInto(db);

    expect(result.ops, 0);
    expect(result.hasSnapshot, isTrue);
    expect(result.foundNothing, isFalse);
  });

  test('loadSummary reads gateway messages only once', () async {
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(301)));
    final inner = InMemoryMetadataGateway();
    var loads = 0;
    final counting = _CountingLoadGateway(inner, () => loads++);
    final sync = MetadataSync(
      gateway: counting,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: 'vault-summary',
    );
    await sync.appendOp(
      const OrbitOp(
        id: 'op-1',
        clock: HybridClock(
          physicalMillis: 1700000000001,
          counter: 1,
          deviceId: 'dev-1',
        ),
        deviceId: 'dev-1',
        kind: OpKind.createFolder,
        nodeId: 'n-1',
        name: 'Docs',
      ),
    );
    await sync.saveSnapshot(
      const VaultSnapshot(nodes: [], versions: [], opCount: 1),
    );

    final summary = await sync.loadSummary();
    expect(loads, 1);
    expect(summary.ops, hasLength(1));
    expect(summary.latestSnapshot, isNotNull);
  });

  test('snapshot decoding rejects out-of-bounds geometry and key length',
      () async {
    final session =
        VaultSession.fromMasterKey(generateMasterKey(random: Random(302)));
    const vaultId = 'vault-bounds';
    final aad = Uint8List.fromList([
      ...utf8.encode(vaultId),
      metadataFormatVersion,
    ]);
    const cipher = DartXchacha20.poly1305Aead();

    Future<void> expectRejected(Map<String, Object?> payload) async {
      final gw = InMemoryMetadataGateway();
      final box = cipher.encryptSync(
        utf8.encode(jsonEncode(payload)),
        secretKey: SecretKeyData(session.snapshotKey),
        nonce: List<int>.filled(metadataNonceLength, 1),
        aad: aad,
      );
      await gw.postMessage(box.concatenation());
      final sync = MetadataSync(
        gateway: gw,
        metadataKey: session.metadataKey,
        snapshotKey: session.snapshotKey,
        vaultId: vaultId,
      );
      await expectLater(
        sync.loadSummary(),
        throwsA(isA<MetadataFormatError>()),
      );
    }

    Map<String, Object?> versionJson({
      int size = 10,
      int block = 16,
      int partBlock = 1,
      int total = 1,
      int keyLen = 72,
    }) =>
        {
          't': 'snapshot',
          'opCount': 0,
          'nodes': const <Object?>[],
          'versions': [
            {
              'id': 'v1',
              'node': 'n1',
              'size': size,
              'block': block,
              'partBlock': partBlock,
              'total': total,
              'key': base64Encode(Uint8List(keyLen)),
              'dedup': 'abc',
              'clock': [1, 0, 'd'],
              'parts': const <Object?>[],
            },
          ],
        };

    await expectRejected({
      't': 'snapshot',
      'opCount': -1,
      'nodes': const <Object?>[],
      'versions': const <Object?>[],
    });
    await expectRejected(versionJson(size: -1));
    await expectRejected(versionJson(block: 0));
    await expectRejected(versionJson(partBlock: 0));
    await expectRejected(versionJson(total: 0));
    await expectRejected(versionJson(keyLen: 32));
    await expectRejected(versionJson(keyLen: 56));
  });
}

class _CountingLoadGateway implements MetadataGateway {
  _CountingLoadGateway(this._inner, this._onLoad);

  final MetadataGateway _inner;
  final void Function() _onLoad;

  @override
  Future<void> postMessage(List<int> bytes) => _inner.postMessage(bytes);

  @override
  Future<List<Uint8List>> loadMessages() {
    _onLoad();
    return _inner.loadMessages();
  }
}
