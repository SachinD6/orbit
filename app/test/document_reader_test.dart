import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/settings/backup_rules.dart';
import 'package:orbit/viewer/document_reader.dart';
import 'package:orbit/viewer/viewer_screen.dart';

import 'ui_harness.dart';

Future<void> _openViewer(
  WidgetTester tester,
  ViewerScreen viewer,
) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    navigator.push<void>(
      MaterialPageRoute<void>(builder: (_) => viewer),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _waitForScale(
  WidgetTester tester,
  UiApp app,
  String expected,
) async {
  for (var i = 0; i < 80; i++) {
    final value = await tester.runAsync(
      () => readSetting(app.db, documentFontScaleSettingKey),
    );
    if (value == expected) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  final value = await tester.runAsync(
    () => readSetting(app.db, documentFontScaleSettingKey),
  );
  expect(value, expected);
}

SelectableText _documentText(WidgetTester tester) =>
    tester.widget<SelectableText>(find.byType(SelectableText));

void main() {
  testWidgets('font controls scale document text and persist the setting',
      (tester) async {
    final app = await startUi(tester, width: 390, height: 900);
    final id = await app.service.importFile(
      null,
      'notes.txt',
      utf8.encode('Alpha beta alpha gamma ALPHA beta'),
    );
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'notes.txt'),
    );

    expect(find.byKey(const ValueKey('document-preview')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('document-preview-badge')), findsOneWidget);
    final base = _documentText(tester).style!.fontSize!;
    expect(base, 15);

    await tester.tap(find.byKey(const ValueKey('document-font-inc')));
    await tester.pump();
    final larger = _documentText(tester).style!.fontSize!;
    expect(larger, greaterThan(base));
    await _waitForScale(tester, app, '1.1');

    await tester.tap(find.byKey(const ValueKey('document-font-dec')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('document-font-dec')));
    await tester.pump();
    final smaller = _documentText(tester).style!.fontSize!;
    expect(smaller, lessThan(base));
    await _waitForScale(tester, app, '0.9');

    await tester.tap(find.byKey(const ValueKey('document-font-reset')));
    await tester.pump();
    expect(_documentText(tester).style!.fontSize!, base);
    await _waitForScale(tester, app, '1.0');
    await stopUi(tester);
  });

  testWidgets('document find counts, steps, highlights and handles no match',
      (tester) async {
    final app = await startUi(tester, width: 390, height: 900);
    const body = 'Alpha beta alpha gamma ALPHA beta';
    final id = await app.service.importFile(
      null,
      'notes.txt',
      utf8.encode(body),
    );
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'notes.txt'),
    );

    await tester.tap(find.byKey(const ValueKey('document-find')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('document-find-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('document-find-count')), findsOneWidget);
    expect(find.text('0 of 0'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('document-find-field')),
      'alpha',
    );
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
    final highlighted = _documentText(tester);
    expect(highlighted.textSpan, isNotNull);
    expect(highlighted.textSpan!.toPlainText(), body);
    final spans = highlighted.textSpan!.children!.whereType<TextSpan>();
    expect(
      spans.where((span) => span.style?.backgroundColor != null).length,
      3,
    );

    await tester.tap(find.byKey(const ValueKey('document-find-next')));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('document-find-next')));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('document-find-next')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('document-find-prev')));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('document-find-field')),
      'missing',
    );
    await tester.pumpAndSettle();
    expect(find.text('0 of 0'), findsOneWidget);
    expect(find.byKey(const ValueKey('document-find-empty')), findsOneWidget);
    expect(find.text('No matches'), findsOneWidget);
    expect(_documentText(tester).textSpan, isNull);
    expect(_documentText(tester).data, body);

    await tester.tap(find.byKey(const ValueKey('document-find-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('document-find-field')), findsNothing);
    expect(
        find.byKey(const ValueKey('document-reader-toolbar')), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('monospace document controls fit 200 percent text with find open',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await startUi(tester, width: 360, height: 900);
    const code = 'void main() {\n'
        '  print("alpha one");\n'
        '  print("alpha two");\n'
        '}\n';
    final id = await app.service.importFile(
      null,
      'main.dart',
      utf8.encode(code),
    );
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'main.dart'),
    );
    expect(find.byKey(const ValueKey('document-preview')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final base = _documentText(tester).style!;
    expect(base.fontFamily, 'monospace');
    await tester.tap(find.byKey(const ValueKey('document-font-inc')));
    await tester.pump();
    expect(_documentText(tester).style!.fontSize!, greaterThan(base.fontSize!));

    await tester.tap(find.byKey(const ValueKey('document-find')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('document-find-field')),
      'alpha',
    );
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final finder in [
      find.byKey(const ValueKey('document-font-dec')),
      find.byKey(const ValueKey('document-font-inc')),
      find.byKey(const ValueKey('document-font-reset')),
      find.byKey(const ValueKey('document-find')),
      find.byKey(const ValueKey('document-find-field')),
      find.byKey(const ValueKey('document-find-next')),
      find.byKey(const ValueKey('document-find-prev')),
      find.byKey(const ValueKey('document-find-close')),
    ]) {
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
      expect(rect.bottom, lessThanOrEqualTo(900));
    }
    await stopUi(tester);
  });
}
