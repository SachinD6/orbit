import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/health_scan.dart';
import 'package:orbit/vault/parity.dart';
import 'package:orbit/vault/vault_service.dart'
    show localStagedRemotePrefix, pendingUploadChatId;

final _fileKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
final _masterKey = Uint8List.fromList(List<int>.generate(32, (i) => 100 - i));
final _wrappingKey = deriveOrbitKey(_masterKey, 'filewrap');
final _dedupSecret = deriveOrbitKey(_masterKey, 'dedup');

HybridClock _clock() => const HybridClock(
      physicalMillis: 1800000000000,
      counter: 1,
      deviceId: 'health-test',
    );

Future<(OrbitDatabase, UploadResult)> _seed(
  TelegramGateway gateway, {
  int size = 1000,
  int blockSize = 128,
}) async {
  final db = OrbitDatabase.memory();
  final random = Random(7);
  final plain = Uint8List.fromList(
    [for (var i = 0; i < size; i++) random.nextInt(256)],
  );
  final upload = await uploadFile(
    plaintext: plain,
    fileKey: _fileKey,
    wrappingKey: _wrappingKey,
    dedupSecret: _dedupSecret,
    blockSize: blockSize,
    partBlockCount: 2,
    uploadId: 'up-health',
    nodeId: 'node-health',
    gateway: gateway,
    clockFactory: _clock,
  );
  final node = OrbitNode(
    id: 'node-health',
    parentId: null,
    name: 'health.bin',
    kind: NodeKind.fileNode,
    createdClock: _clock(),
    updatedClock: _clock(),
  );
  await db.saveNode(node);
  await db.saveVersion(upload.version, upload.parts);
  return (db, upload);
}

void main() {
  test('a healthy vault verifies every part', () async {
    final gateway = FakeGateway();
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    ).scan();
    expect(report.healthy, isTrue);
    expect(report.verified, upload.parts.length);
    expect(report.missing, 0);
    expect(report.unreadable, 0);
  });

  test('a removed part is reported missing', () async {
    final root = await Directory.systemTemp.createTemp('orbit-health');
    addTearDown(() => root.delete(recursive: true));
    final gateway = await LocalGateway.open(root);
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    await gateway.deleteStoredParts([upload.parts.first.remoteFileId]);

    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    ).scan();
    expect(report.healthy, isFalse);
    expect(report.missing, 1);
    expect(report.verified, upload.parts.length - 1);
  });

  test('a corrupted part is reported unreadable', () async {
    final root = await Directory.systemTemp.createTemp('orbit-health');
    addTearDown(() => root.delete(recursive: true));
    final gateway = await LocalGateway.open(root);
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    final part = File(
      '${root.path}/gateway/parts/${upload.parts.first.remoteFileId}.part',
    );
    final bytes = await part.readAsBytes();
    // The scan verifies the first block of each part, so corrupt that block.
    bytes[30] ^= 0xff;
    await part.writeAsBytes(bytes, flush: true);

    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    ).scan();
    expect(report.healthy, isFalse);
    expect(report.unreadable, 1);
  });

  test('cancellation returns the parts checked so far', () async {
    final gateway = FakeGateway();
    final (db, _) = await _seed(gateway);
    addTearDown(db.close);
    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    ).scan(shouldStop: () async => false);
    expect(report.parts, isEmpty);
  });

  test('multi-part scan verifies every part even when part.offset is 0',
      () async {
    final gateway = FakeGateway();
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    expect(upload.parts.length, greaterThan(1));
    final zeroOffsets = [
      for (final part in upload.parts)
        PartRef(
          versionId: part.versionId,
          partNumber: part.partNumber,
          chatId: part.chatId,
          messageId: part.messageId,
          remoteFileId: part.remoteFileId,
          remoteUniqueId: part.remoteUniqueId,
          offset: 0,
          size: part.size,
          blockCount: part.blockCount,
        ),
    ];
    await db.saveVersion(upload.version, zeroOffsets);

    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    ).scan();
    expect(report.healthy, isTrue);
    expect(report.verified, upload.parts.length);
  });

  test('a corrupted tail block in a multi-block part is reported unreadable',
      () async {
    final root = await Directory.systemTemp.createTemp('orbit-health-tail');
    addTearDown(() => root.delete(recursive: true));
    final gateway = await LocalGateway.open(root);
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    final target = upload.parts.first;
    expect(target.blockCount, 2);
    final part = File(
      '${root.path}/gateway/parts/${target.remoteFileId}.part',
    );
    final bytes = await part.readAsBytes();
    // Corrupt the last block while leaving the first block intact.
    bytes[bytes.length - 5] ^= 0xff;
    await part.writeAsBytes(bytes, flush: true);

    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    ).scan();
    expect(report.healthy, isFalse);
    expect(report.unreadable, 1);
    expect(report.parts.first.partNumber, target.partNumber);
  });

  test('corrupted parity shard is rejected without overwriting PartRef',
      () async {
    final root = await Directory.systemTemp.createTemp('orbit-health-parity');
    addTearDown(() => root.delete(recursive: true));
    final gateway = await LocalGateway.open(root);
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    final shardSize =
        upload.parts.map((part) => part.size).reduce((a, b) => a > b ? a : b);
    final dataShards = [
      for (final part in upload.parts)
        padToShardSize(
          await gateway.downloadRange(part.remoteFileId, 0, part.size),
          shardSize,
        ),
    ];
    final encoded = const ReedSolomon().encode(dataShards, 1);
    final parityDir = Directory('${root.path}/parity/${upload.version.id}')
      ..createSync(recursive: true);
    final parityFile = File('${parityDir.path}/parity-0.bin');
    final corruptParity = Uint8List.fromList(encoded.single);
    corruptParity[10] ^= 0xff;
    await parityFile.writeAsBytes(corruptParity, flush: true);
    await db.saveParitySet(
      versionId: upload.version.id,
      k: upload.parts.length,
      parityCount: 1,
      shardSize: shardSize,
      totalSize: upload.parts.fold<int>(0, (sum, part) => sum + part.size),
      shardPaths: ['parity/${upload.version.id}/parity-0.bin'],
    );

    final lost = upload.parts[1];
    await gateway.deleteStoredParts([lost.remoteFileId]);
    var repairedCallbackCalls = 0;

    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
      vaultRoot: root,
      onVersionRepaired: () async => repairedCallbackCalls++,
    ).repairVersion(upload.version.id);

    expect(report.repairedPartNumbers, isEmpty);
    expect(report.unrepairedPartNumbers, [lost.partNumber]);
    expect(report.detail, contains('reconstructed part failed authentication'));
    expect(repairedCallbackCalls, 0);

    final stored = await db.versionWithParts(upload.version.id);
    final storedLost =
        stored!.parts.singleWhere((part) => part.partNumber == lost.partNumber);
    expect(storedLost.remoteFileId, lost.remoteFileId);
    expect(storedLost.messageId, lost.messageId);
  });

  test('valid parity repair invokes onVersionRepaired callback', () async {
    final root = await Directory.systemTemp.createTemp('orbit-health-cb');
    addTearDown(() => root.delete(recursive: true));
    final gateway = await LocalGateway.open(root);
    final (db, upload) = await _seed(gateway);
    addTearDown(db.close);
    final shardSize =
        upload.parts.map((part) => part.size).reduce((a, b) => a > b ? a : b);
    final dataShards = [
      for (final part in upload.parts)
        padToShardSize(
          await gateway.downloadRange(part.remoteFileId, 0, part.size),
          shardSize,
        ),
    ];
    final encoded = const ReedSolomon().encode(dataShards, 1);
    final parityDir = Directory('${root.path}/parity/${upload.version.id}')
      ..createSync(recursive: true);
    await File('${parityDir.path}/parity-0.bin')
        .writeAsBytes(encoded.single, flush: true);
    await db.saveParitySet(
      versionId: upload.version.id,
      k: upload.parts.length,
      parityCount: 1,
      shardSize: shardSize,
      totalSize: upload.parts.fold<int>(0, (sum, part) => sum + part.size),
      shardPaths: ['parity/${upload.version.id}/parity-0.bin'],
    );

    final lost = upload.parts[1];
    await gateway.deleteStoredParts([lost.remoteFileId]);
    var repairedCallbackCalls = 0;

    final report = await HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
      vaultRoot: root,
      onVersionRepaired: () async => repairedCallbackCalls++,
    ).repairVersion(upload.version.id);

    expect(report.repairedPartNumbers, [lost.partNumber]);
    expect(report.fullyRepaired, isTrue);
    expect(repairedCallbackCalls, 1);
  });

  test('scan and repairVersion ignore pending_upload Stage-1 parts', () async {
    final gateway = FakeGateway();
    final (db, _) = await _seed(gateway);
    addTearDown(db.close);
    final clock = _clock();
    await db.saveNodeAndVersion(
      OrbitNode(
        id: 'pending-node',
        parentId: null,
        name: 'queued.bin',
        kind: NodeKind.fileNode,
        createdClock: clock,
        updatedClock: clock,
      ),
      FileVersion(
        id: 'version-pending-health',
        nodeId: 'pending-node',
        size: 128,
        blockSize: 128,
        partBlockCount: 2,
        totalBlocks: 1,
        wrappedFileKey: wrapFileKey(_wrappingKey, _fileKey),
        dedupHash: 'dedup-pending',
        createdClock: clock,
      ),
      const [
        PartRef(
          versionId: 'version-pending-health',
          partNumber: 1,
          chatId: pendingUploadChatId,
          messageId: 0,
          remoteFileId:
              '${localStagedRemotePrefix}0123456789abcdef0123456789abcdef',
          remoteUniqueId: '',
          offset: 0,
          size: 156,
          blockCount: 1,
        ),
      ],
    );

    final scanner = HealthScanner(
      db: db,
      gateway: gateway,
      filewrapKey: _wrappingKey,
    );
    final scanReport = await scanner.scan();
    expect(scanReport.healthy, isTrue);
    expect(
      scanReport.parts
          .any((part) => part.versionId == 'version-pending-health'),
      isFalse,
    );

    final repairReport = await scanner.repairVersion('version-pending-health');
    expect(repairReport.fullyRepaired, isTrue);
    expect(repairReport.repairedPartNumbers, isEmpty);
    expect(repairReport.unrepairedPartNumbers, isEmpty);
  });
}
