import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_environment.dart';

import 'sqlcipher_host.dart';

void main() {
  ensureHostSqlCipherForTests();
  test('two phrases never share a database or local gateway', () async {
    final support = await Directory.systemTemp.createTemp('orbit-env');
    addTearDown(() => support.delete(recursive: true));

    final keyA = generateMasterKey(random: Random(1));
    final keyB = generateMasterKey(random: Random(2));
    final envA = await VaultEnvironment.open(
      support: support,
      session: VaultSession.fromMasterKey(keyA),
    );
    final envB = await VaultEnvironment.open(
      support: support,
      session: VaultSession.fromMasterKey(keyB),
    );
    addTearDown(() async {
      await envA.close();
      await envB.close();
    });

    expect(envA.root.path, isNot(envB.root.path));
    const clock = HybridClock(
      physicalMillis: 1800000000000,
      counter: 0,
      deviceId: 'env-test',
    );
    await envA.db.saveNode(
      OrbitNode(
        id: 'node-a',
        parentId: null,
        name: 'Only in A',
        kind: NodeKind.fileNode,
        createdClock: clock,
        updatedClock: clock,
      ),
    );

    expect(await envA.db.allNodes(), hasLength(1));
    expect(await envB.db.allNodes(), isEmpty);

    // Reopening the same phrase sees its own data.
    await envA.close();
    final reopened = await VaultEnvironment.open(
      support: support,
      session: VaultSession.fromMasterKey(keyA),
    );
    addTearDown(reopened.close);
    expect((await reopened.db.allNodes()).single.name, 'Only in A');
  }, skip: hostSqlCipherSkipReason);
}
