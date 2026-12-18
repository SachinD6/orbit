import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/settings/backup_rules.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/ui/theme.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:orbit/viewer/pdf_helpers.dart';
import 'package:orbit/viewer/pdf_view.dart';
import 'package:pdfrx/pdfrx.dart';

class _FakePdfService extends VaultService {
  _FakePdfService({
    required super.db,
    required super.gateway,
    required super.metadataGateway,
    required super.session,
    required super.clockFactory,
  });

  final List<File> tempFiles = [];
  int decryptCalls = 0;
  int deleteCalls = 0;

  File? get tempFile => tempFiles.isEmpty ? null : tempFiles.last;

  @override
  Future<File> decryptToTempFile(
    String nodeId, {
    Directory? directory,
    String? fileName,
  }) async {
    decryptCalls++;
    final dir = directory ?? Directory.systemTemp;
    final file = File('${dir.path}/fake-decrypted-$decryptCalls.pdf');
    file.writeAsBytesSync(const [37, 80, 68, 70], flush: true);
    tempFiles.add(file);
    return file;
  }

  @override
  Future<void> deleteTempFile(File file) async {
    deleteCalls++;
    if (file.existsSync()) file.deleteSync();
  }
}

class _FakePdfImage extends PdfImage {
  _FakePdfImage() : pixels = Uint8List.fromList(const [255, 255, 255, 255]);

  @override
  final Uint8List pixels;
  var disposed = false;

  @override
  int get width => 1;

  @override
  int get height => 1;

  @override
  ui.PixelFormat get format => ui.PixelFormat.rgba8888;

  @override
  void dispose() {
    disposed = true;
  }
}

class _FakeCancellationToken implements PdfPageRenderCancellationToken {
  var _cancelled = false;

  @override
  void cancel() {
    _cancelled = true;
  }

  @override
  bool get isCanceled => _cancelled;
}

class _FakePageText extends PdfPageText {
  _FakePageText(this.pageNumber, this.fullText)
      : fragments = fullText.isEmpty
            ? const []
            : [
                PdfPageTextFragment.fromParams(
                  0,
                  fullText.length,
                  const PdfRect(0, 100, 100, 0),
                  fullText,
                ),
              ];

  @override
  final int pageNumber;

  @override
  final String fullText;

  @override
  final List<PdfPageTextFragment> fragments;
}

class _FakePage extends PdfPage {
  _FakePage(this.document, this.pageNumber, {required this.text});

  @override
  final PdfDocument document;

  @override
  final int pageNumber;

  final String text;

  @override
  double get width => 200;

  @override
  double get height => 320;

  @override
  PdfPageRotation get rotation => PdfPageRotation.none;

  @override
  Future<PdfImage?> render({
    int x = 0,
    int y = 0,
    int? width,
    int? height,
    double? fullWidth,
    double? fullHeight,
    Color? backgroundColor,
    PdfAnnotationRenderingMode annotationRenderingMode =
        PdfAnnotationRenderingMode.annotationAndForms,
    PdfPageRenderCancellationToken? cancellationToken,
  }) async {
    return _FakePdfImage();
  }

  @override
  PdfPageRenderCancellationToken createCancellationToken() =>
      _FakeCancellationToken();

  @override
  Future<PdfPageText> loadText() async => _FakePageText(pageNumber, text);

  @override
  Future<List<PdfLink>> loadLinks({bool compact = false}) async => const [];
}

class _FakeDocument extends PdfDocument {
  _FakeDocument({
    required super.sourceName,
    this.pageTexts = const ['Page one', 'Page two'],
    List<PdfOutlineNode> outline = const [],
  }) : _outline = outline;

  final List<String> pageTexts;
  final List<PdfOutlineNode> _outline;
  var disposed = false;
  var disposeCalls = 0;

  @override
  late final List<PdfPage> pages = [
    for (var i = 0; i < pageTexts.length; i++)
      _FakePage(this, i + 1, text: pageTexts[i]),
  ];

  @override
  PdfPermissions? get permissions => const PdfPermissions(4, 0);

  @override
  bool get isEncrypted => false;

  @override
  Future<void> dispose() async {
    disposed = true;
    disposeCalls++;
  }

  @override
  Future<List<PdfOutlineNode>> loadOutline() async => _outline;

  @override
  bool isIdenticalDocumentHandle(Object? other) => identical(this, other);
}

_FakePdfService _service(OrbitDatabase db) {
  return _FakePdfService(
    db: db,
    gateway: FakeGateway(),
    metadataGateway: InMemoryMetadataGateway(),
    session: VaultSession.fromMasterKey(Uint8List(32)),
    clockFactory: () => const HybridClock(
      physicalMillis: 1700000000000,
      counter: 0,
      deviceId: 'pdf-view-test',
    ),
  );
}

Widget _app(Widget home, _FakePdfService service, OrbitDatabase db) {
  return ProviderScope(
    overrides: [
      vaultServiceProvider.overrideWithValue(service),
      databaseProvider.overrideWithValue(db),
    ],
    child: MaterialApp(theme: orbitTheme(), home: home),
  );
}

void _useView(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void _largeText(WidgetTester tester) {
  tester.platformDispatcher.textScaleFactorTestValue = 2.0;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

bool _buttonEnabled(WidgetTester tester, String key) {
  final button = tester.widget<IconButton>(find.byKey(ValueKey<String>(key)));
  return button.onPressed != null;
}

Future<void> _pumpOpenPdf(
  WidgetTester tester, {
  required OrbitDatabase db,
  required _FakePdfService service,
  required PdfDocumentOpener opener,
  String nodeId = 'node-1',
  String name = 'doc.pdf',
  PdfTempFileDeleter? deleter,
}) async {
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: PdfView(
          nodeId: nodeId,
          name: name,
          documentOpener: opener,
          tempFileDeleter: deleter,
        ),
      ),
      service,
      db,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _disposeView(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

Future<void> _pumpDialog(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets(
      'shows continuous viewer, remembers page, and deletes temp on dispose',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    _FakeDocument? document;
    var opens = 0;
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      opens++;
      document = _FakeDocument(
        sourceName: 'fake-doc-$opens',
        pageTexts: const ['Page one', 'Page two', 'Page three'],
      );
      return document!;
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );

    expect(opens, 1);
    expect(service.decryptCalls, 1);
    expect(find.byType(PdfViewer), findsOneWidget);
    expect(find.text('Page 1 of 3'), findsOneWidget);
    expect(_buttonEnabled(tester, 'pdf-prev'), isFalse);
    expect(_buttonEnabled(tester, 'pdf-next'), isTrue);
    final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
    expect(viewer.params.enableTextSelection, isTrue);
    expect(
      viewer.params.maxImageBytesCachedOnMemory,
      lessThanOrEqualTo(64 * 1024 * 1024),
    );
    expect(viewer.params.pagePaintCallbacks, isNotEmpty);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('pdf-next')));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(_buttonEnabled(tester, 'pdf-prev'), isTrue);
    expect(_buttonEnabled(tester, 'pdf-next'), isTrue);

    final saved = await tester.runAsync(
      () => readSetting(db, pdfPageSettingKey('node-1')),
    );
    expect(saved, '2');

    await tester.tap(find.byKey(const ValueKey('pdf-prev')));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 of 3'), findsOneWidget);
    expect(service.tempFile!.existsSync(), isTrue);

    await tester.tap(find.byKey(const ValueKey('pdf-night-toggle')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Day mode'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
    expect(document!.disposed, isTrue);
    expect(service.tempFile!.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a plain error state and retry opens the document',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    _FakeDocument? opened;
    var opens = 0;
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      opens++;
      if (opens == 1) throw StateError('no engine');
      opened = _FakeDocument(sourceName: 'fake-retry');
      return opened!;
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );

    expect(find.byKey(const ValueKey('pdf-error')), findsOneWidget);
    expect(find.text('Could not open this PDF.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(service.tempFile!.existsSync(), isFalse);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('pdf-retry')));
    await tester.pumpAndSettle();

    expect(opens, 2);
    expect(service.decryptCalls, 2);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(service.tempFile!.existsSync(), isTrue);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
    expect(opened!.disposed, isTrue);
    expect(service.tempFiles.every((file) => !file.existsSync()), isTrue);
  });

  testWidgets('empty document fails, closes it, and deletes the temp file',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    _FakeDocument? document;
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      document = _FakeDocument(sourceName: 'empty-doc', pageTexts: const []);
      return document!;
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );

    expect(find.byKey(const ValueKey('pdf-error')), findsOneWidget);
    expect(document!.disposed, isTrue);
    expect(service.tempFile!.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restores remembered page and clamps to page count',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    await tester.runAsync(
      () => writeSetting(
        db,
        pdfPageSettingKey('node-1'),
        '3',
      ),
    );
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      return _FakeDocument(
        sourceName: 'remembered-doc',
        pageTexts: const ['One', 'Two', 'Three'],
      );
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );
    expect(find.text('Page 3 of 3'), findsOneWidget);
    expect(_buttonEnabled(tester, 'pdf-prev'), isTrue);
    expect(_buttonEnabled(tester, 'pdf-next'), isFalse);

    await tester.tap(find.byKey(const ValueKey('pdf-prev')));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'), findsOneWidget);
    final saved = await tester.runAsync(
      () => readSetting(db, pdfPageSettingKey('node-1')),
    );
    expect(saved, '2');

    await _disposeView(tester);

    await tester.runAsync(
      () => writeSetting(
        db,
        pdfPageSettingKey('node-2'),
        '99',
      ),
    );
    Future<PdfDocument> clampOpener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      return _FakeDocument(sourceName: 'clamped-doc');
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: clampOpener,
      nodeId: 'node-2',
    );
    expect(find.text('Page 2 of 2'), findsOneWidget);
    await _disposeView(tester);
  });

  testWidgets('tap page indicator to jump and validates input', (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      return _FakeDocument(
        sourceName: 'jump-doc',
        pageTexts: const ['One', 'Two', 'Three'],
      );
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );
    await tester.tap(find.byKey(const ValueKey('pdf-page-indicator')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-page-jump-dialog')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('pdf-page-jump-field')),
      '3',
    );
    await tester.tap(find.byKey(const ValueKey('pdf-page-jump-go')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-page-jump-dialog')), findsNothing);
    expect(find.text('Page 3 of 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pdf-page-indicator')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('pdf-page-jump-field')),
      '9',
    );
    await tester.tap(find.byKey(const ValueKey('pdf-page-jump-go')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a page from 1 to 3.'), findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-page-jump-dialog')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _disposeView(tester);
  });

  testWidgets('search finds matches, navigates, and clears', (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      return _FakeDocument(
        sourceName: 'search-doc',
        pageTexts: const ['alpha beta', 'beta gamma beta'],
      );
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );
    await tester.tap(find.byKey(const ValueKey('pdf-search-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-search-panel')), findsOneWidget);
    expect(find.text('Type to search this document'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('pdf-search-field')),
      'beta',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
    expect(
      tester
          .widget<PdfViewer>(find.byType(PdfViewer))
          .params
          .pagePaintCallbacks,
      isNotEmpty,
    );

    await tester.tap(find.byKey(const ValueKey('pdf-search-next')));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pdf-search-prev')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pdf-search-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-search-panel')), findsNothing);
    expect(tester.takeException(), isNull);
    await _disposeView(tester);
  });

  testWidgets('outline sheet lists entries and jumps to destination',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      return _FakeDocument(
        sourceName: 'outline-doc',
        pageTexts: const ['One', 'Two', 'Three'],
        outline: const [
          PdfOutlineNode(
            title: 'Intro',
            dest: PdfDest(1, PdfDestCommand.fit, null),
            children: [
              PdfOutlineNode(
                title: 'Second chapter',
                dest: PdfDest(2, PdfDestCommand.fit, null),
                children: [],
              ),
            ],
          ),
        ],
      );
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );
    expect(find.byKey(const ValueKey('pdf-outline-toggle')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pdf-outline-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-outline-sheet')), findsOneWidget);
    expect(find.text('Intro'), findsOneWidget);
    expect(find.text('Second chapter'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pdf-outline-item-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-outline-sheet')), findsNothing);
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _disposeView(tester);
  });

  testWidgets('password dialog retries wrong password and opens document',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      for (var i = 0; i < 4; i++) {
        final password = await passwordProvider?.call();
        if (password == 'secret') {
          return _FakeDocument(sourceName: 'encrypted-doc');
        }
      }
      throw const PdfPasswordException('too many attempts');
    }

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: PdfView(
            nodeId: 'node-1',
            name: 'locked.pdf',
            documentOpener: opener,
          ),
        ),
        service,
        db,
      ),
    );
    await _pumpDialog(tester);
    expect(find.byKey(const ValueKey('pdf-password-dialog')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('pdf-password-field')),
      'wrong',
    );
    await tester.tap(find.byKey(const ValueKey('pdf-password-submit')));
    await _pumpDialog(tester);
    expect(
      find.text('That password did not work. Try again.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('pdf-password-field')),
      'secret',
    );
    await tester.tap(find.byKey(const ValueKey('pdf-password-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-password-dialog')), findsNothing);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(find.text('secret'), findsNothing);
    expect(tester.takeException(), isNull);
    await _disposeView(tester);
  });

  testWidgets('cancelled password shows friendly error and deletes temp file',
      (tester) async {
    _useView(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      final password = await passwordProvider?.call();
      if (password == null) {
        throw const PdfPasswordException('cancelled');
      }
      return _FakeDocument(sourceName: 'unexpected-doc');
    }

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: PdfView(
            nodeId: 'node-1',
            name: 'locked.pdf',
            documentOpener: opener,
          ),
        ),
        service,
        db,
      ),
    );
    await _pumpDialog(tester);
    await tester.tap(find.byKey(const ValueKey('pdf-password-cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pdf-error')), findsOneWidget);
    expect(
      find.textContaining('This PDF needs a password to open.'),
      findsOneWidget,
    );
    expect(service.tempFile!.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
    await _disposeView(tester);
  });

  testWidgets('controls and search fit at 200 percent text', (tester) async {
    _useView(tester);
    _largeText(tester);
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final service = _service(db);
    Future<PdfDocument> opener(
      String path, {
      PdfPasswordProvider? passwordProvider,
    }) async {
      return _FakeDocument(sourceName: 'large-text-doc');
    }

    await _pumpOpenPdf(
      tester,
      db: db,
      service: service,
      opener: opener,
    );
    expect(find.byKey(const ValueKey('pdf-controls')), findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-page-indicator')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('pdf-search-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-search-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-search-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _disposeView(tester);
  });
}
