import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

class _CorruptReadGateway implements TelegramGateway {
  _CorruptReadGateway(this.inner);

  final TelegramGateway inner;

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      inner.listPartRefs(uploadId);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      inner.sendPart(uploadId, partNumber, partCount, bytes);

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) async {
    final bytes = await inner.downloadRange(remoteFileId, offset, limit);
    if (bytes.isEmpty) return bytes;
    return Uint8List.fromList(bytes)..[bytes.length - 1] ^= 0xff;
  }
}

class _FinalizeHarness {
  const _FinalizeHarness({
    required this.root,
    required this.dataDirectory,
    required this.appDirectory,
    required this.db,
    required this.gateway,
    required this.metadata,
    required this.session,
    required this.clock,
    required this.service,
  });

  final Directory root;
  final Directory dataDirectory;
  final Directory appDirectory;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final LocalMetadataGateway metadata;
  final VaultSession session;
  final HybridClock Function() clock;
  final VaultService service;
}

Future<_FinalizeHarness> _harness({TelegramGateway? serviceGateway}) async {
  final root = Directory.systemTemp.createTempSync('orbit-finalize-');
  addTearDown(() => root.deleteSync(recursive: true));
  final dataDirectory = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final appDirectory = Directory(p.join(root.path, 'app'))
    ..createSync(recursive: true);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final gateway = await LocalGateway.open(dataDirectory);
  final metadata = LocalMetadataGateway(dataDirectory);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (i) => i + 1)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'finalize-test',
    );
  }

  final service = VaultService(
    db: db,
    gateway: serviceGateway ?? gateway,
    metadataGateway: metadata,
    session: session,
    clockFactory: clock,
    appDirectory: appDirectory,
  );
  return _FinalizeHarness(
    root: root,
    dataDirectory: dataDirectory,
    appDirectory: appDirectory,
    db: db,
    gateway: gateway,
    metadata: metadata,
    session: session,
    clock: clock,
    service: service,
  );
}

Future<UploadResult> _uploadFor(
  _FinalizeHarness harness,
  Uint8List plain, {
  required String uploadId,
  int blockSize = 512,
  int partBlockCount = 2,
}) {
  return uploadFile(
    plaintext: plain,
    fileKey: Uint8List.fromList(List<int>.generate(32, (i) => i + 5)),
    wrappingKey: harness.session.filewrapKey,
    dedupSecret: harness.session.dedupKey,
    blockSize: blockSize,
    partBlockCount: partBlockCount,
    uploadId: uploadId,
    nodeId: 'node-$uploadId',
    gateway: harness.gateway,
    clockFactory: harness.clock,
  );
}

void main() {
  test('finalizeImport saves node, version, putVersion op, and snapshot',
      () async {
    final root = Directory.systemTemp.createTempSync('orbit-finalize-');
    addTearDown(() => root.deleteSync(recursive: true));
    final dataDirectory = Directory(p.join(root.path, 'data'))
      ..createSync(recursive: true);
    final appDirectory = Directory(p.join(root.path, 'app'))
      ..createSync(recursive: true);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final gateway = await LocalGateway.open(dataDirectory);
    final metadataGateway = LocalMetadataGateway(dataDirectory);
    final session = VaultSession.fromMasterKey(
      Uint8List.fromList(List<int>.generate(32, (i) => i + 1)),
    );
    var tick = 0;
    HybridClock clock() {
      tick++;
      return HybridClock(
        physicalMillis: 1700000000000 + tick,
        counter: tick,
        deviceId: 'finalize-test',
      );
    }

    final service = VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: metadataGateway,
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
    );
    final plain = Uint8List.fromList(
      List<int>.generate(300, (i) => (i * 17) % 256),
    );
    final upload = await uploadFile(
      plaintext: plain,
      fileKey: Uint8List.fromList(List<int>.generate(32, (i) => i + 5)),
      wrappingKey: session.filewrapKey,
      dedupSecret: session.dedupKey,
      blockSize: 64,
      partBlockCount: 4,
      uploadId: 'up-finalize',
      nodeId: 'node-finalize',
      gateway: gateway,
      clockFactory: clock,
    );

    final nodeId = await service.finalizeImport(
      parentId: null,
      name: '  streamed.bin  ',
      version: upload.version,
      parts: upload.parts,
      clock: clock(),
    );
    expect(nodeId, 'node-finalize');

    final children = await service.childrenOf(null);
    expect(children.map((node) => node.id), ['node-finalize']);
    expect(children.single.name, 'streamed.bin');
    expect(await service.readFileBytes(nodeId), plain);

    final stored = await db.versionWithParts(upload.version.id);
    expect(stored, isNotNull);
    expect(stored!.version.nodeId, 'node-finalize');
    expect(stored.parts.map((part) => part.partNumber), [1, 2]);

    final ops = await service.operations();
    final puts = ops.where((op) => op.kind == OpKind.putVersion).toList();
    expect(puts, hasLength(1));
    expect(puts.single.nodeId, 'node-finalize');
    expect(puts.single.versionId, upload.version.id);
    expect(puts.single.name, 'streamed.bin');
    expect(puts.single.parentId, isNull);

    final restoredDb = OrbitDatabase.memory();
    addTearDown(restoredDb.close);
    await VaultService.restore(
      restoredDb,
      session,
      gateway,
      metadataGateway,
    );
    final restored = VaultService(
      db: restoredDb,
      gateway: gateway,
      metadataGateway: metadataGateway,
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
    );
    expect(
      (await restored.childrenOf(null)).map((node) => node.id),
      ['node-finalize'],
    );
    expect(await restored.readFileBytes('node-finalize'), plain);

    await expectLater(
      service.finalizeImport(
        parentId: null,
        name: '   ',
        version: upload.version,
        parts: upload.parts,
        clock: clock(),
      ),
      throwsA(isA<VaultServiceException>()),
    );
  });

  test('importFile rejects a corrupt single-part upload and saves nothing',
      () async {
    final root = Directory.systemTemp.createTempSync('orbit-import-bad-');
    addTearDown(() => root.deleteSync(recursive: true));
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final local = await LocalGateway.open(root);
    final session = VaultSession.fromMasterKey(
      Uint8List.fromList(List<int>.generate(32, (i) => i + 1)),
    );
    var tick = 0;
    HybridClock clock() {
      tick++;
      return HybridClock(
        physicalMillis: 1700000000000 + tick,
        counter: tick,
        deviceId: 'finalize-test',
      );
    }

    final service = VaultService(
      db: db,
      gateway: _CorruptReadGateway(local),
      metadataGateway: LocalMetadataGateway(root),
      session: session,
      clockFactory: clock,
      appDirectory: root,
    );
    final plain = Uint8List.fromList(
      List<int>.generate(300, (i) => (i * 19) % 256),
    );
    await expectLater(
      service.importFile(null, 'bad.txt', plain),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await db.allNodes(), isEmpty);
    expect(await db.allVersionsWithParts(), isEmpty);
    expect(await service.operations(), isEmpty);
  });

  test('finalizeImport rejects a corrupt single-part upload', () async {
    final harness = await _harness();
    final corruptService = VaultService(
      db: harness.db,
      gateway: _CorruptReadGateway(harness.gateway),
      metadataGateway: harness.metadata,
      session: harness.session,
      clockFactory: harness.clock,
      appDirectory: harness.appDirectory,
    );
    final plain = Uint8List.fromList(
      List<int>.generate(300, (i) => (i * 23) % 256),
    );
    final upload = await _uploadFor(harness, plain, uploadId: 'up-single');
    expect(upload.parts, hasLength(1));

    await expectLater(
      corruptService.finalizeImport(
        parentId: null,
        name: 'bad-single.bin',
        version: upload.version,
        parts: upload.parts,
        clock: harness.clock(),
      ),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await harness.db.allNodes(), isEmpty);
    expect(await harness.db.allVersionsWithParts(), isEmpty);
    expect(await corruptService.operations(), isEmpty);
  });

  test('finalizeImport rejects a corrupt multi-part upload', () async {
    final harness = await _harness();
    final corruptService = VaultService(
      db: harness.db,
      gateway: _CorruptReadGateway(harness.gateway),
      metadataGateway: harness.metadata,
      session: harness.session,
      clockFactory: harness.clock,
      appDirectory: harness.appDirectory,
    );
    final plain = Uint8List.fromList(
      List<int>.generate(300, (i) => (i * 29) % 256),
    );
    final upload = await _uploadFor(
      harness,
      plain,
      uploadId: 'up-multi-bad',
      blockSize: 64,
      partBlockCount: 2,
    );
    expect(upload.parts.length, greaterThan(1));

    await expectLater(
      corruptService.finalizeImport(
        parentId: null,
        name: 'bad-multi.bin',
        version: upload.version,
        parts: upload.parts,
        clock: harness.clock(),
      ),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await harness.db.allNodes(), isEmpty);
    expect(await harness.db.allVersionsWithParts(), isEmpty);
    expect(await corruptService.operations(), isEmpty);
  });

  test('importFilesBundled rejects a corrupt single-part bundle', () async {
    final harness = await _harness();
    final corruptService = VaultService(
      db: harness.db,
      gateway: _CorruptReadGateway(harness.gateway),
      metadataGateway: harness.metadata,
      session: harness.session,
      clockFactory: harness.clock,
      appDirectory: harness.appDirectory,
    );
    final bytes = Uint8List.fromList(
      List<int>.generate(200, (i) => (i * 31) % 256),
    );
    await expectLater(
      corruptService.importFilesBundled([
        (parentId: null, name: 'tiny.txt', bytes: bytes),
      ]),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await harness.db.allNodes(), isEmpty);
    expect(await harness.db.allVersionsWithParts(), isEmpty);
    expect(await harness.db.allBundles(), isEmpty);
  });
}
