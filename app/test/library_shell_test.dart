import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  testWidgets('bottom navigation keeps the open library folder',
      (tester) async {
    final app = await startUi(tester);
    final docs = await app.service.createFolder(null, 'Docs');
    final note = await app.service.importFile(
      docs,
      'note.txt',
      utf8.encode('hello'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ValueKey('row-$docs')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$note')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('crumb-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$docs')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$note')), findsNothing);

    await tester.tap(find.byKey(ValueKey('row-$docs')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$note')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-recent')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('recent-file-$note')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-library')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$note')), findsOneWidget);

    await stopUi(tester);
  });

  testWidgets('library header, filters and grid toggle work', (tester) async {
    final app = await startUi(tester);
    final photo = await app.service.importFile(
      null,
      'pixel.png',
      base64Decode(_png),
    );
    final doc = await app.service.importFile(
      null,
      'notes.txt',
      utf8.encode('hello'),
    );
    final other = await app.service.importFile(
      null,
      'data.bin',
      utf8.encode('binary'),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('library-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-more')), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Images'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$photo')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$doc')), findsNothing);
    expect(find.byKey(ValueKey('row-$other')), findsNothing);

    await tester.tap(find.widgetWithText(FilterChip, 'Documents'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$photo')), findsNothing);
    expect(find.byKey(ValueKey('row-$doc')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$other')), findsNothing);

    await tester.ensureVisible(find.widgetWithText(FilterChip, 'Other'));
    await tester.tap(find.widgetWithText(FilterChip, 'Other'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$other')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$photo')), findsNothing);

    await tester.ensureVisible(find.widgetWithText(FilterChip, 'All'));
    await tester.tap(find.widgetWithText(FilterChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$photo')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$doc')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$other')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('grid-$photo')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$photo')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('library-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$photo')), findsOneWidget);

    await stopUi(tester);
  });

  testWidgets('library home shows real summary and category counts',
      (tester) async {
    final app = await startUi(tester);
    final docs = await app.service.createFolder(null, 'Docs');
    await app.service.importFile(
      null,
      'pixel.png',
      base64Decode(_png),
    );
    await app.service.importFile(docs, 'note.txt', utf8.encode('hello'));
    await app.service.importFile(null, 'clip.mp4', utf8.encode('video'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('library-summary-card')), findsOneWidget);
    expect(find.text('3 files · 1 folder'), findsOneWidget);
    expect(find.text('Search files'), findsOneWidget);
    expect(find.byKey(const ValueKey('category-images')), findsOneWidget);
    expect(find.byKey(const ValueKey('category-videos')), findsOneWidget);
    expect(find.byKey(const ValueKey('category-documents')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('category-images')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('category-documents')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('category-videos')));
    await tester.pumpAndSettle();
    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('note.txt'), findsNothing);
    expect(find.text('Docs'), findsNothing);

    await stopUi(tester);
  });

  testWidgets('empty folder offers import and new folder actions',
      (tester) async {
    final app = await startUi(tester);

    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(find.textContaining('encrypted on this phone'), findsOneWidget);
    expect(find.text('This folder is empty.'), findsNothing);
    expect(find.byKey(const ValueKey('import-fab')), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Receipts');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final folders = await app.service.childrenOf(null);
    expect(folders, hasLength(1));
    expect(find.byKey(ValueKey('row-${folders.single.id}')), findsOneWidget);
    expect(find.text('Nothing here yet'), findsNothing);

    await stopUi(tester);
  });

  testWidgets('library more menu lists new folder and rewind', (tester) async {
    await startUi(tester);

    await tester.tap(find.byKey(const ValueKey('library-more')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('library-menu-new-folder')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('library-menu-rewind')), findsOneWidget);

    await stopUi(tester);
  });

  testWidgets('system back leaves a library folder first', (tester) async {
    final app = await startUi(tester);
    final docs = await app.service.createFolder(null, 'Docs');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ValueKey('row-$docs')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('row-$docs')), findsOneWidget);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 0);

    await stopUi(tester);
  });

  testWidgets('transfers tab shows an honest empty queue', (tester) async {
    await startUi(tester);

    await tester.tap(find.byKey(const ValueKey('tab-transfers')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing in transit'), findsOneWidget);
    expect(
      find.textContaining('while Orbit is open'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Browse library'), findsOneWidget);

    await stopUi(tester);
  });

  testWidgets('viewer delete keeps Undo and restores the row', (tester) async {
    final app = await startUi(tester);
    final note = await app.service.importFile(
      null,
      'notes.txt',
      utf8.encode('hello'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ValueKey('row-$note')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Moved to Trash.'), findsOneWidget);
    expect(find.byKey(ValueKey('row-$note')), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('row-$note')), findsOneWidget);

    await stopUi(tester);
  });

  testWidgets('image viewer double tap zooms the image', (tester) async {
    final app = await startUi(tester);
    final photo = await app.service.importFile(
      null,
      'pixel.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ValueKey('row-$photo')));
    await tester.pumpAndSettle();
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final controller = viewer.transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), 1);

    final image = find.byType(Image);
    await tester.tap(image);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));

    await stopUi(tester);
  });
}
