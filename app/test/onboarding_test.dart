import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/vault/secret_store.dart';

import 'bootstrap_harness.dart';

Future<void> _goToConfirm(WidgetTester tester) async {
  final saved = find.byKey(const ValueKey('saved-phrase'));
  await tester.ensureVisible(saved);
  await tester.tap(saved);
  await tester.pumpAndSettle();
}

List<int> _positions(WidgetTester tester) => [
      for (var i = 0; i < 3; i++)
        int.parse(
          RegExp(r'\d+')
              .firstMatch(
                tester
                    .widget<TextField>(
                      find.byKey(ValueKey('confirm-word-$i')),
                    )
                    .decoration!
                    .labelText!,
              )!
              .group(0)!,
        ),
    ];

void main() {
  testWidgets('welcome shows the brand, promise, values and primary action',
      (tester) async {
    await pumpBootstrap(
      tester,
      store: InMemorySecretStore(),
      support: tempSupport(),
    );

    expect(find.byKey(const ValueKey('welcome-logo')), findsOneWidget);
    expect(find.text('Orbit'), findsOneWidget);
    expect(
      find.text('Your private files, encrypted on your phone.'),
      findsOneWidget,
    );
    expect(find.text('Local-first'), findsOneWidget);
    expect(find.text('Encrypted'), findsOneWidget);
    expect(find.text('Recovery phrase'), findsOneWidget);
    expect(find.text('No account. No server.'), findsOneWidget);
    expect(find.text('Import a file to get started.'), findsNothing);
    expect(find.byType(AppBar), findsNothing);

    final primary = find.byKey(const ValueKey('create-vault'));
    expect(primary, findsOneWidget);
    final primarySize = tester.getSize(primary);
    expect(primarySize.height, greaterThanOrEqualTo(48));
    expect(primarySize.width, greaterThanOrEqualTo(472));

    final restore = find.byKey(const ValueKey('restore-instead'));
    expect(restore, findsOneWidget);
    expect(tester.getSize(restore).height, greaterThanOrEqualTo(48));

    await stopApp(tester);
  });

  testWidgets('the copy control is labelled, sized and does not crash',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final clipboard = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpBootstrap(
      tester,
      store: InMemorySecretStore(),
      support: tempSupport(),
    );
    await startCreateFlow(tester);

    final copy = find.bySemanticsLabel('Copy recovery phrase');
    expect(copy, findsOneWidget);
    final size = tester.getSize(copy);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    final words = phraseWords(tester);
    await tester.tap(find.byKey(const ValueKey('copy-phrase')));
    await tester.pumpAndSettle();
    expect(find.text('Copied recovery phrase'), findsOneWidget);
    expect(clipboard, [words.join(' ')]);

    semantics.dispose();
    await stopApp(tester);
  });

  testWidgets('a wrong confirmation stays on the step and announces the error',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final store = InMemorySecretStore();
    await pumpBootstrap(
      tester,
      store: store,
      support: tempSupport(),
    );
    await startCreateFlow(tester);
    final words = phraseWords(tester);
    await _goToConfirm(tester);
    expect(find.text('Step 2 of 2'), findsOneWidget);

    final positions = _positions(tester);
    for (var i = 0; i < positions.length; i++) {
      await tester.enterText(
        find.byKey(ValueKey('confirm-word-$i')),
        i == 0 ? 'wrongword' : words[positions[i] - 1],
      );
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    final submit = find.byKey(const ValueKey('create-vault-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Those words do not match. Try again.'), findsOneWidget);
    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.text('Import a file to get started.'), findsNothing);
    expect(await store.exists(), isFalse);

    final errorNode = tester.getSemantics(
      find.byKey(const ValueKey('confirm-error')),
    );
    expect(errorNode.hasFlag(SemanticsFlag.isLiveRegion), isTrue);

    semantics.dispose();
    await stopApp(tester);
  });

  testWidgets('leaving confirm and coming back keeps the typed answers',
      (tester) async {
    await pumpBootstrap(
      tester,
      store: InMemorySecretStore(),
      support: tempSupport(),
    );
    await startCreateFlow(tester);
    await _goToConfirm(tester);

    await tester.enterText(
      find.byKey(const ValueKey('confirm-word-0')),
      'draftword',
    );
    final back = find.text('Back to phrase');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 2'), findsOneWidget);

    await _goToConfirm(tester);
    expect(find.text('Step 2 of 2'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('confirm-word-0')),
    );
    expect(field.controller!.text, 'draftword');

    await stopApp(tester);
  });

  testWidgets('the flow survives 200 percent text without overflow',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpBootstrap(
      tester,
      store: InMemorySecretStore(),
      support: tempSupport(),
    );
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await startCreateFlow(tester);
    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _goToConfirm(tester);
    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final back = find.byKey(const ValueKey('step-back'));
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 2'), findsOneWidget);

    final backToWelcome = find.byKey(const ValueKey('step-back'));
    await tester.ensureVisible(backToWelcome);
    await tester.tap(backToWelcome);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create-vault')), findsOneWidget);

    final restore = find.byKey(const ValueKey('restore-instead'));
    await tester.ensureVisible(restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(find.text('Restore a vault'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await stopApp(tester);
  });
}
