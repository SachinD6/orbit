import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:path/path.dart' as p;

import 'bootstrap_harness.dart';

void main() {
  testWidgets('bootstrap keeps data scoped to the phrase on one install',
      (tester) async {
    final support = tempSupport();
    final store = InMemorySecretStore();

    final opener = await pumpBootstrap(
      tester,
      store: store,
      support: support,
    );
    await tester.tap(find.byKey(const ValueKey('create-vault')));
    await settleOpen(tester, opener);
    final keyA = await store.readMasterKey();
    expect(keyA, isNotNull);
    await readVaultService(tester).createFolder(null, 'Only in A');
    await tester.pumpAndSettle();
    expect(find.text('Only in A'), findsOneWidget);
    await stopApp(tester);

    final keyB = generateMasterKey(random: Random(77));
    await store.writeMasterKey(keyB);
    await pumpBootstrap(
      tester,
      store: store,
      support: support,
      start: BootstrapStart.withKey(keyB),
    );
    expect(find.text('Only in A'), findsNothing);
    expect(find.byKey(const ValueKey('category-images')), findsOneWidget);
    await stopApp(tester);

    await store.writeMasterKey(keyA!);
    await pumpBootstrap(
      tester,
      store: store,
      support: support,
      start: BootstrapStart.withKey(keyA),
    );
    expect(find.text('Only in A'), findsOneWidget);

    await stopApp(tester);
  });

  testWidgets('a corrupt stored key shows the failure screen and starts over',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final support = tempSupport();
    final store = BrokenSecretStore();
    final sentinel = File(
      p.join(support.path, 'orbit', 'left-behind', 'keep.txt'),
    )..createSync(recursive: true);

    await pumpBootstrap(tester, store: store, support: support);

    expect(
      find.byKey(const ValueKey('bootstrap-failure-title')),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Start over'), findsOneWidget);
    expect(find.bySemanticsLabel('Retry opening the vault'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Start over and remove local access'),
      findsOneWidget,
    );
    for (final key in const [
      ValueKey('bootstrap-retry'),
      ValueKey('bootstrap-start-over'),
    ]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
    }

    await tester.tap(find.byKey(const ValueKey('bootstrap-retry')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('bootstrap-failure-title')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('bootstrap-start-over')));
    await tester.pumpAndSettle();
    expect(find.text('Start over?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-start-over')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('create-vault')), findsOneWidget);
    expect(store.deleted, isTrue);
    // No session means no known vault. Never guess and delete other vaults.
    expect(sentinel.existsSync(), isTrue);
    expect(Directory(p.join(support.path, 'orbit')).existsSync(), isTrue);

    semantics.dispose();
    await stopApp(tester);
  });

  testWidgets('start over removes TDLib session dirs and database key',
      (tester) async {
    final support = tempSupport();
    final store = BrokenSecretStore();
    final telegram = InMemoryTelegramCredentialStore();
    await telegram.saveCredentials(
      apiId: 4242,
      apiHash: 'hash',
      chatId: '777',
      backend: vaultBackendTelegram,
    );
    await telegram.readOrCreateTdlibDatabaseKeyHex();
    final tdlib = Directory(p.join(support.path, 'orbit', 'telegram-tdlib'))
      ..createSync(recursive: true);
    File(p.join(tdlib.path, 'db')).writeAsStringSync('session');
    final tdlibTmp = Directory(p.join(support.path, 'orbit', 'telegram-tmp'))
      ..createSync(recursive: true);
    File(p.join(tdlibTmp.path, 'cache')).writeAsStringSync('temp');
    final keep = File(
      p.join(support.path, 'orbit', 'other-vault', 'keep.txt'),
    )
      ..createSync(recursive: true)
      ..writeAsStringSync('keep');

    await pumpBootstrap(
      tester,
      store: store,
      support: support,
      telegramCredentialStore: telegram,
    );
    await tester.tap(find.byKey(const ValueKey('bootstrap-start-over')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-start-over')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('create-vault')), findsOneWidget);
    expect(store.deleted, isTrue);
    expect(telegram.values, isEmpty);
    expect(tdlib.existsSync(), isFalse);
    expect(tdlibTmp.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
    await stopApp(tester);
  });

  testWidgets('start over failure is shown when cleanup cannot complete',
      (tester) async {
    final support = tempSupport();
    final store = BrokenSecretStore();
    final telegram = _FailingTelegramStore();
    await pumpBootstrap(
      tester,
      store: store,
      support: support,
      telegramCredentialStore: telegram,
    );
    await tester.tap(find.byKey(const ValueKey('bootstrap-start-over')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-start-over')));
    await tester.pumpAndSettle();

    expect(
      find.text('The local vault could not be reset.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('create-vault')), findsNothing);
    await stopApp(tester);
  });

  testWidgets('an unreadable local vault shows failure and deletes only it',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final support = tempSupport();
    final store = InMemorySecretStore();
    final key = generateMasterKey(random: Random(41));
    await store.writeMasterKey(key);
    final session = VaultSession.fromMasterKey(key);
    final scoped = Directory(p.join(support.path, 'orbit', session.vaultId));
    File(p.join(scoped.path, 'gateway', 'index.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync('not json');
    final other = Directory(p.join(support.path, 'orbit', 'other-vault'))
      ..createSync(recursive: true);
    final keep = File(p.join(other.path, 'keep.txt'))
      ..writeAsStringSync('keep');

    await pumpBootstrap(tester, store: store, support: support);

    expect(
      find.byKey(const ValueKey('bootstrap-failure-title')),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Start over'), findsOneWidget);
    expect(find.bySemanticsLabel('Retry opening the vault'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('bootstrap-retry'))).height,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(find.byKey(const ValueKey('bootstrap-start-over')));
    await tester.pumpAndSettle();
    expect(find.text('Start over?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-start-over')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('create-vault')), findsOneWidget);
    expect(await store.exists(), isFalse);
    expect(scoped.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
    expect(keep.existsSync(), isTrue);

    semantics.dispose();
    await stopApp(tester);
  });
}

class _FailingTelegramStore extends InMemoryTelegramCredentialStore {
  @override
  Future<void> deleteTdlibDatabaseKey() async {
    throw StateError('cleanup failed');
  }
}
