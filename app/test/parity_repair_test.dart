import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/health_scan.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

class _Harness {
  const _Harness({
    required this.root,
    required this.dataDirectory,
    required this.db,
    required this.gateway,
    required this.session,
    required this.clock,
    required this.service,
  });

  final Directory root;
  final Directory dataDirectory;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final VaultSession session;
  final HybridClock Function() clock;
  final VaultService service;
}

Future<_Harness> _harness({Directory? vaultRoot}) async {
  final root = Directory.systemTemp.createTempSync('orbit-parity-');
  addTearDown(() => root.deleteSync(recursive: true));
  final dataDirectory = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final gateway = await LocalGateway.open(dataDirectory);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (index) => index + 1)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'parity-repair-test',
    );
  }

  return _Harness(
    root: root,
    dataDirectory: dataDirectory,
    db: db,
    gateway: gateway,
    session: session,
    clock: clock,
    service: VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: LocalMetadataGateway(dataDirectory),
      session: session,
      clockFactory: clock,
      vaultRoot: vaultRoot ?? dataDirectory,
    ),
  );
}

HealthScanner _scanner(_Harness harness) => HealthScanner(
      db: harness.db,
      gateway: harness.gateway,
      filewrapKey: harness.session.filewrapKey,
      vaultRoot: harness.dataDirectory,
    );

File _partFile(_Harness harness, PartRef part) => File(
      p.join(
        harness.dataDirectory.path,
        'gateway',
        'parts',
        '${part.remoteFileId}.part',
      ),
    );

Future<(UploadResult, Uint8List)> _uploadParts(
  _Harness harness, {
  required String uploadId,
  required int plainSize,
}) async {
  final random = Random(9);
  final plain = Uint8List.fromList(
    [for (var i = 0; i < plainSize; i++) random.nextInt(256)],
  );
  final upload = await uploadFile(
    plaintext: plain,
    fileKey: Uint8List.fromList(List<int>.generate(32, (i) => i + 5)),
    wrappingKey: harness.session.filewrapKey,
    dedupSecret: harness.session.dedupKey,
    blockSize: 128,
    partBlockCount: 2,
    uploadId: uploadId,
    nodeId: 'node-$uploadId',
    gateway: harness.gateway,
    clockFactory: harness.clock,
  );
  return (upload, plain);
}

void main() {
  test('finalizeImport parity rebuilds a deleted part byte exact', () async {
    final harness = await _harness();
    final (upload, plain) = await _uploadParts(
      harness,
      uploadId: 'up-repair',
      plainSize: 1000,
    );
    expect(upload.parts, hasLength(4));

    final nodeId = await harness.service.finalizeImport(
      parentId: null,
      name: 'repair.bin',
      version: upload.version,
      parts: upload.parts,
      clock: harness.clock(),
    );

    final parity = await harness.db.parityFor(upload.version.id);
    expect(parity, isNotNull);
    expect(parity!.set.k, 4);
    expect(parity.set.parityCount, 2);
    expect(parity.set.shardSize, 336);
    expect(
      parity.set.totalSize,
      upload.parts.fold<int>(0, (sum, part) => sum + part.size),
    );
    expect(parity.shardPaths, [
      p.join('parity', upload.version.id, 'parity-0.bin'),
      p.join('parity', upload.version.id, 'parity-1.bin'),
    ]);
    for (final relative in parity.shardPaths) {
      final file = File(p.join(harness.dataDirectory.path, relative));
      expect(file.lengthSync(), parity.set.shardSize);
    }

    final lost = upload.parts[1];
    final lostBytes = await harness.gateway.downloadRange(
      lost.remoteFileId,
      0,
      lost.size,
    );
    _partFile(harness, lost).deleteSync();
    expect(_partFile(harness, lost).existsSync(), isFalse);

    final before = await _scanner(harness).scan();
    expect(before.missing, 1);

    final report = await _scanner(harness).repairVersion(upload.version.id);
    expect(report.repairedPartNumbers, [lost.partNumber]);
    expect(report.unrepairedPartNumbers, isEmpty);
    expect(report.fullyRepaired, isTrue);

    final stored = await harness.db.versionWithParts(upload.version.id);
    final restored =
        stored!.parts.singleWhere((part) => part.partNumber == lost.partNumber);
    expect(
      await harness.gateway.downloadRange(
        restored.remoteFileId,
        0,
        restored.size,
      ),
      lostBytes,
    );
    expect(await harness.service.readFileBytes(nodeId), plain);

    final after = await _scanner(harness).scan();
    expect(after.healthy, isTrue);
    expect(after.verified, upload.parts.length);

    final again = await _scanner(harness).repairVersion(upload.version.id);
    expect(again.repairedPartNumbers, isEmpty);
    expect(again.unrepairedPartNumbers, isEmpty);
  });

  test('importFile parity rebuilds a deleted part byte exact', () async {
    final harness = await _harness();
    final random = Random(4);
    final bytes = Uint8List.fromList(
      [for (var i = 0; i < 5 * 1024 * 1024 + 12345; i++) random.nextInt(256)],
    );

    final nodeId = await harness.service.importFile(
      null,
      'big.bin',
      bytes,
      partBlockCount: 16,
    );
    final stored = await harness.db.allVersionsWithParts();
    expect(stored, hasLength(1));
    expect(stored.single.parts, hasLength(2));
    final parity = await harness.db.parityFor(stored.single.version.id);
    expect(parity, isNotNull);
    expect(parity!.set.parityCount, 2);
    expect(parity.shardPaths, hasLength(2));

    final lost = stored.single.parts.first;
    final lostBytes = await harness.gateway.downloadRange(
      lost.remoteFileId,
      0,
      lost.size,
    );
    _partFile(harness, lost).deleteSync();

    final report =
        await _scanner(harness).repairVersion(stored.single.version.id);
    expect(report.repairedPartNumbers, [lost.partNumber]);
    expect(report.unrepairedPartNumbers, isEmpty);

    final repaired = await harness.db.versionWithParts(
      stored.single.version.id,
    );
    final restored = repaired!.parts
        .singleWhere((part) => part.partNumber == lost.partNumber);
    expect(
      await harness.gateway.downloadRange(
        restored.remoteFileId,
        0,
        restored.size,
      ),
      lostBytes,
    );
    expect(await harness.service.readFileBytes(nodeId), bytes);
    expect((await _scanner(harness).scan()).healthy, isTrue);
  });

  test('losing more parts than parity reports not repaired', () async {
    final harness = await _harness();
    final (upload, _) = await _uploadParts(
      harness,
      uploadId: 'up-short',
      plainSize: 1000,
    );
    await harness.service.finalizeImport(
      parentId: null,
      name: 'short.bin',
      version: upload.version,
      parts: upload.parts,
      clock: harness.clock(),
    );

    for (final part in upload.parts.sublist(0, 3)) {
      _partFile(harness, part).deleteSync();
    }

    final report = await _scanner(harness).repairVersion(upload.version.id);
    expect(report.repairedPartNumbers, isEmpty);
    expect(report.unrepairedPartNumbers, [1, 2, 3]);
    expect(report.detail, contains('insufficient parity'));

    final after = await _scanner(harness).scan();
    expect(after.missing, 3);
    expect(after.healthy, isFalse);
  });

  test('a single part file gets no parity and repair says so', () async {
    final harness = await _harness();
    final nodeId = await harness.service.importFile(
      null,
      'tiny.txt',
      Uint8List.fromList([1, 2, 3, 4]),
    );
    final stored = await harness.db.allVersionsWithParts();
    expect(stored.single.parts, hasLength(1));
    expect(await harness.db.parityFor(stored.single.version.id), isNull);
    expect(
      Directory(p.join(harness.dataDirectory.path, 'parity')).existsSync(),
      isFalse,
    );

    _partFile(harness, stored.single.parts.single).deleteSync();
    final report =
        await _scanner(harness).repairVersion(stored.single.version.id);
    expect(report.repairedPartNumbers, isEmpty);
    expect(report.unrepairedPartNumbers, [1]);
    expect(report.detail, 'parity absent');
    expect(nodeId, stored.single.version.nodeId);
  });

  test('parity generation failure does not fail the import', () async {
    final root = Directory.systemTemp.createTempSync('orbit-parity-fail-');
    addTearDown(() => root.deleteSync(recursive: true));
    final blockingFile = File(p.join(root.path, 'not-a-directory'))
      ..writeAsStringSync('blocks parity');
    final harness = await _harness(
      vaultRoot: Directory(blockingFile.path),
    );
    final (upload, plain) = await _uploadParts(
      harness,
      uploadId: 'up-blocked',
      plainSize: 1000,
    );

    final nodeId = await harness.service.finalizeImport(
      parentId: null,
      name: 'blocked.bin',
      version: upload.version,
      parts: upload.parts,
      clock: harness.clock(),
    );

    expect(await harness.db.parityFor(upload.version.id), isNull);
    expect(await harness.service.readFileBytes(nodeId), plain);
  });
}
