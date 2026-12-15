import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';

import 'sqlcipher_host.dart';
import 'ui_harness.dart';

int _sequence = 0;

HybridClock _clock() {
  _sequence++;
  return HybridClock(
    physicalMillis: 1700000000000 + _sequence,
    counter: _sequence,
    deviceId: 'paging-test',
  );
}

OrbitNode _node(
  String id,
  String name, {
  String? parentId,
  NodeKind kind = NodeKind.folder,
  bool deleted = false,
}) {
  final clock = _clock();
  final node = OrbitNode(
    id: id,
    parentId: parentId,
    name: name,
    kind: kind,
    createdClock: clock,
    updatedClock: clock,
  );
  if (deleted) node.deletedClock = _clock();
  return node;
}

Future<void> _until(bool Function() check) async {
  for (var i = 0; i < 200 && !check(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  if (!check()) fail('condition was not met in time');
}

void main() {
  ensureHostSqlCipherForTests();

  group('childrenPage', () {
    late OrbitDatabase db;

    setUp(() {
      db = OrbitDatabase.memory();
    });

    tearDown(() async {
      await db.close();
    });

    // Folders first, then case-sensitive (binary) names, then id.
    const expectedIds = [
      'f-alpha',
      'f-beta',
      'f-zeta',
      'file-10',
      'file-apple-cap',
      'file-banana',
      'file-apple-lower',
      'dup-a',
      'dup-b',
      'file-zebra',
    ];

    Future<void> seedMixedFolder() async {
      await db.saveNode(_node('parent', 'parent'));
      await db.saveNode(_node('f-zeta', 'zeta', parentId: 'parent'));
      await db.saveNode(_node('f-alpha', 'Alpha', parentId: 'parent'));
      await db.saveNode(_node('f-beta', 'Beta', parentId: 'parent'));
      await db.saveNode(
        _node('file-zebra', 'zebra.txt',
            parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node('dup-b', 'dup.txt', parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node('file-apple-lower', 'apple.txt',
            parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node('file-banana', 'Banana.txt',
            parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node('file-apple-cap', 'Apple.txt',
            parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node('file-10', '10.txt', parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node('dup-a', 'dup.txt', parentId: 'parent', kind: NodeKind.fileNode),
      );
      await db.saveNode(
        _node(
          'gone',
          '0-gone.txt',
          parentId: 'parent',
          kind: NodeKind.fileNode,
          deleted: true,
        ),
      );
    }

    test('pages are disjoint, ordered, and union to childrenOf', () async {
      await seedMixedFolder();

      final all = await db.childrenOf('parent');
      expect(all.map((row) => row.id).toList(), expectedIds);

      final seen = <String>[];
      String? cursor;
      var pages = 0;
      while (true) {
        final page = await db.childrenPage(
          'parent',
          limit: 3,
          afterKindNameId: cursor,
        );
        pages++;
        if (page.isEmpty) break;
        seen.addAll(page.map((row) => row.id));
        cursor = childrenPageCursorOf(page.last);
        if (pages > 20) fail('paging did not terminate');
      }

      expect(pages, 5);
      expect(seen, expectedIds);
      expect(seen.toSet(), hasLength(seen.length));

      final empty = await db.childrenPage(
        'parent',
        limit: 3,
        afterKindNameId: cursor,
      );
      expect(empty, isEmpty);
    });

    test('a plain row id works as the cursor', () async {
      await seedMixedFolder();

      final page = await db.childrenPage(
        'parent',
        limit: 2,
        afterKindNameId: 'f-beta',
      );
      expect(page.map((row) => row.id).toList(), ['f-zeta', 'file-10']);
    });

    test('root and empty folders page correctly', () async {
      await seedMixedFolder();

      final root = await db.childrenPage(null, limit: 1, afterKindNameId: null);
      expect(root.map((row) => row.id).toList(), ['parent']);

      final afterRoot = await db.childrenPage(
        null,
        limit: 1,
        afterKindNameId: childrenPageCursorOf(root.single),
      );
      expect(afterRoot, isEmpty);

      expect(
        await db.childrenPage('f-alpha', limit: 10, afterKindNameId: null),
        isEmpty,
      );
    });

    test('a non-positive limit is rejected', () async {
      await expectLater(
        db.childrenPage('parent', limit: 0, afterKindNameId: null),
        throwsArgumentError,
      );
    });

    test('watchChildrenPage reloads the first page on insert', () async {
      await seedMixedFolder();

      final emissions = <List<String>>[];
      final sub = db.watchChildrenPage('parent', limit: 3).listen((rows) {
        emissions.add(rows.map((row) => row.id).toList());
      });
      addTearDown(sub.cancel);

      await _until(() => emissions.isNotEmpty);
      expect(emissions.first, ['f-alpha', 'f-beta', 'f-zeta']);

      await db.saveNode(_node('f-aardvark', 'Aardvark', parentId: 'parent'));

      await _until(() => emissions.length >= 2);
      expect(emissions.last, ['f-aardvark', 'f-alpha', 'f-beta']);
    });
  });

  testWidgets('library loads pages on scroll without duplicates',
      (tester) async {
    final app = await startUi(tester);
    await app.db.saveNode(_node('wide', 'Wide'));
    for (var i = 0; i < 250; i++) {
      final padded = i.toString().padLeft(3, '0');
      await app.db.saveNode(
        _node(
          'w$padded',
          'file-$padded.txt',
          parentId: 'wide',
          kind: NodeKind.fileNode,
        ),
      );
    }
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('row-wide')));
    await tester.pumpAndSettle();

    // Only the first page is loaded on open.
    expect(find.byKey(const ValueKey('row-w000')), findsOneWidget);
    expect(find.byKey(const ValueKey('row-w150')), findsNothing);
    expect(find.byKey(const ValueKey('row-w249')), findsNothing);

    await _scrollDownUntil(tester, find.byKey(const ValueKey('row-w100')));
    expect(find.byKey(const ValueKey('row-w100')), findsOneWidget);
    expect(find.byKey(const ValueKey('row-w099')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('row-w099'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('row-w100'))).dy),
    );
    expect(find.byKey(const ValueKey('row-w150')), findsNothing);
    expect(find.byKey(const ValueKey('row-w249')), findsNothing);

    await _scrollDownUntil(tester, find.byKey(const ValueKey('row-w200')));
    expect(find.byKey(const ValueKey('row-w200')), findsOneWidget);
    expect(find.byKey(const ValueKey('row-w199')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('row-w199'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('row-w200'))).dy),
    );

    await _scrollDownUntil(tester, find.byKey(const ValueKey('row-w249')));
    expect(find.byKey(const ValueKey('row-w249')), findsOneWidget);

    // Folder navigation resets paging to the first page.
    await _scrollUpUntil(tester, find.byKey(const ValueKey('crumb-0')));
    await tester.tap(find.byKey(const ValueKey('crumb-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('row-wide')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-w000')), findsOneWidget);
    expect(find.byKey(const ValueKey('row-w150')), findsNothing);

    await stopUi(tester);
  });
}

Future<void> _scrollDownUntil(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 30 && !tester.any(finder); attempt++) {
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -1200),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _scrollUpUntil(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 30 && !tester.any(finder); attempt++) {
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, 1200),
    );
    await tester.pumpAndSettle();
  }
}
