import 'package:flutter_test/flutter_test.dart';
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
      overrides: [selectedTabProvider.overrideWithValue(2)],
    );
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await stopUi(tester);
  });

  testWidgets('restored Recent tab renders on a fresh shell', (tester) async {
    await startUi(
      tester,
      overrides: [selectedTabProvider.overrideWithValue(1)],
    );
    expect(find.byType(RecentScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await stopUi(tester);
  });
}
