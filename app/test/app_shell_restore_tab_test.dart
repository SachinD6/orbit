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

  testWidgets('tab switches slide like a pager and settle offstage',
      (tester) async {
    await startUi(tester);
    expect(find.byType(LibraryScreen), findsOneWidget);
    final libraryElement = tester.element(find.byType(LibraryScreen));

    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.byType(RecentScreen), findsOneWidget);
    // Mid-flight the incoming tab is still travelling in from the right,
    // not crossfaded in place.
    expect(tester.getTopLeft(find.byType(RecentScreen)).dx, greaterThan(100));
    expect(tester.getTopLeft(find.byType(LibraryScreen)).dx, lessThan(-100));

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
    expect(find.byType(RecentScreen), findsOneWidget);
    expect(find.byType(LibraryScreen), findsNothing);
    expect(find.byType(LibraryScreen, skipOffstage: false), findsOneWidget);
    // The visited tab keeps its element and State across the switch. If the
    // slot wrapper changed type mid-flight, the subtree would be rebuilt.
    expect(
      identical(
        libraryElement,
        tester.element(find.byType(LibraryScreen, skipOffstage: false)),
      ),
      isTrue,
    );

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsOneWidget);
    // Reduced motion fade-throughs briefly instead of snapping.
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(RecentScreen), findsNothing);
    await stopUi(tester);
  });

  testWidgets('far tab jump fade-throughs without passing the middle tab',
      (tester) async {
    await startUi(tester);
    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(RecentScreen), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    await stopUi(tester);
  });
}
