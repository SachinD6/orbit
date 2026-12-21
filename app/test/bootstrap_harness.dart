import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_environment.dart';

import 'sqlcipher_host.dart';
import 'package:orbit/vault/vault_service.dart';

/// Runs the real [VaultEnvironment.open] in the test's real async zone.
/// File IO started inside fake async never completes, so Bootstrap gets a
/// future the test completes after the widget has asked for it.
class TestVaultOpener {
  Directory? _support;
  VaultSession? _session;
  VaultOpenIntent? _intent;
  Completer<VaultEnvironment>? _completer;

  bool get isPending => _completer != null;

  Future<VaultEnvironment> call(
    Directory support,
    VaultSession session,
    VaultOpenIntent intent,
  ) {
    _support = support;
    _session = session;
    _intent = intent;
    final completer = Completer<VaultEnvironment>();
    _completer = completer;
    return completer.future;
  }

  Future<void> openIfPending(WidgetTester tester) async {
    ensureHostSqlCipherForTests();
    final completer = _completer;
    final support = _support;
    final session = _session;
    final intent = _intent;
    if (completer == null || support == null || session == null) return;
    _completer = null;
    _support = null;
    _session = null;
    _intent = null;
    await tester.runAsync(() async {
      try {
        completer.complete(
          await VaultEnvironment.open(
            support: support,
            session: session,
            intent: intent ?? VaultOpenIntent.reopen,
          ),
        );
      } on Object catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
  }
}

Directory tempSupport() {
  final dir = Directory.systemTemp.createTempSync('orbit-bootstrap-');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

Future<void> settleOpen(WidgetTester tester, TestVaultOpener opener) async {
  for (var i = 0; i < 6 && !opener.isPending; i++) {
    await tester.pump();
  }
  await opener.openIfPending(tester);
  await tester.pumpAndSettle();
}

Future<TestVaultOpener> pumpBootstrap(
  WidgetTester tester, {
  required SecretStore store,
  required Directory support,
  BootstrapStart? start,
  TelegramCredentialStore? telegramCredentialStore,
}) async {
  ensureHostSqlCipherForTests();
  tester.view.physicalSize = const Size(600, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opener = TestVaultOpener();
  await tester.pumpWidget(
    Bootstrap(
      secretStore: store,
      supportDirectory: support,
      start: start,
      openEnvironment: opener.call,
      telegramCredentialStore: telegramCredentialStore,
    ),
  );
  await settleOpen(tester, opener);
  return opener;
}

Future<void> stopApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

List<String> phraseWords(WidgetTester tester) => [
      for (var i = 0; i < 24; i++)
        tester.widget<Text>(find.byKey(ValueKey('phrase-word-$i'))).data!,
    ];

Future<void> startCreateFlow(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('create-vault')));
  await tester.tap(find.byKey(const ValueKey('create-vault')));
  await tester.pumpAndSettle();
}

Future<void> confirmAndCreate(
  WidgetTester tester,
  List<String> words,
  TestVaultOpener opener,
) async {
  await tester.ensureVisible(find.text('I saved it'));
  await tester.tap(find.text('I saved it'));
  await tester.pumpAndSettle();
  for (var i = 0; i < 3; i++) {
    final field = tester.widget<TextField>(
      find.byKey(ValueKey('confirm-word-$i')),
    );
    final position = int.parse(
      RegExp(r'\d+').firstMatch(field.decoration!.labelText!)!.group(0)!,
    );
    await tester.enterText(
      find.byKey(ValueKey('confirm-word-$i')),
      words[position - 1],
    );
  }
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.ensureVisible(find.text('Create vault'));
  await tester.tap(find.text('Create vault'));
  await settleOpen(tester, opener);
}

VaultService readVaultService(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(OrbitApp)),
    listen: false,
  );
  return container.read(vaultServiceProvider);
}

class BrokenSecretStore implements SecretStore {
  var deleted = false;

  @override
  Future<void> deleteMasterKey() async {
    deleted = true;
  }

  @override
  Future<bool> exists() async => !deleted;

  @override
  Future<Uint8List?> readMasterKey() async {
    throw const SecretStoreError('stored master key is not valid base64');
  }

  @override
  Future<void> writeMasterKey(List<int> key) async {}
}
