import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/library/trash_screen.dart';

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

Future<void> _openTrash(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(Scaffold).first)).push(
    MaterialPageRoute<void>(builder: (_) => const TrashScreen()),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('trash rows show size, deleted date, origin, and restore',
      (tester) async {
    final app = await startUi(tester);
    final archive = await app.service.createFolder(null, 'Archive');
    final id = await app.service.importFile(
      archive,
      'report.txt',
      utf8.encode('hello'),
    );
    await app.service.delete(id);
    await tester.pumpAndSettle();
    await _openTrash(tester);

    expect(find.byKey(const ValueKey('trash-screen')), findsOneWidget);
    expect(find.text('report.txt'), findsOneWidget);
    expect(find.textContaining('5 B'), findsOneWidget);
    expect(find.textContaining('Deleted '), findsOneWidget);
    expect(find.text('Vault / Archive'), findsOneWidget);
    expect(find.byKey(const ValueKey('trash-empty')), findsOneWidget);
    expect(find.text('1 item'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('trash-restore-$id')));
    await _settle(tester);
    expect(find.text('Trash is empty.'), findsOneWidget);
    expect(find.byKey(const ValueKey('trash-empty')), findsNothing);
    expect(
      (await app.service.childrenOf(archive)).map((row) => row.id),
      contains(id),
    );

    await stopUi(tester);
  });

  testWidgets('trash multi-select batch restores selected rows',
      (tester) async {
    final app = await startUi(tester);
    final a = await app.service.importFile(
      null,
      'a.txt',
      utf8.encode('a'),
    );
    final b = await app.service.importFile(
      null,
      'b.txt',
      utf8.encode('b'),
    );
    await app.service.deleteMany([a, b]);
    await tester.pumpAndSettle();
    await _openTrash(tester);
    expect(find.text('2 items'), findsOneWidget);

    await tester.longPress(find.text('a.txt'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('selection-bar')), findsOneWidget);
    final checkbox =
        tester.widget<Checkbox>(find.byKey(ValueKey('trash-check-$a')));
    expect(checkbox.value, isTrue);

    await tester.tap(find.byKey(const ValueKey('selection-select-all')));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trash-batch-restore')));
    await _settle(tester);
    expect(find.text('Trash is empty.'), findsOneWidget);
    expect(
      (await app.service.childrenOf(null)).map((row) => row.id),
      containsAll([a, b]),
    );

    await stopUi(tester);
  });

  testWidgets('trash single purge confirms and empty trash clears the rest',
      (tester) async {
    final app = await startUi(tester);
    final a = await app.service.importFile(
      null,
      'a.txt',
      utf8.encode('a'),
    );
    final b = await app.service.importFile(
      null,
      'b.txt',
      utf8.encode('b'),
    );
    await app.service.deleteMany([a, b]);
    await tester.pumpAndSettle();
    await _openTrash(tester);

    await tester.tap(find.byKey(ValueKey('trash-purge-$a')));
    await tester.pumpAndSettle();
    expect(find.text('Delete permanently?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trash-purge-confirm')));
    await _settle(tester);
    expect(find.text('a.txt'), findsNothing);
    expect(find.text('Deleted a.txt.'), findsOneWidget);
    expect(await app.db.orbitNodeById(a), isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trash-empty')));
    await tester.pumpAndSettle();
    expect(find.text('Empty trash?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('b.txt'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('trash-empty')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trash-empty-confirm')));
    await _settle(tester);
    expect(find.text('Trash is empty.'), findsOneWidget);
    expect(await app.service.trash(), isEmpty);
    expect(await app.db.orbitNodeById(b), isNull);

    await stopUi(tester);
  });

  testWidgets('trash batch purge confirms and removes selected rows',
      (tester) async {
    final app = await startUi(tester);
    final a = await app.service.importFile(
      null,
      'a.txt',
      utf8.encode('a'),
    );
    final b = await app.service.importFile(
      null,
      'b.txt',
      utf8.encode('b'),
    );
    await app.service.deleteMany([a, b]);
    await tester.pumpAndSettle();
    await _openTrash(tester);

    await tester.longPress(find.text('a.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection-select-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trash-batch-purge')));
    await tester.pumpAndSettle();
    expect(find.text('Delete permanently?'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('trash-batch-purge-confirm')),
    );
    await _settle(tester);
    expect(find.text('Trash is empty.'), findsOneWidget);
    expect(await app.service.trash(), isEmpty);
    expect(
      await app.service.childrenOf(null).then((rows) => rows.length),
      0,
    );

    await stopUi(tester);
  });
}
