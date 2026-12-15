import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/ui/theme.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:orbit/viewer/pdf_view.dart';
// ignore: implementation_imports
import 'package:pdfx/src/renderer/interfaces/document.dart';
// ignore: implementation_imports
import 'package:pdfx/src/renderer/interfaces/page.dart';

const _tinyPng = <int>[
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  10,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  0,
  1,
  0,
  0,
  5,
  0,
  1,
  13,
  10,
  45,
  180,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
];

class _FakePdfService extends VaultService {
  _FakePdfService({
    required super.db,
    required super.gateway,
    required super.metadataGateway,
    required super.session,
    required super.clockFactory,
  });

  int decryptCalls = 0;
  int deleteCalls = 0;
  File? tempFile;

  @override
  Future<File> decryptToTempFile(String nodeId, {Directory? directory}) async {
    decryptCalls++;
    final dir = directory ?? Directory.systemTemp;
    final file = File(
      '${dir.path}/fake-decrypted-$decryptCalls.pdf',
    );
    file.writeAsBytesSync(_tinyPng, flush: true);
    tempFile = file;
    return file;
  }

  @override
  Future<void> deleteTempFile(File file) async {
    deleteCalls++;
    if (file.existsSync()) file.deleteSync();
  }
}

class _FakePageImage extends PdfPageImage {
  _FakePageImage(Uint8List imageBytes)
      : super(
          id: 'img',
          pageNumber: 1,
          width: 1,
          height: 1,
          bytes: imageBytes,
          format: PdfPageImageFormat.png,
          quality: 100,
        );

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

class _FakePage extends PdfPage {
  _FakePage(this.bytes, PdfDocument document, int pageNumber)
      : super(
          document: document,
          id: 'page-$pageNumber',
          pageNumber: pageNumber,
          width: 100,
          height: 140,
          autoCloseAndroid: false,
        );

  final Uint8List bytes;
  var closed = false;

  @override
  Future<PdfPageImage> render({
    required double width,
    required double height,
    PdfPageImageFormat format = PdfPageImageFormat.jpeg,
    String? backgroundColor,
    ui.Rect? cropRect,
    int quality = 100,
    bool forPrint = false,
    bool removeTempFile = true,
  }) async {
    return _FakePageImage(bytes);
  }

  @override
  Future<PdfPageTexture> createTexture() =>
      throw UnimplementedError('not used in tests');

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

class _FakeDocument extends PdfDocument {
  _FakeDocument(this.bytes, {int pages = 2})
      : super(sourceName: 'fake.pdf', id: 'fake-doc', pagesCount: pages);

  final Uint8List bytes;
  final List<_FakePage> pages = [];
  var closed = false;

  @override
  Future<PdfPage> getPage(int pageNumber,
      {bool autoCloseAndroid = false}) async {
    final page = _FakePage(bytes, this, pageNumber);
    pages.add(page);
    return page;
  }

  @override
  Future<void> close() async {
    closed = true;
    isClosed = true;
  }

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

_FakePdfService _service() {
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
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

Widget _app(Widget home, _FakePdfService service) {
  return ProviderScope(
    overrides: [vaultServiceProvider.overrideWithValue(service)],
    child: MaterialApp(theme: orbitTheme(), home: home),
  );
}

void _useView(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

bool _buttonEnabled(WidgetTester tester, String key) {
  final button = tester.widget<IconButton>(find.byKey(ValueKey<String>(key)));
  return button.onPressed != null;
}

void main() {
  testWidgets('shows page 1 of N, pages with next, deletes temp on dispose',
      (tester) async {
    _useView(tester);
    final service = _service();
    _FakeDocument? document;
    var opens = 0;
    Future<PdfDocument> opener(String path) async {
      opens++;
      document = _FakeDocument(Uint8List.fromList(_tinyPng));
      return document!;
    }

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: PdfView(
            nodeId: 'node-1',
            name: 'doc.pdf',
            documentOpener: opener,
          ),
        ),
        service,
      ),
    );
    await tester.pumpAndSettle();

    expect(opens, 1);
    expect(service.decryptCalls, 1);
    expect(find.byKey(const ValueKey('pdf-page-image')), findsOneWidget);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsOneWidget);
    expect(find.byTooltip('Previous page'), findsOneWidget);
    expect(_buttonEnabled(tester, 'pdf-prev'), isFalse);
    expect(_buttonEnabled(tester, 'pdf-next'), isTrue);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(_buttonEnabled(tester, 'pdf-prev'), isTrue);
    expect(_buttonEnabled(tester, 'pdf-next'), isFalse);

    await tester.tap(find.byTooltip('Previous page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(service.tempFile!.existsSync(), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump();

    expect(document!.closed, isTrue);
    expect(service.deleteCalls, greaterThanOrEqualTo(1));
    expect(service.tempFile!.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a plain error state and retry opens the document',
      (tester) async {
    _useView(tester);
    final service = _service();
    var opens = 0;
    Future<PdfDocument> opener(String path) async {
      opens++;
      if (opens == 1) throw StateError('no engine');
      return _FakeDocument(Uint8List.fromList(_tinyPng));
    }

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: PdfView(
            nodeId: 'node-1',
            name: 'doc.pdf',
            documentOpener: opener,
          ),
        ),
        service,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pdf-error')), findsOneWidget);
    expect(find.text('Could not open this PDF.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('pdf-retry')));
    await tester.pumpAndSettle();

    expect(opens, 2);
    expect(service.decryptCalls, 2);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
