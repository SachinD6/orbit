import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ocr/mlkit_ocr_service.dart';
import 'package:orbit/ocr/ocr_service.dart';
import 'package:orbit/ocr/tagging.dart';

void main() {
  group('tagging', () {
    test('normalizes whitespace, case, and length', () {
      expect(normalizeTag('  Hello   World  '), 'hello world');
      expect(normalizeTag('\t\n'), '');
      expect(normalizeTag('a' * 40), 'a' * 32);
    });

    test('dedupes and caps tags per node', () {
      final tags = normalizeTags([
        'One',
        ' one ',
        'TWO',
        '',
        for (var i = 0; i < 40; i++) 'tag$i',
      ]);
      expect(tags.length, maxTagsPerNode);
      expect(tags.first, 'one');
      expect(tags[1], 'two');
      expect(tags.toSet().length, tags.length);
    });

    test('extractAutoTags is deterministic, bounded, and drops stopwords', () {
      const text = 'Invoice invoice INVOICE total total this that with '
          'tax 2024 tax receipt receipt receipt receipt alpha beta gamma delta '
          'zeta eta theta iota kappa';
      final first = extractAutoTags(text);
      final second = extractAutoTags(text);
      expect(first, second);
      expect(first.length, lessThanOrEqualTo(maxAutoTags));
      expect(first.first, 'receipt');
      expect(first, contains('invoice'));
      expect(first, isNot(contains('this')));
      expect(first, isNot(contains('with')));
      expect(first, isNot(contains('2024')));
      expect(extractAutoTags(text, max: 0), isEmpty);
      expect(extractAutoTags('a a a a ha ha', max: 1), isEmpty);
    });

    test('extractAutoTags keeps unicode words within caps', () {
      final tags = extractAutoTags('नमस्ते नमस्ते invoice', max: 2);
      expect(tags, contains('नमस्ते'));
      expect(tags, contains('invoice'));
    });

    test('truncateText stays within max chars', () {
      expect(truncateText('hello', 3), 'hel');
      expect(truncateText('hello', 0), '');
      final cut = truncateText('😀😀😀', 3);
      expect(cut.length, lessThanOrEqualTo(3));
      expect(cut, '😀');
    });
  });

  group('OcrResult', () {
    test('bounds text and tags', () {
      final result = OcrResult(
        text: 'x' * (maxOcrTextChars + 100),
        suggestedTags: [
          for (var i = 0; i < 50; i++) 'Tag $i',
          ' tag 0 ',
        ],
      );
      expect(result.text.length, maxOcrTextChars);
      expect(result.suggestedTags.length, maxOcrSuggestedTags);
      expect(result.suggestedTags.toSet().length, result.suggestedTags.length);
    });
  });

  group('OcrUnavailableService', () {
    test('reports unavailable and errors without touching files', () async {
      const service = OcrUnavailableService();
      expect(service.available, isFalse);
      await expectLater(
        service.recognizeImage(Uint8List.fromList([1, 2, 3]), name: 'a.png'),
        throwsA(isA<OcrException>()),
      );
      await expectLater(
        service.recognizePdf(File('missing.pdf')),
        throwsA(isA<OcrException>()),
      );
      await service.dispose();
    });
  });

  group('OcrServiceBase guards', () {
    test('rejects empty and oversized images before invoking backend',
        () async {
      final service = FakeOcrService(text: 'ok');
      await expectLater(
        service.recognizeImage(Uint8List(0), name: 'empty.png'),
        throwsA(isA<OcrException>()),
      );
      final huge = Uint8List(maxOcrImageBytes + 1);
      await expectLater(
        service.recognizeImage(huge, name: 'huge.png'),
        throwsA(isA<OcrException>()),
      );
      expect(service.imageCalls, 0);
    });

    test('clamps PDF page count to the five-page cap', () async {
      final service = FakeOcrService(text: 'pdf text');
      final file = File('${Directory.systemTemp.path}/orbit-ocr-test.pdf');
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      await service.recognizePdf(file, maxPages: 99);
      expect(service.lastMaxPages, maxOcrPdfPages);
      await service.recognizePdf(file, maxPages: 2);
      expect(service.lastMaxPages, 2);
      await service.recognizePdf(file, maxPages: 0);
      expect(service.lastMaxPages, 1);
    });

    test('bounds backend result and caps suggested tags', () async {
      final service = FakeOcrService(
        text: 'y' * (maxOcrTextChars + 5),
        suggestedTags: [for (var i = 0; i < 40; i++) 'T$i'],
      );
      final result = await service.recognizeImage(
        Uint8List.fromList([1]),
        name: 'big.png',
      );
      expect(result.text.length, maxOcrTextChars);
      expect(result.suggestedTags.length, maxOcrSuggestedTags);
      expect(service.lastImageName, 'big.png');
    });

    test('allows one in-flight call at a time', () async {
      final service = FakeOcrService(
        text: 'ok',
        delay: const Duration(milliseconds: 80),
      );
      final bytes = Uint8List.fromList([1, 2, 3]);
      final first = service.recognizeImage(bytes, name: 'one.png');
      await expectLater(
        service.recognizeImage(bytes, name: 'two.png'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        service.recognizePdf(File('x.pdf')),
        throwsA(isA<StateError>()),
      );
      expect(await first, isA<OcrResult>());
      expect(
        await service.recognizeImage(bytes, name: 'three.png'),
        isA<OcrResult>(),
      );
    });

    test('times out and releases busy state', () async {
      final service = FakeOcrService(
        text: 'late',
        delay: const Duration(milliseconds: 120),
        timeout: const Duration(milliseconds: 15),
      );
      await expectLater(
        service.recognizeImage(Uint8List.fromList([1]), name: 'slow.png'),
        throwsA(
          isA<OcrException>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
      service.delay = Duration.zero;
      expect(
        (await service.recognizeImage(
          Uint8List.fromList([1]),
          name: 'fast.png',
        ))
            .text,
        'late',
      );
    });

    test('wraps backend failures as OcrException without payload', () async {
      final service = FakeOcrService(
        failWith: const FormatException('secret text in error'),
      );
      await expectLater(
        service.recognizeImage(Uint8List.fromList([1]), name: 'bad.png'),
        throwsA(
          isA<OcrException>().having(
            (error) => error.message,
            'message',
            isNot(contains('secret')),
          ),
        ),
      );
    });

    test('unavailable fake never calls backend', () async {
      final service = FakeOcrService(available: false, text: 'nope');
      await expectLater(
        service.recognizeImage(Uint8List.fromList([1]), name: 'a.png'),
        throwsA(isA<OcrException>()),
      );
      expect(service.imageCalls, 0);
    });

    test('dispose is idempotent and blocks later calls', () async {
      final service = FakeOcrService(text: 'ok');
      await service.dispose();
      await service.dispose();
      expect(service.disposed, isTrue);
      await expectLater(
        service.recognizeImage(Uint8List.fromList([1]), name: 'a.png'),
        throwsA(isA<StateError>()),
      );
    });

    test('does not log recognized text or tags', () async {
      final logs = <String>[];
      final service = FakeOcrService(
        text: 'top secret passport number 12345',
        suggestedTags: const ['secret-tag'],
      );
      await runZoned(
        () async {
          final result = await service.recognizeImage(
            Uint8List.fromList([1]),
            name: 'private-name.png',
          );
          expect(result.text, contains('top secret'));
          extractAutoTags(result.text);
          await service.dispose();
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => logs.add(line),
        ),
      );
      expect(logs, isEmpty);
    });
  });

  group('MlKitOcrService PDF guard', () {
    test('rejects PDFs larger than 64 MiB before opening them', () async {
      final dir = await Directory.systemTemp.createTemp('orbit-ocr-cap-');
      final file = File('${dir.path}/oversized.pdf');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final raf = await file.open(mode: FileMode.write);
      await raf.truncate(maxOcrPdfBytes + 1);
      await raf.close();

      final service = MlKitOcrService();
      await expectLater(
        service.recognizePdfImpl(file, maxPages: 1),
        throwsA(
          isA<OcrException>().having(
            (error) => error.message,
            'message',
            contains('too large'),
          ),
        ),
      );
    });
  });
}
