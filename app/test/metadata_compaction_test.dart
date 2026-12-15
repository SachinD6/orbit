import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

import 'sqlcipher_host.dart';

Uint8List _key(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (i) => (i + seed) % 256));

HybridClock Function() _clock() {
  var tick = 0;
  return () {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'compact-test',
    );
  };
}

void main() {
  test('metadata sync compacts applied ops and older snapshots', () async {
    final gateway = InMemoryMetadataGateway();
    final sync = MetadataSync(
      gateway: gateway,
      metadataKey: _key(1),
      snapshotKey: _key(2),
      vaultId: 'vault-compact',
    );
    OrbitOp op(String id, int tick) => OrbitOp(
          id: id,
          clock: HybridClock(
            physicalMillis: 1700000000000 + tick,
            counter: tick,
            deviceId: 'compact-test',
          ),
          deviceId: 'compact-test',
          kind: OpKind.createFolder,
          nodeId: 'node-$id',
          name: id,
          parentId: null,
        );
    final node = OrbitNode(
      id: 'node-a',
      parentId: null,
      name: 'Docs',
      kind: NodeKind.folder,
      createdClock: const HybridClock(
        physicalMillis: 1700000000001,
        counter: 1,
        deviceId: 'compact-test',
      ),
      updatedClock: const HybridClock(
        physicalMillis: 1700000000001,
        counter: 1,
        deviceId: 'compact-test',
      ),
    );

    await sync.appendOp(op('a', 1));
    await sync.appendOp(op('b', 2));
    await sync.saveSnapshot(
      VaultSnapshot(
        nodes: [node],
        versions: const [],
        opCount: 2,
        appliedOpIds: const ['a', 'b'],
      ),
    );
    await sync.saveSnapshot(
      VaultSnapshot(
        nodes: [node],
        versions: const [],
        opCount: 2,
        appliedOpIds: const ['a', 'b'],
      ),
    );
    await sync.appendOp(op('c', 3));
    expect(gateway.messageCount, 5);

    expect(await sync.compact(), 3);
    expect(gateway.messageCount, 2);
    expect((await sync.loadOps()).map((entry) => entry.id), ['c']);
    expect((await sync.loadLatestSnapshot())!.appliedOpIds, ['a', 'b']);

    await sync.saveSnapshot(
      VaultSnapshot(
        nodes: [node],
        versions: const [],
        opCount: 1,
        appliedOpIds: const ['c'],
      ),
    );
    expect(await sync.compact(), 2);
    expect(gateway.messageCount, 1);
    expect(await sync.loadOps(), isEmpty);
    expect((await sync.loadLatestSnapshot())!.nodes.single.id, 'node-a');
  });

  test('vault service compacts at the threshold and restore still matches',
      () async {
    ensureHostSqlCipherForTests();
    final root = Directory.systemTemp.createTempSync('orbit-compact-');
    addTearDown(() => root.deleteSync(recursive: true));
    final appDirectory = Directory(p.join(root.path, 'app'))
      ..createSync(recursive: true);
    final gateway = await LocalGateway.open(root);
    final metadata = LocalMetadataGateway(root);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final session = VaultSession.fromMasterKey(_key(9));
    final clock = _clock();
    final vault = VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: metadata,
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
      metadataCompactionThreshold: 4,
    );

    final folderId = await vault.createFolder(null, 'Docs');
    final bytes = Uint8List.fromList(
      List<int>.generate(3000, (i) => (i * 11) % 251),
    );
    final noteId = await vault.importFile(folderId, 'note.txt', bytes);
    await vault.rename(noteId, 'renamed.txt');
    await vault.rename(folderId, 'Documents');

    // Four ops reached the threshold. Old ops and old snapshots are gone.
    final afterCompact = await metadata.loadStoredMessages();
    expect(afterCompact.length, lessThanOrEqualTo(2));
    expect(await vault.operations(), isEmpty);

    final freshDb = OrbitDatabase.memory();
    addTearDown(freshDb.close);
    await VaultService.restore(freshDb, session, gateway, metadata);
    final restored = VaultService(
      db: freshDb,
      gateway: gateway,
      metadataGateway: metadata,
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
      metadataCompactionThreshold: 4,
    );
    final rootChildren = await restored.childrenOf(null);
    expect(rootChildren.single.name, 'Documents');
    final docsChildren = await restored.childrenOf(folderId);
    expect(docsChildren.single.name, 'renamed.txt');
    expect(await restored.readFileBytes(noteId), bytes);

    // New ops after compaction survive and replay against the kept snapshot.
    await restored.delete(noteId);
    expect(await restored.childrenOf(folderId), isEmpty);
    final freshDb2 = OrbitDatabase.memory();
    addTearDown(freshDb2.close);
    await VaultService.restore(freshDb2, session, gateway, metadata);
    final restored2 = VaultService(
      db: freshDb2,
      gateway: gateway,
      metadataGateway: metadata,
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
    );
    expect((await restored2.childrenOf(null)).single.name, 'Documents');
    expect(await restored2.childrenOf(folderId), isEmpty);
  });
}
