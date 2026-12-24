import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/library/library_screen.dart';
import 'package:orbit/library/recent_screen.dart';
import 'package:orbit/main.dart';
import 'package:orbit/settings/settings_screen.dart';

import 'ui_harness.dart';

void main() {
  // A fresh AppShell after app lock starts with the tab that was already
  // selected in the parent scope. That tab must be built, not left blank.
  testWidgets('restored Settings tab renders on a fresh shell', (tester) async {
    await startUi(
      tester,
      overrides: [selectedTabProvider.overrideWith((ref) => 2)],
    );
    expect(find.byType(SettingsScreen), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('restored Recent tab renders on a fresh shell', (tester) async {
    await startUi(
      tester,
      overrides: [selectedTabProvider.overrideWith((ref) => 1)],
    );
    expect(find.byType(RecentScreen), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('tab switches crossfade and settle offstage', (tester) async {
    await startUi(tester);
    expect(find.byType(LibraryScreen), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);

    final outgoingIgnore = tester.widget<IgnorePointer>(
      find
          .ancestor(
            of: find.byType(LibraryScreen),
            matching: find.byType(IgnorePointer),
          )
          .first,
    );
    expect(outgoingIgnore.ignoring, isTrue);

    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(LibraryScreen), findsNothing);
    expect(find.byType(LibraryScreen, skipOffstage: false), findsOneWidget);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pump();
    expect(find.byType(RecentScreen), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
    await stopUi(tester);
  });
}
