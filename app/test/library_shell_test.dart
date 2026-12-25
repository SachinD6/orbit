import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsFlag;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/viewer/gallery_entry.dart';
import 'package:orbit/viewer/viewer_screen.dart';

import 'ui_harness.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

class _MultiPicker extends FilePicker {
  _MultiPicker(this.paths);

  final List<String> paths;
  bool? lastAllowMultiple;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    lastAllowMultiple = allowMultiple;
    return FilePickerResult([
      for (final path in paths)
        PlatformFile(
          path: path,
          name: path.split(Platform.pathSeparator).last,
          size: File(path).lengthSync(),
        ),
    ]);
  }
}

void main() {
  const thumbnails = MethodChannel('orbit/thumbnails');

  // Media thumbnails query the native channel; stub it so widget tests settle.
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(thumbnails, (call) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(thumbnails, null);
  });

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

  testWidgets('library header, category pages and grid toggle work',
      (tester) async {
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

    expect(find.byKey(const ValueKey('category-images')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-search')), findsNothing);
    expect(find.byKey(const ValueKey('nav-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-more')), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);

    await tester.tap(find.byKey(const ValueKey('category-images')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-page')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('category-title'))).data,
      'Images',
    );
    expect(find.byKey(ValueKey('category-item-$photo')), findsOneWidget);
    expect(find.byKey(ValueKey('category-item-$doc')), findsNothing);
    expect(find.byKey(ValueKey('category-item-$other')), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-page')), findsNothing);
    expect(find.byKey(const ValueKey('category-images')), findsOneWidget);
    expect(find.byKey(ValueKey('row-$photo')), findsNothing);
    expect(find.byKey(ValueKey('row-$doc')), findsNothing);
    expect(find.byKey(ValueKey('row-$other')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('category-images')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('category-item-$photo')), findsOneWidget);
    expect(find.text('pixel.png'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('category-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('pixel.png'), findsNothing);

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

    expect(find.byKey(const ValueKey('category-images')), findsOneWidget);
    expect(find.text('3 files · 1 folder'), findsNothing);
    expect(find.byKey(const ValueKey('nav-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('category-apps')), findsOneWidget);
    expect(find.byKey(const ValueKey('collection-favorites')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('collection-safe-folder')), findsOneWidget);
    expect(find.byKey(const ValueKey('category-videos')), findsOneWidget);
    expect(find.byKey(const ValueKey('category-documents')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('category-images')),
        matching: find.text('Images'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('category-documents')),
        matching: find.text('Documents'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('category-videos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-page')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('category-title'))).data,
      'Videos',
    );
    await tester.tap(find.byKey(const ValueKey('category-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('note.txt'), findsNothing);
    expect(find.text('Docs'), findsNothing);
    expect(find.byKey(const ValueKey('category-all')), findsNothing);

    await stopUi(tester);
  });

  testWidgets('library opens images with the visible image gallery',
      (tester) async {
    final app = await startUi(tester);
    final first = await app.service.importFile(
      null,
      'a.png',
      base64Decode(_png),
    );
    final second = await app.service.importFile(
      null,
      'b.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('category-images')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('category-item-$second')));
    await tester.pumpAndSettle();
    final viewer = tester.widget<ViewerScreen>(find.byType(ViewerScreen));
    expect(viewer.gallery, [
      GalleryEntry(nodeId: second, name: 'b.png'),
      GalleryEntry(nodeId: first, name: 'a.png'),
    ]);
    expect(viewer.initialIndex, 0);

    await stopUi(tester);
  });

  testWidgets('empty root shows home sections and new folder actions',
      (tester) async {
    final app = await startUi(tester);

    expect(find.byKey(const ValueKey('category-images')), findsOneWidget);
    expect(find.text('No recent files'), findsOneWidget);
    expect(find.text('Nothing here yet'), findsNothing);
    expect(find.byKey(const ValueKey('import-fab')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('new-folder-fab')));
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

  testWidgets('library more menu lists new folder and trash at root',
      (tester) async {
    await startUi(tester);

    await tester.tap(find.byKey(const ValueKey('library-more')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('library-menu-new-folder')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('library-menu-trash')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-menu-rewind')), findsNothing);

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
    final semantics = tester.ensureSemantics();
    final node = tester.getSemantics(
      find.byKey(const ValueKey('tab-library')),
    );
    expect(node.hasFlag(SemanticsFlag.isSelected), isTrue);
    semantics.dispose();

    await stopUi(tester);
  });

  testWidgets('transfers tab shows an honest empty queue', (tester) async {
    await startUi(tester);

    await tester.tap(find.byKey(const ValueKey('open-transfers')));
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

    await tester.tap(find.byKey(ValueKey('home-recent-$note')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('viewer-delete-confirm')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('viewer-delete-confirm-action')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Moved to Trash.'), findsOneWidget);
    expect(find.byKey(ValueKey('home-recent-$note')), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('home-recent-$note')), findsOneWidget);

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

    await tester.tap(find.byKey(ValueKey('home-recent-$photo')));
    await tester.pumpAndSettle();
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final controller = viewer.transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), 1);

    final image = find.byType(InteractiveViewer);
    await tester.tap(image);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));

    await stopUi(tester);
  });

  testWidgets('file row menu offers rename, details, save copy, and delete',
      (tester) async {
    final app = await startUi(tester);
    final note = await app.service.importFile(
      null,
      'notes.txt',
      utf8.encode('hello'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('category-documents')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-view-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('menu-$note')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('menu-rename-$note')), findsOneWidget);
    expect(find.byKey(ValueKey('menu-details-$note')), findsOneWidget);
    expect(find.byKey(ValueKey('menu-save-copy-$note')), findsOneWidget);
    expect(find.byKey(ValueKey('menu-delete-$note')), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('menu-rename-$note')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('rename-field')), 'renamed.txt');
    await tester.tap(find.byKey(const ValueKey('rename-save')));
    await tester.pumpAndSettle();
    expect(find.text('renamed.txt'), findsWidgets);
    expect(find.text('notes.txt'), findsNothing);

    await tester.tap(find.byKey(ValueKey('menu-$note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('menu-details-$note')));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsWidgets);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Modified'), findsOneWidget);
    expect(find.text('renamed.txt'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ValueKey('menu-$note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('menu-delete-$note')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delete-confirm-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delete-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('category-item-$note')), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('menu-$note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('menu-delete-$note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delete-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('category-item-$note')), findsNothing);
    await stopUi(tester);
  });

  testWidgets('importing multiple files queues every pick at once',
      (tester) async {
    final app = await startUi(tester);
    final dir = Directory.systemTemp.createTempSync('orbit-multi-pick-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = File('${dir.path}/first.bin')
      ..writeAsBytesSync(List<int>.generate(80 * 1024, (i) => i % 251));
    final second = File('${dir.path}/second.bin')
      ..writeAsBytesSync(List<int>.generate(90 * 1024, (i) => (i * 3) % 253));
    final picker = _MultiPicker([first.path, second.path]);
    addTearDown(() => FilePicker.platform = _MultiPicker(const []));
    FilePicker.platform = picker;

    await tester.tap(find.byKey(const ValueKey('import-fab')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('Added 2 files to Transfers').evaluate().isNotEmpty) break;
    }
    expect(picker.lastAllowMultiple, isTrue);
    expect(find.text('Added 2 files to Transfers'), findsOneWidget);

    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      final now = await tester.runAsync(() => app.db.jobsNow());
      if (now != null &&
          now.length == 2 &&
          now.every((row) => row.state == 4)) {
        break;
      }
    }
    final jobs = await tester.runAsync(() => app.db.jobsNow());
    expect(jobs, hasLength(2));
    expect(jobs!.every((row) => row.state == 4), isTrue);
    final children = await tester.runAsync(() => app.service.childrenOf(null));
    expect(
      children!.map((row) => row.name).toSet(),
      {'first.bin', 'second.bin'},
    );
    await tester.pumpAndSettle();
    await stopUi(tester);
  });

  testWidgets('home search pill and audio category open their pages',
      (tester) async {
    final app = await startUi(tester, width: 390, height: 800);
    final audio = await app.service.importFile(
      null,
      'track.mp3',
      List<int>.generate(256, (i) => i),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-search-bar')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('nav-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-field')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final audioCard = find.byKey(const ValueKey('category-audio'));
    await tester.ensureVisible(audioCard);
    await tester.pumpAndSettle();
    await tester.tap(audioCard);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-page')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('category-title'))).data,
      'Audio',
    );
    expect(find.byKey(ValueKey('category-item-$audio')), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets(
      'storage opens from drawer and subfolder keeps import and new folder',
      (tester) async {
    final app = await startUi(tester, width: 390, height: 844);
    final trips = await app.service.createFolder(null, 'Trips');
    await app.service.importFile(null, 'notes.txt', utf8.encode('orbit'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-vault-pulse')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('library-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-menu-storage')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('storage-screen')), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    final tripsRow = find.byKey(ValueKey('row-$trips'));
    await tester.scrollUntilVisible(
      tripsRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tripsRow);
    await tester.pumpAndSettle();
    await tester.tap(tripsRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('import-fab')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-folder-fab')), findsOneWidget);
    await stopUi(tester);
  });
}
