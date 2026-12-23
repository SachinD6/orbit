import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'ocr_service.dart';
import 'tagging.dart';

const double _maxPdfPageSide = 2000;
const int maxOcrPdfBytes = 64 * 1024 * 1024;

const Set<String> _imageExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
};

/// Android implementation backed by the bundled ML Kit text recognizer.
/// Runs fully on-device; nothing here logs, uploads, or sends text anywhere.
class MlKitOcrService extends OcrServiceBase {
  TextRecognizer? _recognizer;
  final Random _random = Random.secure();

  @override
  bool get available => Platform.isAndroid;

  TextRecognizer get _active => _recognizer ??= TextRecognizer();

  Future<Directory> _tempDir() async {
    final base = await getTemporaryDirectory();
    final dir = Directory(p.join(base.path, 'orbit-ocr'));
    await dir.create(recursive: true);
    return dir;
  }

  String _tempName(String extension) {
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return '$buffer$extension';
  }

  String _imageExtension(String name) {
    final extension = p.extension(name).toLowerCase();
    return _imageExtensions.contains(extension) ? extension : '.img';
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // A leftover temp copy lives only in the private app temp folder.
    }
  }

  @override
  Future<OcrResult> recognizeImageImpl(
    Uint8List bytes, {
    required String name,
  }) async {
    final dir = await _tempDir();
    final file = File(p.join(dir.path, _tempName(_imageExtension(name))));
    try {
      await file.writeAsBytes(bytes, flush: true);
      final recognized =
          await _active.processImage(InputImage.fromFilePath(file.path));
      return OcrResult(
        text: recognized.text,
        suggestedTags: extractAutoTags(recognized.text),
      );
    } finally {
      await _deleteQuietly(file);
    }
  }

  @override
  Future<OcrResult> recognizePdfImpl(
    File file, {
    required int maxPages,
  }) async {
    final size = await file.length();
    if (size > maxOcrPdfBytes) {
      throw const OcrException('The PDF is too large for on-device OCR.');
    }
    final dir = await _tempDir();
    final tempFiles = <File>[];
    PdfDocument? document;
    try {
      document = await PdfDocument.openFile(file.path);
      final pageCount = min(document.pages.length, maxPages);
      final parts = <String>[];
      for (var pageNumber = 1; pageNumber <= pageCount; pageNumber++) {
        final page = document.pages[pageNumber - 1];
        final longest = max(page.width, page.height);
        final scale = longest > 0 ? min(2.0, _maxPdfPageSide / longest) : 2.0;
        final rendered = await page.render(
          fullWidth: max(1.0, page.width * scale),
          fullHeight: max(1.0, page.height * scale),
        );
        if (rendered == null) continue;
        try {
          final image = await rendered.createImage();
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            if (data == null) continue;
            final pageFile = File(p.join(dir.path, _tempName('.png')));
            tempFiles.add(pageFile);
            await pageFile.writeAsBytes(
              data.buffer.asUint8List(),
              flush: true,
            );
            final recognized = await _active.processImage(
              InputImage.fromFilePath(pageFile.path),
            );
            if (recognized.text.trim().isNotEmpty) parts.add(recognized.text);
            await _deleteQuietly(pageFile);
          } finally {
            image.dispose();
          }
        } finally {
          rendered.dispose();
        }
      }
      final text = parts.join('\n\n');
      return OcrResult(text: text, suggestedTags: extractAutoTags(text));
    } finally {
      if (document != null) {
        try {
          await document.dispose();
        } on Object {
          // The document may already be closed.
        }
      }
      for (final tempFile in tempFiles) {
        await _deleteQuietly(tempFile);
      }
    }
  }

  @override
  Future<void> disposeImpl() async {
    final recognizer = _recognizer;
    _recognizer = null;
    if (recognizer == null) return;
    try {
      await recognizer.close();
    } on Object {
      // Closing a recognizer twice or after teardown is harmless.
    }
  }
}
