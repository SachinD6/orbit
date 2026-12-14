import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';

Future<void> _pumpApp(
  WidgetTester tester, {
  required SecretStore store,
  required OrbitDatabase db,
  VaultSession? session,
}) async {
  tester.view.physicalSize = const Size(600, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        secretStoreProvider.overrideWithValue(store),
        databaseProvider.overrideWithValue(db),
        vaultSessionProvider.overrideWith((ref) => session),
      ],
      child: const OrbitApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('onboarding shows 24 words, confirms 3, then opens the library',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final store = InMemorySecretStore();
    final db = OrbitDatabase.memory();

    await _pumpApp(tester, store: store, db: db);

    expect(find.text('Recovery phrase'), findsOneWidget);
    final words = [
      for (var i = 0; i < 24; i++)
        tester.widget<Text>(find.byKey(ValueKey('phrase-word-$i'))).data!,
    ];
    expect(words, hasLength(24));
    expect(words.every((word) => word.isNotEmpty), isTrue);

    final copy = find.bySemanticsLabel('Copy recovery phrase');
    expect(copy, findsOneWidget);
    final copySize = tester.getSize(copy);
    expect(copySize.width, greaterThanOrEqualTo(48));
    expect(copySize.height, greaterThanOrEqualTo(48));

    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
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
    for (var i = 0; i < 20; i++) {
      if (find.text('This folder is empty.').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('This folder is empty.'), findsOneWidget);
    expect(await store.exists(), isTrue);

    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('restore with a valid phrase stores the key and opens the library',
      (tester) async {
    final store = InMemorySecretStore();
    final db = OrbitDatabase.memory();
    final key = generateMasterKey(random: Random(9));
    final phrase = encodePhrase(key);

    await _pumpApp(tester, store: store, db: db);

    await tester.ensureVisible(find.byKey(const ValueKey('restore-instead')));
    await tester.tap(find.byKey(const ValueKey('restore-instead')));
    await tester.pumpAndSettle();
    expect(find.text('Restore your vault'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('restore-phrase')), phrase);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.text('Restore vault'));
    for (var i = 0; i < 20; i++) {
      if (find.text('This folder is empty.').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('This folder is empty.'), findsOneWidget);
    expect(await store.readMasterKey(), key);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('restore rejects a phrase with a broken checksum', (tester) async {
    final store = InMemorySecretStore();
    final db = OrbitDatabase.memory();

    await _pumpApp(tester, store: store, db: db);
    await tester.ensureVisible(find.byKey(const ValueKey('restore-instead')));
    await tester.tap(find.byKey(const ValueKey('restore-instead')));
    await tester.pumpAndSettle();

    final words = List.filled(24, 'abandon');
    await tester.enterText(
      find.byKey(const ValueKey('restore-phrase')),
      words.join(' '),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.text('Restore vault'));
    await tester.pumpAndSettle();

    expect(
      find.text('Those words do not form a valid recovery phrase.'),
      findsOneWidget,
    );
    expect(await store.exists(), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('library shows its empty state with an unlocked session',
      (tester) async {
    final store = InMemorySecretStore();
    final key = generateMasterKey(random: Random(5));
    await store.writeMasterKey(key);
    final db = OrbitDatabase.memory();

    await _pumpApp(
      tester,
      store: store,
      db: db,
      session: VaultSession.fromMasterKey(key),
    );

    expect(find.text('Orbit'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('This folder is empty.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
