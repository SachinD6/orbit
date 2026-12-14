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
}
