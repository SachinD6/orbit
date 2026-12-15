import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Renderer interfaces only. The pdfx barrel exports viewer widgets that
// need a newer Flutter than this app ships.
// ignore: implementation_imports
import 'package:pdfx/src/renderer/interfaces/document.dart';
// ignore: implementation_imports
import 'package:pdfx/src/renderer/interfaces/page.dart';

import '../main.dart';
import '../ui/tokens.dart';

/// Opens a decrypted temp file. Tests can swap out the PDFium platform call.
typedef PdfDocumentOpener = Future<PdfDocument> Function(String path);

/// Deletes a decrypted temp file. Defaults to the vault service helper.
typedef PdfTempFileDeleter = Future<void> Function(File file);

enum _PdfStage { loading, ready, error }

class PdfView extends ConsumerStatefulWidget {
  const PdfView({
    super.key,
    required this.nodeId,
    required this.name,
    this.documentOpener,
    this.tempFileDeleter,
  });

  final String nodeId;
  final String name;

  @visibleForTesting
  final PdfDocumentOpener? documentOpener;

  @visibleForTesting
  final PdfTempFileDeleter? tempFileDeleter;

  @override
  ConsumerState<PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends ConsumerState<PdfView> {
  _PdfStage _stage = _PdfStage.loading;
  PdfDocument? _document;
  File? _tempFile;
  PdfTempFileDeleter? _deleter;
  Uint8List? _pageBytes;
  int _page = 1;
  int _pagesCount = 0;
  var _loadingPage = false;
  int _attempt = 0;
  int _pageAttempt = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _attempt++;
    _pageAttempt++;
    _release();
    super.dispose();
  }

  Future<void> _open({bool retry = false}) async {
    final attempt = ++_attempt;
    if (retry) {
      _release();
      setState(() {
        _stage = _PdfStage.loading;
        _pageBytes = null;
        _page = 1;
        _pagesCount = 0;
        _loadingPage = false;
      });
    }
    File? file;
    PdfDocument? document;
    try {
      final service = ref.read(vaultServiceProvider);
      _deleter = widget.tempFileDeleter ?? service.deleteTempFile;
      file = await service.decryptToTempFile(widget.nodeId);
      if (!mounted || attempt != _attempt) {
        await _deleteQuietly(file);
        return;
      }
      _tempFile = file;
      final opener = widget.documentOpener ?? PdfDocument.openFile;
      document = await opener(file.path);
      if (!mounted || attempt != _attempt) {
        await _closeQuietly(document);
        await _deleteQuietly(file);
        if (identical(_tempFile, file)) _tempFile = null;
        return;
      }
      _document = document;
      final opened = document;
      final bytes = await _renderPage(opened, 1);
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _stage = _PdfStage.ready;
        _pagesCount = opened.pagesCount;
        _page = 1;
        _pageBytes = bytes;
      });
    } on Object {
      await _fail(document, file, attempt);
    }
  }

  Future<void> _fail(
    PdfDocument? document,
    File? file,
    int attempt,
  ) async {
    if (document != null) {
      if (identical(_document, document)) _document = null;
      await _closeQuietly(document);
    }
    if (file != null) {
      if (identical(_tempFile, file)) _tempFile = null;
      await _deleteQuietly(file);
    }
    if (!mounted || attempt != _attempt) return;
    setState(() => _stage = _PdfStage.error);
  }

  Future<Uint8List> _renderPage(PdfDocument document, int pageNumber) async {
    final page = await document.getPage(pageNumber);
    try {
      final image = await page.render(
        width: page.width * 2,
        height: page.height * 2,
        format: PdfPageImageFormat.png,
      );
      if (image == null) throw const FormatException('empty page');
      return image.bytes;
    } finally {
      await _closePageQuietly(page);
    }
  }

  Future<void> _goToPage(int pageNumber) async {
    final document = _document;
    if (document == null || _loadingPage) return;
    if (pageNumber < 1 || pageNumber > _pagesCount) return;
    final attempt = ++_pageAttempt;
    final openAttempt = _attempt;
    setState(() => _loadingPage = true);
    try {
      final bytes = await _renderPage(document, pageNumber);
      if (!mounted || attempt != _pageAttempt || openAttempt != _attempt) {
        return;
      }
      setState(() {
        _page = pageNumber;
        _pageBytes = bytes;
        _loadingPage = false;
      });
    } on Object {
      if (!mounted || attempt != _pageAttempt) return;
      setState(() {
        _stage = _PdfStage.error;
        _loadingPage = false;
      });
      _release();
    }
  }

  void _release() {
    final document = _document;
    _document = null;
    final file = _tempFile;
    _tempFile = null;
    if (document == null && file == null) return;
    unawaited(_closeAndDelete(document, file));
  }

  Future<void> _closeAndDelete(PdfDocument? document, File? file) async {
    if (document != null) await _closeQuietly(document);
    if (file != null) await _deleteQuietly(file);
  }

  Future<void> _closeQuietly(PdfDocument document) async {
    try {
      await document.close();
    } on Object {
      // The document may already be closed.
    }
  }

  Future<void> _closePageQuietly(PdfPage page) async {
    try {
      await page.close();
    } on Object {
      // The page may already be closed.
    }
  }

  Future<void> _deleteQuietly(File file) async {
    final deleter = _deleter;
    if (deleter == null) return;
    try {
      await deleter(file);
    } on Object {
      // Best effort. The system temp dir is swept by the OS.
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _PdfStage.loading => _loading(),
      _PdfStage.error => _error(context),
      _PdfStage.ready => _ready(context),
    };
  }

  Widget _loading() {
    return Center(
      child: Semantics(
        label: 'Opening PDF',
        child: const CircularProgressIndicator(),
      ),
    );
  }

  Widget _error(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.six,
          108,
          OrbitSpacing.six,
          OrbitSpacing.six,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                gradient: OrbitColors.heroGradient,
                shape: BoxShape.circle,
                border: Border.all(color: OrbitColors.heroBorder),
              ),
              child: Icon(
                Icons.picture_as_pdf_outlined,
                size: 32,
                color: OrbitColors.textSecondary,
              ),
            ),
            const SizedBox(height: OrbitSpacing.four),
            Text(
              'Could not open this PDF.',
              key: const ValueKey('pdf-error'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: OrbitSpacing.one),
            Text(
              'The file is still safe in your vault.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: OrbitSpacing.four),
            OutlinedButton(
              key: const ValueKey('pdf-retry'),
              onPressed: () => _open(retry: true),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ready(BuildContext context) {
    final bytes = _pageBytes;
    return Stack(
      children: [
        Positioned.fill(child: _pageBody(context, bytes)),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _controls(context),
        ),
      ],
    );
  }

  Widget _pageBody(BuildContext context, Uint8List? bytes) {
    if (bytes == null) return _loading();
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 108, 0, 96),
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Image.memory(
              bytes,
              key: const ValueKey('pdf-page-image'),
              width: constraints.maxWidth,
              fit: BoxFit.fitWidth,
              semanticLabel: '${widget.name} page $_page',
            ),
          ),
        );
      },
    );
  }

  Widget _controls(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          0,
          OrbitSpacing.four,
          OrbitSpacing.three,
        ),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.two,
              vertical: OrbitSpacing.one,
            ),
            decoration: BoxDecoration(
              color: OrbitColors.surfaceRaised,
              borderRadius: BorderRadius.circular(OrbitRadii.full),
              border: Border.all(color: OrbitColors.hairline),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(
                    OrbitColors.isDark ? 0.32 : 0.08,
                  ),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const ValueKey('pdf-prev'),
                  tooltip: 'Previous page',
                  onPressed: _page > 1 && !_loadingPage
                      ? () => _goToPage(_page - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OrbitSpacing.two,
                    ),
                    child: Text(
                      'Page $_page of $_pagesCount',
                      key: const ValueKey('pdf-page-indicator'),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: OrbitColors.textPrimary,
                          ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('pdf-next'),
                  tooltip: 'Next page',
                  onPressed: _page < _pagesCount && !_loadingPage
                      ? () => _goToPage(_page + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
