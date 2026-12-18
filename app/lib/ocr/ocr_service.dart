import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'tagging.dart';

const int maxOcrTextChars = 50000;
const int maxOcrImageBytes = 16 * 1024 * 1024;
const int maxOcrPdfPages = 5;
const int maxOcrSuggestedTags = maxAutoTags;
const Duration ocrTimeout = Duration(seconds: 30);

class OcrException implements Exception {
  const OcrException(this.message);

  final String message;

  @override
  String toString() => 'OcrException: $message';
}

/// Bounded OCR output. Text is capped at [maxOcrTextChars] and suggested tags
/// are normalized, deduplicated, and capped at [maxOcrSuggestedTags].
class OcrResult {
  OcrResult({
    required String text,
    Iterable<String> suggestedTags = const <String>[],
  })  : text = truncateText(text, maxOcrTextChars),
        suggestedTags = List.unmodifiable(
          normalizeTags(suggestedTags, max: maxOcrSuggestedTags),
        );

  final String text;
  final List<String> suggestedTags;
}

const OcrException ocrUnavailableError =
    OcrException('On-device OCR is not available.');

abstract class OcrService {
  bool get available;

  Future<OcrResult> recognizeImage(Uint8List bytes, {required String name});

  Future<OcrResult> recognizePdf(
    File file, {
    int maxPages = maxOcrPdfPages,
  });

  Future<void> dispose();
}

/// Shared guards for OCR backends: opt-in availability, image size cap, PDF
/// page cap, timeout, one in-flight call at a time, bounded result, and no
/// exception text carrying recognized content.
abstract class OcrServiceBase implements OcrService {
  OcrServiceBase({Duration timeout = ocrTimeout}) : _timeout = timeout;

  final Duration _timeout;
  var _busy = false;
  var _disposed = false;

  @override
  Future<OcrResult> recognizeImage(
    Uint8List bytes, {
    required String name,
  }) async {
    if (!available) throw ocrUnavailableError;
    if (bytes.isEmpty) throw const OcrException('The image is empty.');
    if (bytes.length > maxOcrImageBytes) {
      throw const OcrException('The image is too large for on-device OCR.');
    }
    return _run(() => recognizeImageImpl(bytes, name: name));
  }

  @override
  Future<OcrResult> recognizePdf(
    File file, {
    int maxPages = maxOcrPdfPages,
  }) {
    final pages = maxPages < 1
        ? 1
        : (maxPages > maxOcrPdfPages ? maxOcrPdfPages : maxPages);
    return _run(() => recognizePdfImpl(file, maxPages: pages));
  }

  Future<OcrResult> _run(Future<OcrResult> Function() action) async {
    if (!available) throw ocrUnavailableError;
    if (_disposed) throw StateError('OCR service is disposed');
    if (_busy) throw StateError('OCR is already running');
    _busy = true;
    try {
      final result = await action().timeout(_timeout);
      return OcrResult(
        text: result.text,
        suggestedTags: result.suggestedTags,
      );
    } on OcrException {
      rethrow;
    } on TimeoutException {
      throw const OcrException('OCR timed out.');
    } on StateError {
      rethrow;
    } on Object {
      throw const OcrException('Could not read text from this file.');
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disposeImpl();
  }

  Future<OcrResult> recognizeImageImpl(
    Uint8List bytes, {
    required String name,
  });

  Future<OcrResult> recognizePdfImpl(File file, {required int maxPages});

  Future<void> disposeImpl() async {}
}

class OcrUnavailableService implements OcrService {
  const OcrUnavailableService();

  @override
  bool get available => false;

  @override
  Future<OcrResult> recognizeImage(
    Uint8List bytes, {
    required String name,
  }) {
    return Future<OcrResult>.error(ocrUnavailableError);
  }

  @override
  Future<OcrResult> recognizePdf(
    File file, {
    int maxPages = maxOcrPdfPages,
  }) {
    return Future<OcrResult>.error(ocrUnavailableError);
  }

  @override
  Future<void> dispose() async {}
}

/// Configurable in-memory backend for tests and widget fakes.
class FakeOcrService extends OcrServiceBase {
  FakeOcrService({
    bool available = true,
    this.text = '',
    List<String> suggestedTags = const <String>[],
    this.delay = Duration.zero,
    this.failWith,
    super.timeout = ocrTimeout,
  })  : _available = available,
        _suggestedTags = suggestedTags;

  bool _available;
  String text;
  List<String> _suggestedTags;
  Duration delay;
  Object? failWith;
  int imageCalls = 0;
  int pdfCalls = 0;
  int? lastMaxPages;
  String? lastImageName;
  Uint8List? lastImageBytes;
  String? lastPdfPath;
  var disposed = false;

  @override
  bool get available => _available;

  set available(bool value) => _available = value;

  set suggestedTags(List<String> value) => _suggestedTags = value;

  @override
  Future<OcrResult> recognizeImageImpl(
    Uint8List bytes, {
    required String name,
  }) async {
    imageCalls++;
    lastImageName = name;
    lastImageBytes = bytes;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final error = failWith;
    if (error != null) throw error;
    return OcrResult(text: text, suggestedTags: _suggestedTags);
  }

  @override
  Future<OcrResult> recognizePdfImpl(
    File file, {
    required int maxPages,
  }) async {
    pdfCalls++;
    lastMaxPages = maxPages;
    lastPdfPath = file.path;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final error = failWith;
    if (error != null) throw error;
    return OcrResult(text: text, suggestedTags: _suggestedTags);
  }

  @override
  Future<void> disposeImpl() async {
    disposed = true;
  }
}
