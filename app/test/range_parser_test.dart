import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/streaming_server/range_parser.dart';

void main() {
  group('accepted single ranges', () {
    test('start-end', () {
      expect(parseRangeHeader('bytes=0-0', 100), const ByteRange(0, 0));
      expect(parseRangeHeader('bytes=0-99', 100), const ByteRange(0, 99));
      expect(parseRangeHeader('bytes=10-19', 100), const ByteRange(10, 19));
    });

    test('start-end clamps past the end', () {
      expect(parseRangeHeader('bytes=0-1000', 100), const ByteRange(0, 99));
      expect(parseRangeHeader('bytes=90-200', 100), const ByteRange(90, 99));
    });

    test('open ended', () {
      expect(parseRangeHeader('bytes=50-', 100), const ByteRange(50, 99));
      expect(parseRangeHeader('bytes=99-', 100), const ByteRange(99, 99));
    });

    test('suffix', () {
      expect(parseRangeHeader('bytes=-1', 100), const ByteRange(99, 99));
      expect(parseRangeHeader('bytes=-15', 100), const ByteRange(85, 99));
      expect(parseRangeHeader('bytes=-100', 100), const ByteRange(0, 99));
      expect(parseRangeHeader('bytes=-1000', 100), const ByteRange(0, 99));
    });

    test('unit is case insensitive and surrounding spaces are ignored', () {
      expect(parseRangeHeader('BYTES=10-19', 100), const ByteRange(10, 19));
      expect(parseRangeHeader(' bytes=10-19 ', 100), const ByteRange(10, 19));
    });

    test('single byte file', () {
      expect(parseRangeHeader('bytes=0-', 1), const ByteRange(0, 0));
      expect(parseRangeHeader('bytes=-1', 1), const ByteRange(0, 0));
    });
  });

  group('absent or malformed ranges return null', () {
    final malformed = <String?>[
      null,
      '',
      'bytes=',
      'bytes=-',
      'bytes=abc',
      'bytes=1-2-3',
      'bytes=+1-2',
      'bytes=1 - 2',
      'bytes=1.5-2',
      'items=0-1',
      'range=bytes=0-1',
      'bytes=5-4',
    ];
    for (final header in malformed) {
      test(header == null ? 'absent' : '"$header"', () {
        expect(parseRangeHeader(header, 100), isNull);
      });
    }
  });

  group('unsatisfiable or unsupported ranges throw', () {
    final rejected = <String>[
      'bytes=0-1,4-5',
      'bytes=0-1,',
      'bytes=-5,-1',
      'bytes=100-',
      'bytes=100-200',
      'bytes=-0',
    ];
    for (final header in rejected) {
      test(header, () {
        expect(
          () => parseRangeHeader(header, 100),
          throwsA(isA<RangeNotSatisfiable>()),
        );
      });
    }

    test('any range on an empty file', () {
      for (final header in <String>['bytes=0-', 'bytes=0-0', 'bytes=-1']) {
        expect(
          () => parseRangeHeader(header, 0),
          throwsA(isA<RangeNotSatisfiable>()),
          reason: header,
        );
      }
    });
  });

  test('Content-Range builders', () {
    expect(buildContentRange(10, 19, 100), 'bytes 10-19/100');
    expect(buildUnsatisfiedContentRange(100), 'bytes */100');
  });
}
