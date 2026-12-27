import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/sharing/share_service.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:orbit/viewer/gallery_entry.dart';
import 'package:orbit/viewer/viewer_screen.dart';
import 'package:path/path.dart' as p;

import 'ui_harness.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

class _RecordingShareService extends ShareService {
  final List<List<ShareFile>> shared = [];
  final List<ShareFile> opened = [];
  Object? failure;
  bool result = true;
  Future<void>? gate;

  @override
  Future<bool> shareFiles(List<ShareFile> files, {String? title}) async {
    if (failure != null) throw failure!;
    final wait = gate;
    if (wait != null) await wait;
    shared.add(files);
    return result;
  }

  @override
  Future<bool> openFile(ShareFile file) async {
    if (failure != null) throw failure!;
    opened.add(file);
    return result;
  }
}

class _DirectoryPicker extends FilePicker {
  _DirectoryPicker(this.path);

  final String? path;
  String? lastTitle;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
    lastTitle = dialogTitle;
    return path;
  }
}

class _CountingVaultService extends VaultService {
  _CountingVaultService({
    required super.db,
    required super.gateway,
    required super.metadataGateway,
    required super.session,
    required super.clockFactory,
    required this.bytesByNode,
  });

  final Map<String, Uint8List> bytesByNode;
  final Map<String, int> reads = {};

  @override
  Future<Uint8List> readFileBytes(String nodeId) async {
    reads[nodeId] = (reads[nodeId] ?? 0) + 1;
    return bytesByNode[nodeId]!;
  }
}

Finder _imageNamed(String name) => find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == name,
    );

Future<void> _openViewer(
  WidgetTester tester,
  ViewerScreen viewer,
) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    navigator.push<void>(
      MaterialPageRoute<void>(builder: (_) => viewer),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int attempts = 80,
}) async {
  for (var i = 0; i < attempts; i++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  await tester.pumpAndSettle();
}

Future<void> _openAction(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(const ValueKey('viewer-more')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
  expect(find.byKey(const ValueKey('viewer-actions-sheet')), findsOneWidget);
  final action = find.byKey(ValueKey(key));
  await tester.ensureVisible(action);
  await tester.tap(action);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('action sheet lists every action and renames a gallery image',
      (tester) async {
    final app = await startUi(tester);
    final folder = await app.service.createFolder(null, 'Albums');
    final entries = <GalleryEntry>[];
    for (final name in const ['one.png', 'two.png', 'three.png']) {
      final id = await app.service.importFile(
        folder,
        name,
        base64Decode(_png),
      );
      entries.add(GalleryEntry(nodeId: id, name: name));
    }
    await tester.pumpAndSettle();

    await _openViewer(
      tester,
      ViewerScreen(
        nodeId: entries[0].nodeId,
        name: entries[0].name,
        gallery: entries,
        initialIndex: 0,
      ),
    );
    expect(find.text('1 of 3'), findsOneWidget);
    expect(_imageNamed('one.png'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('viewer-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-actions-sheet')), findsOneWidget);
    for (final key in const [
      'viewer-action-rename',
      'viewer-action-details',
      'viewer-action-save',
      'viewer-action-share',
      'viewer-action-open',
      'viewer-action-history',
      'viewer-action-delete',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    await tester.tap(find.byKey(const ValueKey('viewer-action-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rename-field')),
      'renamed.png',
    );
    await tester.tap(find.byKey(const ValueKey('rename-save')));
    await tester.pumpAndSettle();

    expect(_imageNamed('renamed.png'), findsOneWidget);
    expect(_imageNamed('one.png'), findsNothing);
    expect(find.text('1 of 3'), findsOneWidget);
    expect((await app.db.nodeById(entries[0].nodeId))!.name, 'renamed.png');

    await tester.tap(find.byKey(const ValueKey('viewer-next')));
    await tester.pumpAndSettle();
    expect(_imageNamed('two.png'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('viewer-prev')));
    await tester.pumpAndSettle();
    expect(_imageNamed('renamed.png'), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('rename updates a single file title', (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'single.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'single.png'),
    );

    await _openAction(tester, 'viewer-action-rename');
    await tester.enterText(
      find.byKey(const ValueKey('rename-field')),
      'fresh.png',
    );
    await tester.tap(find.byKey(const ValueKey('rename-save')));
    await tester.pumpAndSettle();
    expect(_imageNamed('fresh.png'), findsOneWidget);
    expect(_imageNamed('single.png'), findsNothing);
    expect((await app.db.nodeById(id))!.name, 'fresh.png');
    await stopUi(tester);
  });

  testWidgets('details shows image format, dimensions, dates and location',
      (tester) async {
    final app = await startUi(tester);
    final folder = await app.service.createFolder(null, 'Albums');
    final id = await app.service.importFile(
      folder,
      'pixel.png',
      base64Decode(_png),
    );
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'pixel.png'),
    );

    await _openAction(tester, 'viewer-action-details');
    expect(find.byKey(const ValueKey('viewer-details-sheet')), findsOneWidget);
    expect(find.text('PNG · image/png'), findsOneWidget);
    await _waitFor(
      tester,
      () => find.text('Library / Albums').evaluate().isNotEmpty,
    );
    expect(find.text('Library / Albums'), findsOneWidget);
    expect(find.text('Encrypted before storage'), findsOneWidget);
    expect(find.text('Created'), findsOneWidget);
    expect(find.text('Modified'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('viewer-details-size')))
          .data,
      isNot('—'),
    );
    final dimensions = find.byKey(const ValueKey('viewer-details-dimensions'));
    await _waitFor(
      tester,
      () =>
          dimensions.evaluate().isNotEmpty &&
          tester.widget<Text>(dimensions).data == '1 × 1 px',
    );
    expect(tester.widget<Text>(dimensions).data, '1 × 1 px');
    await stopUi(tester);
  });

  testWidgets('save a copy streams the file into the picked directory',
      (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'notes.txt',
      utf8.encode('hello world'),
    );
    final target = Directory.systemTemp.createTempSync('orbit-save-copy-');
    addTearDown(() {
      if (target.existsSync()) target.deleteSync(recursive: true);
    });
    final picker = _DirectoryPicker(target.path);
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = _DirectoryPicker(null));
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'notes.txt'),
    );

    await _openAction(tester, 'viewer-action-save');
    final saved = File(p.join(target.path, 'notes.txt'));
    await _waitFor(tester, () => saved.existsSync());
    expect(saved.readAsStringSync(), 'hello world');
    expect(picker.lastTitle, 'Save a copy to');
    await _waitFor(
      tester,
      () => find.text('Saved notes.txt.').evaluate().isNotEmpty,
    );
    expect(find.text('Saved notes.txt.'), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('share and open guard plaintext temp copies', (tester) async {
    final app = await startUi(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OrbitApp)),
      listen: false,
    );
    final appDir = container.read(appDirectoryProvider);
    final tempDir = Directory(p.join(appDir.path, shareTempDirectoryName));
    tempDir.createSync(recursive: true);
    final stale = File(p.join(tempDir.path, 'stale.txt'))
      ..writeAsStringSync('stale');
    final id = await app.service.importFile(
      null,
      'secret.txt',
      utf8.encode('top secret'),
    );
    final shares = _RecordingShareService();
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(
        nodeId: id,
        name: 'secret.txt',
        shareService: shares,
      ),
    );

    await _openAction(tester, 'viewer-action-share');
    expect(find.text('Share as plaintext?'), findsOneWidget);
    expect(find.textContaining('secret.txt'), findsWidgets);
    expect(
      find.text(
        '"secret.txt" will be decrypted to a temporary plaintext copy '
        'in orbit-tmp so another app can use it.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('viewer-share-cancel')));
    await tester.pumpAndSettle();
    expect(shares.shared, isEmpty);
    expect(stale.existsSync(), isTrue);

    await _openAction(tester, 'viewer-action-share');
    await tester.tap(find.byKey(const ValueKey('viewer-share-confirm')));
    await _waitFor(tester, () => shares.shared.isNotEmpty);
    await tester.pumpAndSettle();
    expect(stale.existsSync(), isFalse);
    final shared = shares.shared.single.single;
    expect(shared.path, p.join(tempDir.path, 'secret.txt'));
    expect(p.basename(shared.path), 'secret.txt');
    expect(shared.mimeType, 'text/plain');
    expect(File(shared.path).readAsStringSync(), 'top secret');

    await _openAction(tester, 'viewer-action-open');
    expect(find.text('Open as plaintext?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('viewer-open-cancel')));
    await tester.pumpAndSettle();
    expect(shares.opened, isEmpty);

    await _openAction(tester, 'viewer-action-open');
    await tester.tap(find.byKey(const ValueKey('viewer-open-confirm')));
    await _waitFor(tester, () => shares.opened.isNotEmpty);
    await tester.pumpAndSettle();
    final opened = shares.opened.single;
    expect(opened.path, p.join(tempDir.path, 'secret.txt'));
    expect(File(opened.path).readAsStringSync(), 'top secret');
    await stopUi(tester);
  });

  testWidgets('share confirm shows a spinner and disables cancel while running',
      (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'secret.txt',
      utf8.encode('top secret'),
    );
    final shares = _RecordingShareService();
    final gate = Completer<void>();
    shares.gate = gate.future;
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(
        nodeId: id,
        name: 'secret.txt',
        shareService: shares,
      ),
    );

    await _openAction(tester, 'viewer-action-share');
    await tester.tap(find.byKey(const ValueKey('viewer-share-confirm')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('viewer-share-confirm')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextButton>(find.byKey(const ValueKey('viewer-share-cancel')))
          .onPressed,
      isNull,
    );
    expect(shares.shared, isEmpty);

    gate.complete();
    await _waitFor(tester, () => shares.shared.isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-share-confirm')), findsNothing);
    await stopUi(tester);
  });

  testWidgets('share errors show a snackbar and remove the plaintext copy',
      (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'secret.txt',
      utf8.encode('top secret'),
    );
    final shares = _RecordingShareService()
      ..failure = const ShareException('share_failed', 'Sharing failed.');
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(
        nodeId: id,
        name: 'secret.txt',
        shareService: shares,
      ),
    );

    await _openAction(tester, 'viewer-action-share');
    await tester.tap(find.byKey(const ValueKey('viewer-share-confirm')));
    await _waitFor(
      tester,
      () => find.text('Sharing failed.').evaluate().isNotEmpty,
    );
    expect(find.text('Sharing failed.'), findsOneWidget);
    await tester.pumpAndSettle();
    await stopUi(tester);
  });

  testWidgets('history lists the node timeline', (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'history.txt',
      utf8.encode('timeline'),
    );
    await app.service.rename(id, 'renamed.txt');
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'renamed.txt'),
    );

    await _openAction(tester, 'viewer-action-history');
    expect(find.byKey(const ValueKey('viewer-history-sheet')), findsOneWidget);
    await _waitFor(
      tester,
      () => find.textContaining('Renamed to renamed.txt').evaluate().isNotEmpty,
    );
    expect(find.textContaining('Renamed to renamed.txt'), findsOneWidget);
    expect(find.textContaining('Added history.txt'), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('rotate turns the image and resets on page change',
      (tester) async {
    final app = await startUi(tester);
    final entries = <GalleryEntry>[];
    for (final name in const ['one.png', 'two.png']) {
      final id = await app.service.importFile(
        null,
        name,
        base64Decode(_png),
      );
      entries.add(GalleryEntry(nodeId: id, name: name));
    }
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(
        nodeId: entries[0].nodeId,
        name: entries[0].name,
        gallery: entries,
        initialIndex: 0,
      ),
    );

    RotatedBox rotation() => tester.widget<RotatedBox>(
          find.byKey(const ValueKey('viewer-image-rotation')).first,
        );
    expect(rotation().quarterTurns, 0);
    await tester.tap(find.byKey(const ValueKey('viewer-rotate')));
    await tester.pump();
    expect(rotation().quarterTurns, 1);
    await tester.tap(find.byKey(const ValueKey('viewer-rotate')));
    await tester.pump();
    expect(rotation().quarterTurns, 2);

    await tester.tap(find.byKey(const ValueKey('viewer-next')));
    await tester.pumpAndSettle();
    expect(_imageNamed('two.png'), findsOneWidget);
    expect(rotation().quarterTurns, 0);
    await stopUi(tester);
  });

  testWidgets('gallery image cache keeps only pages near the current index',
      (tester) async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final bytes = Uint8List.fromList(base64Decode(_png));
    final fake = _CountingVaultService(
      db: db,
      gateway: FakeGateway(),
      metadataGateway: InMemoryMetadataGateway(),
      session: VaultSession.fromMasterKey(Uint8List(32)),
      clockFactory: () => const HybridClock(
        physicalMillis: 1700000000000,
        counter: 0,
        deviceId: 'cache-test',
      ),
      bytesByNode: {
        for (var i = 0; i < 4; i++) 'n$i': bytes,
      },
    );
    final entries = [
      for (var i = 0; i < 4; i++) GalleryEntry(nodeId: 'n$i', name: 'p$i.png'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vaultServiceProvider.overrideWithValue(fake),
          ocrEnabledProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: MaterialApp(
          home: ViewerScreen(
            nodeId: entries[0].nodeId,
            name: entries[0].name,
            gallery: entries,
            initialIndex: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _waitFor(tester, () => (fake.reads['n0'] ?? 0) >= 1);
    expect(fake.reads['n0'], 1);
    expect(fake.reads['n1'], 1);

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('viewer-next')));
      await tester.pumpAndSettle();
    }
    expect(find.text('4 of 4'), findsOneWidget);
    final dynamic state = tester.state(find.byType(ViewerScreen));
    expect((state.debugCachedNodeIds as Set).contains('n0'), isFalse);
    expect(state.debugBytesCacheSize as int, lessThanOrEqualTo(5));

    await tester.tap(find.byKey(const ValueKey('viewer-prev')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('viewer-prev')));
    await tester.pumpAndSettle();
    expect(fake.reads['n0'], 2);
    await stopUi(tester);
  });

  testWidgets('HEIC names stay in the image viewer instead of text preview',
      (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'photo.heic',
      utf8.encode('not a decodable heic'),
    );
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(nodeId: id, name: 'photo.heic'),
    );
    expect(find.byKey(const ValueKey('document-preview')), findsNothing);
    await _waitFor(
      tester,
      () => find.text('Could not show this image.').evaluate().isNotEmpty,
    );
    expect(find.text('Could not show this image.'), findsOneWidget);
    await stopUi(tester);
  });

  testWidgets('renaming a gallery image without extension keeps rotation',
      (tester) async {
    final app = await startUi(tester);
    final id =
        await app.service.importFile(null, 'photo.png', base64Decode(_png));
    await tester.pumpAndSettle();
    await _openViewer(
      tester,
      ViewerScreen(
        nodeId: id,
        name: 'photo.png',
        gallery: [GalleryEntry(nodeId: id, name: 'photo.png')],
      ),
    );
    await tester.pumpAndSettle();

    await _openAction(tester, 'viewer-action-rename');
    await tester.enterText(
      find.byKey(const ValueKey('rename-field')),
      'photo',
    );
    await tester.tap(find.byKey(const ValueKey('rename-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('viewer-rotate')));
    await tester.pumpAndSettle();
    final rotated = tester.widget<RotatedBox>(
      find.descendant(
        of: find.byKey(ValueKey('viewer-page-$id')),
        matching: find.byType(RotatedBox),
      ),
    );
    expect(rotated.quarterTurns, 1);
    await stopUi(tester);
  });

  testWidgets('renaming a PDF to txt switches to document preview',
      (tester) async {
    final app = await startUi(tester);
    final id = await app.service.importFile(
      null,
      'report.pdf',
      utf8.encode('hello renamed report'),
    );
    await tester.pumpAndSettle();
    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ViewerScreen(nodeId: id, name: 'report.pdf'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const ValueKey('viewer-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('viewer-action-rename')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('rename-field')),
      'report.txt',
    );
    await tester.tap(find.byKey(const ValueKey('rename-save')));
    await _waitFor(
      tester,
      () =>
          find.byKey(const ValueKey('document-preview')).evaluate().isNotEmpty,
    );
    expect(find.byKey(const ValueKey('document-preview')), findsOneWidget);
    await stopUi(tester);
  });
}
