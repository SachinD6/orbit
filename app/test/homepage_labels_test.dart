import 'dart:convert';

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

List<JobRow> _jobs(int count) => [
      for (var i = 0; i < count; i++)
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

/// The badge label must paint fully inside the button's bounds, and the
/// Badge must not live inside a clipping Material (that is what cut the
/// 99+ label off at the circle/capsule edge).
void _expectBadgeInsideButton(WidgetTester tester) {
  final badgeText = find.text('99+');
  expect(badgeText, findsOneWidget);
  expect(find.text('150'), findsNothing);
  final buttonRect =
      tester.getRect(find.byKey(const ValueKey('open-transfers')));
  final badgeRect = tester.getRect(badgeText);
  expect(buttonRect.contains(badgeRect.topLeft), isTrue,
      reason: 'badge $badgeRect starts outside button $buttonRect');
  expect(buttonRect.contains(badgeRect.bottomRight), isTrue,
      reason: 'badge $badgeRect ends outside button $buttonRect');
  // On the old layout the badge lived inside the IconButton, under the
  // clipping circle/capsule Material.
  expect(
    find.ancestor(of: find.byType(Badge), matching: find.byType(IconButton)),
    findsNothing,
    reason: 'badge must be outside the clipping Material/IconButton',
  );
}

void main() {
  // Real localized strings per locale, so a locale that never switches
  // (the old localeTestValue approach) fails this test.
  const labels = <String, (String, String)>{
    'en': ('Documents', 'Safe folder'),
    'es': ('Documentos', 'Carpeta segura'),
    'hi': ('दस्तावेज़', 'सेफ़ फ़ोल्डर'),
  };
  for (final entry in labels.entries) {
    testWidgets('homepage labels fit at 360dp, 1.3x text, ${entry.key}',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await startUi(
        tester,
        width: 360,
        height: 1200,
        overrides: [
          localeProvider.overrideWith((ref) => Stream.value(entry.key)),
        ],
      );
      // A real document, so the card shows its size and count pill
      // instead of the empty-vault 0 B state.
      await app.service.importFile(
        null,
        'notes.txt',
        List<int>.filled(123456, 97),
      );
      await tester.pumpAndSettle();

      final documentsCard = find.byKey(const ValueKey('category-documents'));
      final safeFolderCard =
          find.byKey(const ValueKey('collection-safe-folder'));
      expect(documentsCard, findsOneWidget);
      expect(safeFolderCard, findsOneWidget);

      final (documentsLabel, safeFolderLabel) = entry.value;
      for (final (card, label) in [
        (documentsCard, documentsLabel),
        (safeFolderCard, safeFolderLabel),
      ]) {
        final text = find.descendant(of: card, matching: find.text(label));
        expect(text, findsOneWidget,
            reason: '$label should render in locale ${entry.key}');
        final widget = tester.widget<Text>(text);
        // Full width at real size: wraps to two lines, never ellipsized
        // and never scaled down by a FittedBox.
        expect(widget.maxLines, 2);
        expect(widget.overflow, isNot(TextOverflow.ellipsis));
        expect(widget.style?.fontSize, greaterThanOrEqualTo(13));
        expect(
          find.descendant(of: card, matching: find.byType(FittedBox)),
          findsNothing,
        );
        final cardRect = tester.getRect(card);
        final labelRect = tester.getRect(text);
        expect(cardRect.contains(labelRect.topLeft), isTrue);
        expect(cardRect.contains(labelRect.bottomRight), isTrue,
            reason: '$label $labelRect paints outside card $cardRect');
      }

      // Size and count pill are really there and inside the card.
      for (final text in ['120.6 KB', '1']) {
        final finder =
            find.descendant(of: documentsCard, matching: find.text(text));
        expect(finder, findsOneWidget);
        final cardRect = tester.getRect(documentsCard);
        final rect = tester.getRect(finder);
        expect(cardRect.contains(rect.topLeft), isTrue);
        expect(cardRect.contains(rect.bottomRight), isTrue,
            reason: '$text $rect paints outside card $cardRect');
      }
      expect(tester.takeException(), isNull);
      await stopUi(tester);
    });
  }

  testWidgets('transfers badge caps at 99+ inside the button bounds',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transferJobsProvider.overrideWith((ref) => Stream.value(_jobs(150))),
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
    _expectBadgeInsideButton(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent transfers badge caps at 99+ inside the button bounds',
      (tester) async {
    final app = await startUi(
      tester,
      width: 360,
      height: 1200,
      overrides: [
        transferJobsProvider.overrideWith((ref) => Stream.value(_jobs(150))),
      ],
    );
    await app.service.importFile(null, 'note.txt', utf8.encode('hello'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pumpAndSettle();
    _expectBadgeInsideButton(tester);
    expect(tester.takeException(), isNull);
    await stopUi(tester);
  });
}
