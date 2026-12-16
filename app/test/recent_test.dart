import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/library/recent_screen.dart';

import 'ui_harness.dart';

NodeRow _row(String id, String name, DateTime time) {
  final millis = time.millisecondsSinceEpoch;
  return NodeRow(
    id: id,
    name: name,
    kind: NodeKind.fileNode.index,
    createdPhysical: millis,
    createdCounter: 0,
    createdDevice: 'test',
    updatedPhysical: millis,
    updatedCounter: 0,
    updatedDevice: 'test',
    ext: '.txt',
  );
}

OrbitNode _node(String id, String name, DateTime time) {
  final clock = HybridClock(
    physicalMillis: time.millisecondsSinceEpoch,
    counter: 0,
    deviceId: 'test',
  );
  return OrbitNode(
    id: id,
    parentId: null,
    name: name,
    kind: NodeKind.fileNode,
    createdClock: clock,
    updatedClock: clock,
  );
}

void main() {
  test('recent files group into today, yesterday and earlier', () {
    final now = DateTime(2026, 12, 14, 12);
    final groups = groupRecentFiles(
      [
        _row('a', 'new.txt', now.subtract(const Duration(hours: 1))),
        _row('b', 'old.txt', now.subtract(const Duration(hours: 3))),
        _row('c', 'yesterday.txt', now.subtract(const Duration(days: 1))),
        _row('d', 'earlier.txt', now.subtract(const Duration(days: 4))),
      ],
      now: now,
    );
    expect(
        groups.map((group) => group.title), ['Today', 'Yesterday', 'Earlier']);
    expect(groups.first.rows.map((row) => row.id), ['a', 'b']);
    expect(groups[1].rows.map((row) => row.id), ['c']);
    expect(groups.last.rows.map((row) => row.id), ['d']);
  });

  testWidgets('recent tab orders by update time and opens the viewer',
      (tester) async {
    final app = await startUi(tester);
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final today = await app.service.importFile(
      null,
      'today-new.txt',
      utf8.encode('fresh'),
    );
    await app.db.saveNodes([
      _node('today-old', 'today-old.txt', dayStart),
      _node(
        'yesterday',
        'yesterday.txt',
        dayStart.subtract(const Duration(hours: 1)),
      ),
      _node(
        'earlier',
        'earlier.txt',
        dayStart.subtract(const Duration(days: 4)),
      ),
    ]);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('recent-group-Today')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recent-group-Yesterday')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('recent-group-Earlier')), findsOneWidget);

    final todayY =
        tester.getTopLeft(find.byKey(ValueKey('recent-file-$today'))).dy;
    final oldY = tester
        .getTopLeft(find.byKey(const ValueKey('recent-file-today-old')))
        .dy;
    final yesterdayY = tester
        .getTopLeft(find.byKey(const ValueKey('recent-file-yesterday')))
        .dy;
    final earlierY =
        tester.getTopLeft(find.byKey(const ValueKey('recent-file-earlier'))).dy;
    expect(todayY, lessThan(oldY));
    expect(oldY, lessThan(yesterdayY));
    expect(yesterdayY, lessThan(earlierY));

    await tester.tap(find.byKey(ValueKey('recent-file-$today')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'fresh',
    );

    await stopUi(tester);
  });

  testWidgets('recent empty state browses back to the library', (tester) async {
    await startUi(tester);

    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pumpAndSettle();
    expect(find.text('No recent files'), findsOneWidget);

    await tester.tap(find.text('Browse Library'));
    await tester.pumpAndSettle();
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 0);
    expect(find.text('Nothing here yet'), findsOneWidget);

    await stopUi(tester);
  });
}
