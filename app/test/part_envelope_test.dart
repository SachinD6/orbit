import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/telegram_gateway/part_envelope.dart';

final _key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
final _wrongKey = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
final _nonce = Uint8List.fromList(List<int>.generate(24, (i) => i));

const _vaultId = '0123456789abcdef0123456789abcdef';
const _uploadId = 'fedcba9876543210fedcba9876543210';
const _fileId = '00112233445566778899aabbccddeeff';
const _versionId = 'version-0123456789abcdef0123456789abcdef';
const _versionChars =
    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';

PartHeader _header({
  String vaultId = _vaultId,
  String uploadId = _uploadId,
  String fileId = _fileId,
  String versionId = _versionId,
  int partNumber = 2,
  int partCount = 3,
  int blockSize = 262144,
  int partSize = 4194344,
  int blockCount = 16,
}) {
  return PartHeader(
    formatVersion: partHeaderFormatVersion,
    vaultId: vaultId,
    uploadId: uploadId,
    fileId: fileId,
    versionId: versionId,
    partNumber: partNumber,
    partCount: partCount,
    blockSize: blockSize,
    partSize: partSize,
    blockCount: blockCount,
  );
}

void _expectHeader(PartHeader actual, PartHeader expected) {
  expect(actual.formatVersion, expected.formatVersion);
  expect(actual.vaultId, expected.vaultId);
  expect(actual.uploadId, expected.uploadId);
  expect(actual.fileId, expected.fileId);
  expect(actual.versionId, expected.versionId);
  expect(actual.partNumber, expected.partNumber);
  expect(actual.partCount, expected.partCount);
  expect(actual.blockSize, expected.blockSize);
  expect(actual.partSize, expected.partSize);
  expect(actual.blockCount, expected.blockCount);
}

String _pad(String body) => body + '=' * ((4 - body.length % 4) % 4);

String _randomHex(Random random) => List.generate(
      32,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();

String _randomVersionId(Random random) {
  final length = 1 + random.nextInt(64);
  return String.fromCharCodes([
    for (var i = 0; i < length; i++)
      _versionChars.codeUnitAt(random.nextInt(_versionChars.length)),
  ]);
}

PartHeader _randomHeader(Random random) {
  final partCount = 1 + random.nextInt(0xFFFFFFFF);
  return _header(
    vaultId: _randomHex(random),
    uploadId: _randomHex(random),
    fileId: _randomHex(random),
    versionId: _randomVersionId(random),
    partNumber: 1 + random.nextInt(partCount),
    partCount: partCount,
    blockSize: 1 + random.nextInt(1 << 20),
    partSize: (random.nextInt(1 << 30) << 10) + random.nextInt(1 << 10) + 1,
    blockCount: 1 + random.nextInt(1 << 16),
  );
}

void main() {
  group('field validation', () {
    test('rejects zero partCount', () {
      expect(() => _header(partCount: 0), throwsArgumentError);
    });

    test('rejects partNumber outside 1..partCount', () {
      expect(() => _header(partNumber: 0), throwsArgumentError);
      expect(
        () => _header(partNumber: 4, partCount: 3),
        throwsArgumentError,
      );
    });

    test('rejects malformed ids', () {
      expect(() => _header(vaultId: '0123456789abcdef'), throwsArgumentError);
      expect(
        () => _header(uploadId: 'FEDCBA9876543210FEDCBA9876543210'),
        throwsArgumentError,
      );
      expect(
        () => _header(fileId: 'g0112233445566778899aabbccddeeff'),
        throwsArgumentError,
      );
    });

    test('rejects zero and negative sizes', () {
      expect(() => _header(blockSize: 0), throwsArgumentError);
      expect(() => _header(blockSize: -1), throwsArgumentError);
      expect(() => _header(partSize: 0), throwsArgumentError);
      expect(() => _header(partSize: -1), throwsArgumentError);
      expect(() => _header(blockCount: 0), throwsArgumentError);
    });

    test('rejects versionId outside the bounded shape', () {
      expect(() => _header(versionId: ''), throwsArgumentError);
      expect(() => _header(versionId: 'v' * 65), throwsArgumentError);
      expect(() => _header(versionId: 'has space'), throwsArgumentError);
    });

    test('rejects an unsupported formatVersion', () {
      expect(
        () => PartHeader(
          formatVersion: partHeaderFormatVersion + 1,
          vaultId: _vaultId,
          uploadId: _uploadId,
          fileId: _fileId,
          versionId: _versionId,
          partNumber: 1,
          partCount: 1,
          blockSize: 1,
          partSize: 1,
          blockCount: 1,
        ),
        throwsArgumentError,
      );
    });
  });

  group('round trip', () {
    test('round trips every field', () {
      final header = _header(
        vaultId: 'aabbccddeeff00112233445566778899',
        uploadId: '99887766554433221100ffeeddccbbaa',
        fileId: '1234567890abcdef1234567890abcdef',
        versionId: 'version-aa11bb22cc33dd44ee55ff6677889900',
        partNumber: 3,
        partCount: 7,
        blockSize: 1048576,
        partSize: 16777256,
        blockCount: 32,
      );
      final caption = encodePartHeader(
        header,
        _key,
        nonceSource: () => _nonce,
      );

      expect(caption.startsWith(partHeaderMarker), isTrue);
      expect(captionLength(header, _key, _nonce), caption.length);
      _expectHeader(decodePartHeader(caption, _key)!, header);
    });

    test('round trips integers near 32 and 64 bit maxima', () {
      final header = _header(
        partNumber: 0xFFFFFFFF,
        partCount: 0xFFFFFFFF,
        blockSize: 0xFFFFFFFF,
        partSize: 0x7FFFFFFFFFFFFFFF,
        blockCount: 0xFFFFFFFF,
      );
      final caption = encodePartHeader(
        header,
        _key,
        nonceSource: () => _nonce,
      );

      _expectHeader(decodePartHeader(caption, _key)!, header);
    });

    test('caption is opaque and far under the caption limit', () {
      final header = _header(
        versionId: 'v' * 64,
        partNumber: 0xFFFFFFFF,
        partCount: 0xFFFFFFFF,
        blockSize: 0xFFFFFFFF,
        partSize: 0x7FFFFFFFFFFFFFFF,
        blockCount: 0xFFFFFFFF,
      );
      final caption = encodePartHeader(
        header,
        _key,
        nonceSource: () => _nonce,
      );
      final body = caption.substring(partHeaderMarker.length);
      final envelope = base64Url.decode(_pad(body));

      expect(caption.length, lessThan(256));
      expect(caption.length, lessThan(1024));
      expect(base64Url.encode(envelope).length, lessThan(1024));
      expect(base64.encode(envelope).length, lessThan(1024));
      expect(
        RegExp(r'^o1:[A-Za-z0-9_-]+$').hasMatch(caption),
        isTrue,
        reason: 'marker plus base64url only, nothing human readable',
      );
      // Names cannot reach the header: PartHeader has no name field.
      expect(caption.contains('report.pdf'), isFalse);
      expect(caption.contains(header.versionId), isFalse);
    });

    test('trims whitespace around the caption', () {
      final header = _header();
      final caption = encodePartHeader(
        header,
        _key,
        nonceSource: () => _nonce,
      );

      _expectHeader(decodePartHeader('\n  $caption\t ', _key)!, header);
    });

    test('fixed nonce injection is reproducible', () {
      final header = _header();
      final first = encodePartHeader(
        header,
        _key,
        nonceSource: () => List<int>.filled(24, 7),
      );
      final second = encodePartHeader(
        header,
        _key,
        nonceSource: () => List<int>.filled(24, 7),
      );
      final other = encodePartHeader(
        header,
        _key,
        nonceSource: () => List<int>.filled(24, 8),
      );

      expect(first, second);
      expect(first, isNot(other));
    });

    test('default nonce differs on every encode', () {
      final header = _header();
      final first = encodePartHeader(header, _key);
      final second = encodePartHeader(header, _key);

      expect(first, isNot(second));
      _expectHeader(decodePartHeader(first, _key)!, header);
      _expectHeader(decodePartHeader(second, _key)!, header);
    });

    test('tampered base64 fails with a typed error', () {
      final caption = encodePartHeader(
        _header(),
        _key,
        nonceSource: () => _nonce,
      );
      final body = caption.substring(partHeaderMarker.length).split('');
      final middle = body.length ~/ 2;
      body[middle] = body[middle] == 'A' ? 'B' : 'A';
      final flipped = partHeaderMarker + body.join();
      final truncated = caption.substring(0, caption.length - 4);

      expect(
        () => decodePartHeader(flipped, _key),
        throwsA(isA<PartHeaderError>()),
      );
      expect(
        () => decodePartHeader(truncated, _key),
        throwsA(isA<PartHeaderError>()),
      );
    });

    test('wrong metadata key fails with a typed error', () {
      final caption = encodePartHeader(
        _header(),
        _key,
        nonceSource: () => _nonce,
      );

      expect(
        () => decodePartHeader(caption, _wrongKey),
        throwsA(isA<PartHeaderError>()),
      );
    });

    test('captions without the marker return null', () {
      expect(decodePartHeader('', _key), isNull);
      expect(decodePartHeader('a plain caption', _key), isNull);
      expect(decodePartHeader('o2:AAAA', _key), isNull);
      expect(decodePartHeader('O1:AAAA', _key), isNull);
      expect(decodePartHeader('prefix o1:AAAA', _key), isNull);
    });

    test('marked garbage fails with a typed error', () {
      expect(
        () => decodePartHeader('o1:', _key),
        throwsA(isA<PartHeaderError>()),
      );
      expect(
        () => decodePartHeader('o1:not base64!', _key),
        throwsA(isA<PartHeaderError>()),
      );
      expect(
        () => decodePartHeader('o1:AAAA', _key),
        throwsA(isA<PartHeaderError>()),
      );
    });
  });

  group('fuzz', () {
    test('200 random valid headers round trip under 256 chars', () {
      final random = Random(20241214);
      var maxLength = 0;
      for (var i = 0; i < 200; i++) {
        final header = _randomHeader(random);
        final nonce = List<int>.generate(24, (_) => random.nextInt(256));
        final caption = encodePartHeader(
          header,
          _key,
          nonceSource: () => nonce,
        );
        maxLength = max(maxLength, caption.length);
        expect(caption.length, lessThan(256));
        _expectHeader(decodePartHeader(caption, _key)!, header);
      }
      expect(maxLength, lessThan(256));
      expect(maxLength, lessThan(1024));
    });
  });
}
