import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/library/storage_screen.dart';
import 'package:orbit/library/trash_screen.dart';
import 'package:orbit/ui/format.dart';
import 'package:orbit/vault/media_thumbnail_bridge.dart';

import 'ui_harness.dart';

Future<void> _openStorage(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(Scaffold).first)).push(
    MaterialPageRoute<void>(builder: (_) => const StorageScreen()),
  );
  await tester.pumpAndSettle();
}

Finder get _storageScrollable => find.descendant(
      of: find.byKey(const ValueKey('storage-screen')),
      matching: find.byType(Scrollable),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(thumbnailChannelName),
      (call) async => null,
    );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(thumbnailChannelName),
      null,
    );
  });

  testWidgets(
      'storage screen renders summary, categories, folders, and duplicates',
      (tester) async {
    final app = await startUi(tester);
    final photos = await app.service.createFolder(null, 'Photos');
    final docs = await app.service.createFolder(null, 'Docs');
    final imageBytes = List<int>.filled(120, 7);
    final a = await app.service.importFile(photos, 'a.jpg', imageBytes);
    final b = await app.service.importFile(photos, 'b.jpg', imageBytes);
    final doc = await app.service.importFile(
      docs,
      'doc.pdf',
      List<int>.filled(300, 9),
    );
    await app.service.importFile(
      null,
      'song.mp3',
      List<int>.filled(50, 10),
    );
    final gone = await app.service.importFile(
      null,
      'old.bin',
      List<int>.filled(70, 11),
    );
    await app.service.delete(gone);
    final summary = await app.service.storageSummary();
    await tester.pumpAndSettle();
    await _openStorage(tester);

    expect(find.byKey(const ValueKey('storage-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('storage-total')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('storage-total'))).data,
      formatBytes(summary.liveBytes),
    );
    expect(find.textContaining('4 files'), findsOneWidget);
    expect(find.textContaining('2 folders'), findsOneWidget);
    expect(find.byKey(const ValueKey('storage-trash')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('storage-trash-size')))
          .data,
      formatBytes(summary.trashBytes),
    );
    for (final category in const [
      'images',
      'videos',
      'audio',
      'documents',
      'other',
    ]) {
      expect(
        find.byKey(ValueKey('storage-category-$category')),
        findsOneWidget,
      );
    }

    await tester.scrollUntilVisible(
      find.byKey(ValueKey('storage-folder-$photos')),
      200,
      scrollable: _storageScrollable,
    );
    expect(find.byKey(ValueKey('storage-folder-$photos')), findsOneWidget);
    expect(find.byKey(ValueKey('storage-folder-$docs')), findsOneWidget);
    expect(find.byKey(const ValueKey('storage-folder-root')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('storage-largest')),
      200,
      scrollable: _storageScrollable,
    );
    expect(find.byKey(const ValueKey('storage-largest')), findsOneWidget);
    expect(find.byKey(ValueKey('storage-largest-$doc')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('storage-duplicates')),
      200,
      scrollable: _storageScrollable,
    );
    expect(find.byKey(const ValueKey('storage-duplicates')), findsOneWidget);
    expect(summary.duplicateGroups, hasLength(1));
    final group = summary.duplicateGroups.single;
    expect(
      find.byKey(ValueKey('storage-duplicate-${group.dedupHash}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('storage-duplicate-file-$a')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('storage-duplicate-file-$b')),
      findsOneWidget,
    );

    await stopUi(tester);
  });

  testWidgets('storage screen shows an empty state on a fresh vault',
      (tester) async {
    await startUi(tester);
    await _openStorage(tester);

    expect(find.byKey(const ValueKey('storage-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('storage-empty')), findsOneWidget);
    expect(find.text('No storage used yet'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await stopUi(tester);
  });

  testWidgets('storage screen lays out at 200 percent text scale',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await startUi(tester);
    final folder = await app.service.createFolder(
      null,
      'A very long folder name for scaling checks',
    );
    await app.service.importFile(
      folder,
      'a long file name for storage scaling.txt',
      List<int>.filled(2048, 3),
    );
    await app.service.importFile(
      folder,
      'a long file name for storage scaling copy.txt',
      List<int>.filled(2048, 4),
    );
    await tester.pumpAndSettle();
    await _openStorage(tester);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('storage-duplicates')),
      300,
      scrollable: _storageScrollable,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('storage-duplicates')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await stopUi(tester);
  });

  testWidgets('tapping In Trash opens the Trash screen', (tester) async {
    final app = await startUi(tester);
    final gone = await app.service.importFile(
      null,
      'old.bin',
      List<int>.filled(70, 11),
    );
    await app.service.delete(gone);
    await tester.pumpAndSettle();
    await _openStorage(tester);

    await tester.tap(find.byKey(const ValueKey('storage-trash')));
    await tester.pumpAndSettle();
    expect(find.byType(TrashScreen), findsOneWidget);

    await stopUi(tester);
  });
}
