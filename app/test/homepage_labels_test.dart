import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/l10n/gen/app_localizations.dart';
import 'package:orbit/main.dart';
import 'package:orbit/transfers/transfers_button.dart';
import 'package:orbit/ui/theme.dart';

import 'ui_harness.dart';

void main() {
  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('hi'),
  ]) {
    testWidgets('homepage labels fit at 360dp, 1.3x text, $locale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.localeTestValue = locale;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await startUi(tester, width: 360, height: 1200);
      expect(find.byKey(const ValueKey('category-documents')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('collection-safe-folder')),
        findsOneWidget,
      );
      // No overflow/truncation exceptions at this width and text scale.
      expect(tester.takeException(), isNull);
      await stopUi(tester);
    });
  }

  testWidgets('transfers badge caps at 99+ with 150 active jobs', (
    tester,
  ) async {
    final jobs = [
      for (var i = 0; i < 150; i++)
        JobRow(
          id: '$i',
          kind: 'upload',
          state: JobState.queued.index,
          payload: '{}',
          attempts: 0,
          nextRunAt: 0,
          createdAt: 0,
          updatedAt: 0,
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transferJobsProvider.overrideWith((ref) => Stream.value(jobs)),
        ],
        child: MaterialApp(
          theme: orbitTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Center(child: TransfersButton())),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('99+'), findsOneWidget);
    expect(find.text('150'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
