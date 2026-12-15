import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

void main() {
  testWidgets('settings groups actions and opens Trash and Health',
      (tester) async {
    await startUi(tester);

    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pumpAndSettle();

    expect(find.text('Recovery phrase'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-recovery-phrase')),
      findsOneWidget,
    );
    expect(find.text('Local index'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-trash')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-export')), findsOneWidget);
    expect(find.text('Export decrypted'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-health')), findsOneWidget);
    expect(find.text('Where files live'), findsOneWidget);
    expect(find.text('Source code'), findsOneWidget);
    expect(find.text('MIT license'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-trash')));
    await tester.pumpAndSettle();
    expect(find.text('Trash is empty.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings-health')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('health-ring')), findsOneWidget);
    expect(find.text('Nothing to check yet.'), findsOneWidget);
    expect(find.text('Scan again'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-export')), findsOneWidget);
    await stopUi(tester);
  });
}
