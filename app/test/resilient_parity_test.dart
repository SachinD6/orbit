import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/vault/health_scan.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/parity.dart';
import 'package:orbit/vault/resilient_channel.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

class _Harness {
  _Harness({
    required this.root,
    required this.db,
    required this.primary,
    required this.parity,
    required this.metadata,
    required this.session,
    required this.clock,
    required this.service,
  });

  final Directory root;
  final OrbitDatabase db;
  final FakeGateway primary;
  final FakeGateway parity;
  final InMemoryMetadataGateway metadata;
  final VaultSession session;
  final HybridClock Function() clock;
  final VaultService service;
}

Future<_Harness> _harness({FakeGateway? parity}) async {
  final root = Directory.systemTemp.createTempSync('orbit-resilient-');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final primary = FakeGateway(chatId: '-100111');
  final parityGateway = parity ?? FakeGateway(chatId: '-100222');
  final metadata = InMemoryMetadataGateway();
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (i) => i + 1)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'resilient-test',
    );
  }

  final service = VaultService(
    db: db,
    gateway: primary,
    parityGateway: parityGateway,
    metadataGateway: metadata,
    session: session,
    clockFactory: clock,
    vaultRoot: root,
    appDirectory: root,
  );
  return _Harness(
    root: root,
    db: db,
    primary: primary,
    parity: parityGateway,
    metadata: metadata,
    session: session,
    clock: clock,
    service: service,
  );
}

Uint8List _largePlainBytes() {
  const size = 4 * 1024 * 1024 + 123;
  return Uint8List.fromList(
    List<int>.generate(size, (i) => (i * 31 + 7) & 0xff),
  );
}

Future<(String, Uint8List, VersionWithParts)> _importLarge(
  _Harness harness,
) async {
  final plain = _largePlainBytes();
  final nodeId = await harness.service.importFile(
    null,
    'archive.bin',
    plain,
    partBlockCount: 16,
  );
  final entry = (await harness.db.allVersionsWithParts()).single;
  expect(entry.parts.length, 2);
  return (nodeId, plain, entry);
}

void main() {
  test('import mirrors encrypted parity and remote parity repairs exact bytes',
      () async {
    final harness = await _harness();
    final (nodeId, plain, entry) = await _importLarge(harness);
    final versionId = entry.version.id;
    final uploadId = parityUploadIdFor(versionId);

    expect(harness.primary.storedPartCount, entry.parts.length);
    expect(await harness.primary.listPartRefs(uploadId), isEmpty);

    final localParity = await harness.db.parityFor(versionId);
    expect(localParity, isNotNull);
    expect(localParity!.shardPaths, hasLength(parityShardCount));

    final remoteRefs = await harness.parity.listPartRefs(uploadId);
    expect(remoteRefs.map((ref) => ref.partNumber), [1, 2]);
    expect(harness.parity.storedPartCount, 2);
    final saved = await harness.db.remoteParityFor(versionId);
    expect(saved, isNotNull);
    expect(saved!.map((ref) => ref.partNumber), [1, 2]);
    expect(
      saved.map((ref) => ref.remoteFileId),
      remoteRefs.map((ref) => ref.remoteFileId),
    );
    for (var i = 0; i < localParity.shardPaths.length; i++) {
      final localBytes = File(
        p.join(harness.root.path, localParity.shardPaths[i]),
      ).readAsBytesSync();
      expect(localBytes.length, localParity.set.shardSize);
      final downloaded = await harness.parity.downloadRange(
        remoteRefs[i].remoteFileId,
        0,
        remoteRefs[i].size,
      );
      expect(downloaded, localBytes);
    }

    final lost = entry.parts[1];
    final lostBytes = await harness.primary.downloadRange(
      lost.remoteFileId,
      0,
      lost.size,
    );
    await harness.primary.deletePartRefs([lost]);
    Directory(p.join(harness.root.path, 'parity', versionId))
        .deleteSync(recursive: true);

    final report = await HealthScanner(
      db: harness.db,
      gateway: harness.primary,
      filewrapKey: harness.session.filewrapKey,
      vaultRoot: harness.root,
      parityGateway: harness.parity,
    ).repairVersion(versionId);
    expect(report.repairedPartNumbers, [lost.partNumber]);
    expect(report.unrepairedPartNumbers, isEmpty);
    expect(report.fullyRepaired, isTrue);
    expect(await harness.service.readFileBytes(nodeId), plain);

    final stored = await harness.db.versionWithParts(versionId);
    final repaired =
        stored!.parts.singleWhere((part) => part.partNumber == lost.partNumber);
    expect(
      await harness.primary.downloadRange(
        repaired.remoteFileId,
        0,
        repaired.size,
      ),
      lostBytes,
    );
  });

  test('fresh metadata restore repairs from remote parity only', () async {
    final harness = await _harness();
    final (nodeId, plain, entry) = await _importLarge(harness);
    final versionId = entry.version.id;

    final restoredDb = OrbitDatabase.memory();
    addTearDown(restoredDb.close);
    final sync = MetadataSync(
      gateway: harness.metadata,
      metadataKey: harness.session.metadataKey,
      snapshotKey: harness.session.snapshotKey,
      vaultId: harness.session.vaultId,
    );
    await sync.restoreInto(restoredDb);
    expect(await restoredDb.parityFor(versionId), isNull);
    expect(await restoredDb.remoteParityFor(versionId), isNull);

    final lost = entry.parts.first;
    await harness.primary.deletePartRefs([lost]);
    final freshRoot = Directory(p.join(harness.root.path, 'fresh-root'))
      ..createSync(recursive: true);
    expect(
      Directory(p.join(freshRoot.path, 'parity')).existsSync(),
      isFalse,
    );

    final report = await HealthScanner(
      db: restoredDb,
      gateway: harness.primary,
      filewrapKey: harness.session.filewrapKey,
      vaultRoot: freshRoot,
      parityGateway: harness.parity,
    ).repairVersion(versionId);
    expect(report.repairedPartNumbers, [lost.partNumber]);
    expect(report.unrepairedPartNumbers, isEmpty);
    expect(report.fullyRepaired, isTrue);

    final restoredService = VaultService(
      db: restoredDb,
      gateway: harness.primary,
      parityGateway: harness.parity,
      metadataGateway: harness.metadata,
      session: harness.session,
      clockFactory: harness.clock,
      vaultRoot: freshRoot,
    );
    expect(await restoredService.readFileBytes(nodeId), plain);
    expect(await restoredDb.remoteParityFor(versionId), isNotNull);
  });

  test('tombstone keeps remote parity and purge deletes it', () async {
    final harness = await _harness();
    final (nodeId, _, entry) = await _importLarge(harness);
    final versionId = entry.version.id;
    final uploadId = parityUploadIdFor(versionId);
    final refs = await harness.parity.listPartRefs(uploadId);
    expect(refs, hasLength(2));

    await harness.service.delete(nodeId);
    expect(await harness.parity.listPartRefs(uploadId), hasLength(2));
    expect(await harness.db.remoteParityFor(versionId), isNotNull);

    await harness.service.purge(nodeId);
    expect(await harness.parity.listPartRefs(uploadId), isEmpty);
    expect(harness.parity.deletedRefs.map((ref) => ref.remoteFileId),
        refs.map((ref) => ref.remoteFileId));
    expect(harness.parity.storedPartCount, 0);
    expect(await harness.db.remoteParityFor(versionId), isNull);
    expect(
      Directory(p.join(harness.root.path, 'parity', versionId)).existsSync(),
      isFalse,
    );
  });

  test('parity mirror failure stays best effort', () async {
    final failingParity = FakeGateway(chatId: '-100333')..failAfterSends = 0;
    final harness = await _harness(parity: failingParity);
    final root = harness.root;
    final db = harness.db;
    final session = harness.session;
    final plain = Uint8List.fromList(
      List<int>.generate(1000, (i) => (i * 13) & 0xff),
    );
    final upload = await uploadFile(
      plaintext: plain,
      fileKey: Uint8List.fromList(List<int>.generate(32, (i) => i + 5)),
      wrappingKey: session.filewrapKey,
      dedupSecret: session.dedupKey,
      blockSize: 128,
      partBlockCount: 2,
      uploadId: 'up-mirror-fail',
      nodeId: 'node-mirror-fail',
      gateway: harness.primary,
      clockFactory: harness.clock,
    );
    final nodeId = await harness.service.finalizeImport(
      parentId: null,
      name: 'mirror-fail.bin',
      version: upload.version,
      parts: upload.parts,
      clock: harness.clock(),
    );
    expect(await harness.service.readFileBytes(nodeId), plain);
    expect(await db.parityFor(upload.version.id), isNotNull);
    expect(await db.remoteParityFor(upload.version.id), isNull);
    expect(failingParity.storedPartCount, 0);
    expect(p.join(root.path, 'parity', upload.version.id), isNotEmpty);
  });

  test('remote parity setting rows validate and handle corrupt JSON', () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final refs = [
      const PartRef(
        versionId: 'version-1',
        partNumber: 2,
        chatId: '-100222',
        messageId: 12,
        remoteFileId: 'remote-b',
        remoteUniqueId: 'unique-b',
        offset: 0,
        size: 50,
        blockCount: 2,
      ),
      const PartRef(
        versionId: 'version-1',
        partNumber: 1,
        chatId: '-100222',
        messageId: 11,
        remoteFileId: 'remote-a',
        remoteUniqueId: 'unique-a',
        offset: 0,
        size: 40,
        blockCount: 1,
      ),
    ];
    await db.saveRemoteParity(versionId: 'version-1', refs: refs);
    final loaded = await db.remoteParityFor('version-1');
    expect(loaded!.map((ref) => ref.partNumber), [1, 2]);
    expect(loaded.first.versionId, 'version-1');
    expect(loaded.last.remoteFileId, 'remote-b');

    await db.into(db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: OrbitDatabase.remoteParitySettingsKey('version-1'),
            value: '{not json',
          ),
        );
    expect(await db.remoteParityFor('version-1'), isNull);
    await db.deleteRemoteParity('version-1');
    expect(await db.remoteParityFor('version-1'), isNull);
    expect(await db.remoteParityFor('missing'), isNull);
  });

  test('rehydrateRemoteParity repopulates refs from the parity gateway',
      () async {
    final harness = await _harness();
    final (_, _, entry) = await _importLarge(harness);
    final versionId = entry.version.id;
    final uploadId = parityUploadIdFor(versionId);
    final expected = await harness.parity.listPartRefs(uploadId);

    await harness.db.deleteRemoteParity(versionId);
    expect(await harness.db.remoteParityFor(versionId), isNull);

    final refs = await harness.service.rehydrateRemoteParity(versionId);
    expect(refs.map((ref) => ref.remoteFileId),
        expected.map((ref) => ref.remoteFileId));
    final saved = await harness.db.remoteParityFor(versionId);
    expect(saved, isNotNull);
    expect(saved!.map((ref) => ref.remoteFileId),
        expected.map((ref) => ref.remoteFileId));
  });
}
