import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/ocr/ocr_service.dart';
import 'package:orbit/ocr/ocr_settings.dart';
import 'package:orbit/ui/theme_store.dart';
import 'package:orbit/ui/tokens.dart';
import 'package:orbit/viewer/ocr_sheet.dart';
import 'package:orbit/viewer/viewer_screen.dart';

import 'ui_harness.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

Future<void> _openViewer(
  WidgetTester tester,
  String nodeId,
  String name,
) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ViewerScreen(nodeId: nodeId, name: name),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<UiApp> _startWithOcr(
  WidgetTester tester,
  FakeOcrService fake, {
  bool enabled = true,
  double width = 600,
  double height = 1600,
}) async {
  final app = await startUi(
    tester,
    width: width,
    height: height,
    overrides: [ocrServiceProvider.overrideWithValue(fake)],
  );
  if (enabled) await OcrSettingsStore(app.db).save(true);
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('OCR action stays hidden while opt-in is off', (tester) async {
    final fake = FakeOcrService(text: 'Invoice total 42');
    final app = await _startWithOcr(tester, fake, enabled: false);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');

    expect(find.byKey(const ValueKey('viewer-ocr')), findsNothing);
    expect(fake.imageCalls, 0);
    await stopUi(tester);
  });

  testWidgets('explicit OCR action shows text and saves OCR and tags',
      (tester) async {
    final fake = FakeOcrService(
      text: 'Invoice total 42 dollars',
      suggestedTags: const ['Invoice', ' receipt '],
    );
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');

    expect(fake.imageCalls, 0);
    final action = find.byKey(const ValueKey('viewer-ocr'));
    expect(action, findsOneWidget);

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(fake.imageCalls, 1);
    expect(fake.lastImageName, 'scan.png');
    expect(find.byKey(const ValueKey('ocr-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('ocr-text')), findsOneWidget);
    final text = tester
        .widget<SelectableText>(find.byKey(const ValueKey('ocr-text')))
        .data;
    expect(text, 'Invoice total 42 dollars');
    expect(find.text('invoice'), findsOneWidget);
    expect(find.text('receipt'), findsOneWidget);
    expect(find.textContaining('Runs on this phone'), findsOneWidget);

    final stored = await app.db.ocrFor(id);
    expect(stored!.text, 'Invoice total 42 dollars');
    expect(stored.versionId, isNotNull);
    final tags = await app.db.tagsFor(id);
    expect(tags.map((entry) => entry.tag), containsAll(['invoice', 'receipt']));
    expect(
      tags.firstWhere((entry) => entry.tag == 'receipt').source,
      'auto',
    );
    await stopUi(tester);
  });

  testWidgets('adding and removing tags persists immediately', (tester) async {
    final fake = FakeOcrService(
      text: 'Receipt for lunch',
      suggestedTags: const ['receipt'],
    );
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');
    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('ocr-tag-field')),
      '  Tax   2024 ',
    );
    await tester.tap(find.byKey(const ValueKey('ocr-tag-add')));
    await tester.pumpAndSettle();
    expect(find.text('tax 2024'), findsOneWidget);
    var tags = await app.db.tagsFor(id);
    expect(tags.map((entry) => entry.tag), contains('tax 2024'));
    expect(
      tags.firstWhere((entry) => entry.tag == 'tax 2024').source,
      'user',
    );

    await tester.tap(find.byTooltip('Remove tag receipt'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ocr-tag-receipt')), findsNothing);
    tags = await app.db.tagsFor(id);
    expect(tags.map((entry) => entry.tag), isNot(contains('receipt')));
    expect(tags.map((entry) => entry.tag), contains('tax 2024'));
    await stopUi(tester);
  });

  testWidgets('unavailable service shows local notice without scanning',
      (tester) async {
    final fake = FakeOcrService(available: false);
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');
    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();

    expect(fake.imageCalls, 0);
    expect(
      find.text('On-device OCR is not available on this device.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ocr-tag-field')), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('error state is localized and retry recovers', (tester) async {
    final fake = FakeOcrService(failWith: const OcrException('boom'));
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');
    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();

    expect(find.text('Could not read text from this file.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ocr-retry')), findsOneWidget);

    fake.failWith = null;
    fake.text = 'Recovered text';
    await tester.tap(find.byKey(const ValueKey('ocr-retry')));
    await tester.pumpAndSettle();
    expect(find.text('Recovered text'), findsOneWidget);
    expect((await app.db.ocrFor(id))!.text, 'Recovered text');
    await stopUi(tester);
  });

  testWidgets('empty result shows empty state and still allows tags',
      (tester) async {
    final fake = FakeOcrService(text: '');
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');
    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();

    expect(find.text('No text found in this file.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('ocr-tag-field')),
      'manual',
    );
    await tester.tap(find.byKey(const ValueKey('ocr-tag-add')));
    await tester.pumpAndSettle();
    expect(
      (await app.db.tagsFor(id)).map((entry) => entry.tag),
      contains('manual'),
    );
    await stopUi(tester);
  });

  testWidgets('PDF OCR decrypts to a temp file and deletes it', (tester) async {
    final fake = FakeOcrService(text: 'PDF text');
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'doc.pdf',
      utf8.encode('%PDF-1.4 test'),
    );
    await tester.pumpAndSettle();
    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: OcrSheet(nodeId: id, name: 'doc.pdf'),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 100 && fake.pdfCalls == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(fake.pdfCalls, 1);
    expect(fake.lastMaxPages, maxOcrPdfPages);
    expect(fake.lastPdfPath, isNotNull);
    expect(File(fake.lastPdfPath!).existsSync(), isFalse);
    expect((await app.db.ocrFor(id))!.text, 'PDF text');
    await stopUi(tester);
  });

  testWidgets('search finds files by OCR text and tags and opens images',
      (tester) async {
    final fake = FakeOcrService(text: 'Electricity bill');
    final app = await startUi(
      tester,
      overrides: [ocrServiceProvider.overrideWithValue(fake)],
    );
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await app.service.importFile(null, 'second.png', base64Decode(_png));
    await app.db.saveOcr(
      nodeId: id,
      versionId: 'v1',
      text: 'Electricity bill March',
      updatedAt: 1,
    );
    await app.db.upsertTags(
      id,
      [(tag: 'utilities', source: 'user', createdAt: 1)],
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nav-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('search-field')),
      'utilities',
    );
    await tester.pumpAndSettle();
    expect(find.text('scan.png'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('search-field')),
      'electricity',
    );
    await tester.pumpAndSettle();
    expect(find.text('scan.png'), findsOneWidget);
    await tester.tap(find.text('scan.png'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-pager')), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('reopening the sheet loads saved OCR and tags without rescanning',
      (tester) async {
    final fake = FakeOcrService(
      text: 'Invoice saved',
      suggestedTags: const ['receipt'],
    );
    final app = await _startWithOcr(tester, fake);
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');
    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();
    expect(fake.imageCalls, 1);

    await tester.tap(find.byKey(const ValueKey('ocr-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ocr-sheet')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();
    expect(fake.imageCalls, 1);
    expect(
      tester
          .widget<SelectableText>(find.byKey(const ValueKey('ocr-text')))
          .data,
      'Invoice saved',
    );
    expect(find.text('receipt'), findsOneWidget);
    expect(find.byKey(const ValueKey('ocr-scan-again')), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('OCR sheet fits 200 percent text in dark mode', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => setOrbitDarkMode(false));
    final fake = FakeOcrService(
      text: 'Invoice for electricity and internet services ' * 30,
      suggestedTags: [
        for (var i = 0; i < 8; i++) 'Very long tag number $i',
      ],
    );
    final app = await _startWithOcr(
      tester,
      fake,
      width: 360,
      height: 900,
    );
    final id = await app.service.importFile(
      null,
      'scan.png',
      base64Decode(_png),
    );
    await ThemeModeStore(app.db).save(ThemeMode.dark);
    await tester.pumpAndSettle();
    await _openViewer(tester, id, 'scan.png');
    await tester.tap(find.byKey(const ValueKey('viewer-ocr')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final sheet = find.byKey(const ValueKey('ocr-sheet'));
    expect(sheet, findsOneWidget);
    expect(
      Theme.of(tester.element(sheet)).brightness,
      Brightness.dark,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ocr-tag-field')));
    await tester.enterText(
      find.byKey(const ValueKey('ocr-tag-field')),
      'custom tag',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ocr-tag-add')));
    await tester.tap(find.byKey(const ValueKey('ocr-tag-add')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      (await app.db.tagsFor(id)).map((entry) => entry.tag),
      contains('custom tag'),
    );
    await stopUi(tester);
  });
}
