import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';

Future<void> _pumpApp(
  WidgetTester tester, {
  required SecretStore store,
  required OrbitDatabase db,
  VaultSession? session,
  Directory? root,
}) async {
  tester.view.physicalSize = const Size(600, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final appRoot = root ?? Directory.systemTemp.createTempSync('orbit-widget-');
  addTearDown(() {
    if (root == null) appRoot.deleteSync(recursive: true);
  });
  final gateway = await LocalGateway.open(appRoot);
  final metadataGateway = LocalMetadataGateway(appRoot);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        secretStoreProvider.overrideWithValue(store),
        databaseProvider.overrideWithValue(db),
        vaultSessionProvider.overrideWith((ref) => session),
        telegramGatewayProvider.overrideWithValue(gateway),
        metadataGatewayProvider.overrideWithValue(metadataGateway),
        appDirectoryProvider.overrideWithValue(appRoot),
      ],
      child: const OrbitApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpLibrary(WidgetTester tester) async {
  final store = InMemorySecretStore();
  final key = generateMasterKey(random: Random(5));
  await store.writeMasterKey(key);
  await _pumpApp(
    tester,
    store: store,
    db: OrbitDatabase.memory(),
    session: VaultSession.fromMasterKey(key),
  );
}

VaultService _service(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(OrbitApp)),
    listen: false,
  );
  return container.read(vaultServiceProvider);
}

Future<void> _createFolder(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip('New folder'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), name);
  await tester.tap(find.text('Create'));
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
    await tester.pumpAndSettle();

    expect(find.text('Import a file to get started.'), findsOneWidget);
    expect(await store.exists(), isTrue);

    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'restore with a valid phrase stores the key and opens the library',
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

    await tester.enterText(
        find.byKey(const ValueKey('restore-phrase')), phrase);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.text('Restore vault'));
    await tester.pumpAndSettle();

    expect(find.text('Import a file to get started.'), findsOneWidget);
    expect(await store.readMasterKey(), key);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('restore rejects a phrase with a broken checksum',
      (tester) async {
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
    await _pumpLibrary(tester);

    expect(find.text('Orbit'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Import a file to get started.'), findsOneWidget);
    expect(find.text('Import'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a fresh database rebuilds from the local metadata store',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('orbit-restart-');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = InMemorySecretStore();
    final key = generateMasterKey(random: Random(21));
    await store.writeMasterKey(key);
    final session = VaultSession.fromMasterKey(key);
    final firstDb = OrbitDatabase.memory();
    addTearDown(firstDb.close);

    await _pumpApp(
      tester,
      store: store,
      db: firstDb,
      session: session,
      root: root,
    );
    await _service(tester).importFile(null, 'kept.txt', utf8.encode('kept'));
    await tester.pumpAndSettle();
    expect(find.text('kept.txt'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    final secondDb = OrbitDatabase.memory();
    addTearDown(secondDb.close);
    await _pumpApp(
      tester,
      store: store,
      db: secondDb,
      session: session,
      root: root,
    );

    expect(find.text('kept.txt'), findsOneWidget);
    expect(await secondDb.allNodes(), hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('new folder dialog creates a row', (tester) async {
    await _pumpLibrary(tester);

    await _createFolder(tester, 'Photos');

    expect(find.text('Photos'), findsOneWidget);
    expect(await _service(tester).childrenOf(null), hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('delete moves a folder to Trash and restore returns it',
      (tester) async {
    await _pumpLibrary(tester);
    await _createFolder(tester, 'Archive');
    expect(find.text('Archive'), findsOneWidget);

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Archive'), findsNothing);

    await tester.tap(find.byTooltip('Trash'));
    await tester.pumpAndSettle();
    expect(find.text('Trash'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);

    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Trash is empty.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Archive'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a text file previews and deletes to Trash', (tester) async {
    await _pumpLibrary(tester);
    await _service(tester)
        .importFile(null, 'notes.txt', utf8.encode('hello orbit'));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsOneWidget);

    await tester.tap(find.text('notes.txt'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'hello orbit',
    );
    expect(find.text('notes.txt'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsNothing);

    await tester.tap(find.byTooltip('Trash'));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an image previews with its name as the semantic label',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpLibrary(tester);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
      '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    await _service(tester).importFile(null, 'pixel.png', png);
    await tester.pumpAndSettle();

    await tester.tap(find.text('pixel.png'));
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.semanticLabel, 'pixel.png');
    expect(find.text('Preview not available yet'), findsNothing);

    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
