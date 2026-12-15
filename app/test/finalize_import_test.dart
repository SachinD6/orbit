import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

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
    final puts =
        ops.where((op) => op.kind == OpKind.putVersion).toList();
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
}
