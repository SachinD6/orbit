import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/settings/settings_screen.dart';

import 'ui_harness.dart';

void main() {
  testWidgets('shell and settings survive 200 percent text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await startUi(tester, width: 360, height: 800);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pumpAndSettle();
    expect(find.text('No recent files'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('tab-library')));
    await tester.pumpAndSettle();
    await app.service.createFolder(null, 'A long folder name for testing');
    await app.service.importFile(
      null,
      'a long document name that should ellipsize.txt',
      utf8.encode('hello'),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final key in const [
      ValueKey('tab-recent'),
      ValueKey('tab-settings'),
    ]) {
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byKey(const ValueKey('tab-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-transfers')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('tab-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pumpAndSettle();

    final settingsList = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('On-device OCR'),
      200,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-about-nav')),
      -200,
      scrollable: settingsList,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-about-nav')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-about-nav')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('MIT license'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tab-library')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await stopUi(tester);
  });

  for (final width in [320.0, 360.0]) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        'search circle clears settings tab at $width with $textScale scale',
        (tester) async {
          if (textScale == 2.0) {
            tester.platformDispatcher.textScaleFactorTestValue = 2.0;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
          }
          await startUi(tester, width: width, height: 800);
          await tester.pumpAndSettle();

          final search = tester.getRect(
            find.byKey(const ValueKey('nav-search')),
          );
          final settings = tester.getRect(
            find.byKey(const ValueKey('tab-settings')),
          );
          expect(search.left - settings.right, greaterThanOrEqualTo(8));
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('tab-settings')));
          await tester.pumpAndSettle();
          expect(find.byType(SettingsScreen), findsOneWidget);
          expect(tester.takeException(), isNull);

          await stopUi(tester);
        },
      );
    }
  }
}
