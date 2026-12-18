import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/library/tags_screen.dart';

import 'ui_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _openTags(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(Scaffold).first)).push(
    MaterialPageRoute<void>(builder: (_) => const TagsScreen()),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tags screen shows an empty state without tags', (tester) async {
    await startUi(tester);
    await _openTags(tester);

    expect(find.byKey(const ValueKey('tags-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('tags-empty')), findsOneWidget);
    expect(find.text('No tags yet'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await stopUi(tester);
  });

  testWidgets(
      'tags screen lists, searches, opens files, renames, and deletes tags',
      (tester) async {
    final app = await startUi(tester);
    final a = await app.service.importFile(
      null,
      'alpha.txt',
      utf8.encode('a'),
    );
    final b = await app.service.importFile(
      null,
      'beta.txt',
      utf8.encode('b'),
    );
    await app.db.upsertTags(a, [
      (tag: 'invoices', source: 'user', createdAt: 1),
      (tag: 'tax', source: 'user', createdAt: 2),
    ]);
    await app.db.upsertTags(b, [
      (tag: 'invoices', source: 'user', createdAt: 3),
    ]);
    await tester.pumpAndSettle();
    await _openTags(tester);

    expect(find.byKey(const ValueKey('tags-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-row-invoices')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-row-tax')), findsOneWidget);
    expect(find.text('invoices'), findsOneWidget);
    expect(find.text('2 files'), findsOneWidget);
    expect(find.text('1 file'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('tags-search-field')),
      'tax',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-row-tax')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-row-invoices')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tags-search-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-row-invoices')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tag-row-invoices')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-files-sheet')), findsOneWidget);
    expect(find.byKey(ValueKey('tag-file-$a')), findsOneWidget);
    expect(find.byKey(ValueKey('tag-file-$b')), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const ValueKey('tag-files-sheet'))),
    ).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tag-rename-invoices')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tag-rename-field')),
      'bills',
    );
    await tester.tap(find.byKey(const ValueKey('tag-rename-save')));
    await _settle(tester);
    await _settle(tester);
    expect(find.byKey(const ValueKey('tag-row-bills')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-row-invoices')), findsNothing);
    expect(
      (await app.db.allTags()).map((tag) => tag.tag),
      containsAll(['bills', 'tax']),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tag-delete-tax')));
    await tester.pumpAndSettle();
    expect(find.text('Delete tag?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tag-delete-confirm')));
    await _settle(tester);
    await _settle(tester);
    expect(find.byKey(const ValueKey('tag-row-tax')), findsNothing);
    expect(find.text('Tag deleted.'), findsOneWidget);
    expect(
      (await app.db.allTags()).map((tag) => tag.tag),
      isNot(contains('tax')),
    );

    await stopUi(tester);
  });

  testWidgets('tags screen lays out at 200 percent text scale', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await startUi(tester);
    final file = await app.service.importFile(
      null,
      'long-name-for-tags.txt',
      utf8.encode('x'),
    );
    await app.db.upsertTags(file, [
      (tag: 'a-long-tag-name-for-scaling', source: 'user', createdAt: 1),
    ]);
    await tester.pumpAndSettle();
    await _openTags(tester);
    expect(
      find.byKey(const ValueKey('tag-row-a-long-tag-name-for-scaling')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await stopUi(tester);
  });
}
