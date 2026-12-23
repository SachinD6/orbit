import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';

final _fileKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
final _wrongKey = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
const _blockSize = 16;

List<Uint8List> _encryptAll(List<int> plain) {
  final blocks = chunkPlaintext(plain, _blockSize);
  return [
    for (var i = 0; i < blocks.length; i++)
      encryptBlock(_fileKey, i, blocks.length, blocks[i]),
  ];
}

List<int> _randomBytes(int length, int seed) {
  final random = Random(seed);
  return List<int>.generate(length, (_) => random.nextInt(256));
}

void main() {
  group('round trip sizes', () {
    for (final size in [0, 1, _blockSize - 1, _blockSize, _blockSize + 1]) {
      test('size $size', () {
        final plain = _randomBytes(size, size + 7);
        final blocks = chunkPlaintext(plain, _blockSize);
        final encrypted = _encryptAll(plain);
        final decrypted = [
          for (var i = 0; i < blocks.length; i++)
            decryptBlock(_fileKey, i, blocks.length, encrypted[i]),
        ];
        expect(decrypted.expand((b) => b).toList(), plain);
      });
    }

    test('multi block random bytes via decryptRange full file', () {
      final plain = _randomBytes(1000, 42);
      final encrypted = _encryptAll(plain);
      final slice = decryptRange(
        getCipherBlock: (i) => encrypted[i],
        fileKey: _fileKey,
        start: 0,
        length: plain.length,
        blockSize: _blockSize,
        totalPlainSize: plain.length,
      );
      expect(slice, plain);
    });
  });

  group('deriveOrbitKey matches package HKDF', () {
    test('metadata label cross-check', () async {
      final master = _randomBytes(32, 9);
      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
      final derived = await hkdf.deriveKey(
        secretKey: SecretKey(master),
        info: utf8.encode('metadata'),
      );
      final mine = deriveOrbitKey(master, 'metadata');
      expect(mine, derived.bytes);
      expect(mine.length, 32);
      expect(deriveOrbitKey(master, 'snapshot'), isNot(mine));
    });
  });

  group('wrap and unwrap file key', () {
    test('round trip with random nonce stored', () {
      final wrapKey = deriveOrbitKey(_fileKey, 'filewrap');
      final wrapped = wrapFileKey(wrapKey, _fileKey);
      expect(wrapped.length, 24 + 32 + 16);
      expect(unwrapFileKey(wrapKey, wrapped), _fileKey);
    });

    test('wrong wrapping key fails', () {
      final wrapped = wrapFileKey(_fileKey, _fileKey);
      expect(
        () => unwrapFileKey(_wrongKey, wrapped),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('non-32-byte unwrapped key fails with explicit CryptoFailure', () {
      final wrapKey = deriveOrbitKey(_fileKey, 'filewrap');
      const cipher = DartXchacha20.poly1305Aead();
      final shortBox = cipher.encryptSync(
        List<int>.filled(16, 7),
        secretKey: SecretKeyData(wrapKey),
      );
      expect(
        () => unwrapFileKey(wrapKey, shortBox.concatenation()),
        throwsA(
          isA<CryptoFailure>().having(
            (e) => e.message,
            'message',
            'unwrapped key must be 32 bytes',
          ),
        ),
      );
    });
  });

  group('tamper failures', () {
    test('tampered ciphertext fails', () {
      final encrypted = _encryptAll(_randomBytes(20, 3));
      final tampered = Uint8List.fromList(encrypted[0]);
      tampered[30] ^= 1;
      expect(
        () => decryptBlock(_fileKey, 0, encrypted.length, tampered),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('wrong totalBlocks fails through AAD', () {
      final encrypted = _encryptAll(_randomBytes(20, 4));
      expect(
        () => decryptBlock(_fileKey, 0, encrypted.length + 1, encrypted[0]),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('missing final flag fails when more blocks expected', () {
      final encrypted = _encryptAll(_randomBytes(_blockSize, 5));
      expect(encrypted.length, 1);
      expect(
        () => decryptBlock(_fileKey, 0, 2, encrypted[0]),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('wrong file key fails', () {
      final encrypted = _encryptAll(_randomBytes(20, 6));
      expect(
        () => decryptBlock(_wrongKey, 0, encrypted.length, encrypted[0]),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('wrong block index fails', () {
      final encrypted = _encryptAll(_randomBytes(40, 8));
      expect(
        () => decryptBlock(_fileKey, 1, encrypted.length, encrypted[0]),
        throwsA(isA<CryptoFailure>()),
      );
    });
  });

  group('empty block rule', () {
    test('empty input yields one empty final block', () {
      final blocks = chunkPlaintext(const <int>[], _blockSize);
      expect(blocks.length, 1);
      expect(blocks.single, isEmpty);
      final encrypted = _encryptAll(const <int>[]);
      expect(decryptBlock(_fileKey, 0, 1, encrypted[0]), isEmpty);
    });

    test('empty non-final block rejected on encrypt', () {
      expect(
        () => encryptBlock(_fileKey, 0, 2, const <int>[]),
        throwsArgumentError,
      );
      expect(
        () => encryptBlock(_fileKey, 1, 2, const <int>[]),
        throwsArgumentError,
      );
    });

    test('empty block rejected on decrypt when totalBlocks != 1', () {
      final emptyCipher = Uint8List(cipherBlockOverhead);
      expect(
        () => decryptBlock(_fileKey, 0, 2, emptyCipher),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('invalid block geometry is rejected', () {
      final validCipher = encryptBlock(_fileKey, 0, 1, const [1, 2, 3]);
      expect(() => aadForBlock(0, 0, false, 1), throwsArgumentError);
      expect(() => aadForBlock(-1, 2, false, 1), throwsArgumentError);
      expect(() => aadForBlock(2, 2, false, 1), throwsArgumentError);
      expect(() => aadForBlock(0, 1, true, -1), throwsArgumentError);
      expect(() => aadForBlock(0, 1, true, 0x100000000), throwsArgumentError);
      expect(
        () => encryptBlock(_fileKey, 0, 0, const [1]),
        throwsArgumentError,
      );
      expect(
        () => encryptBlock(_fileKey, 1, 1, const [1]),
        throwsArgumentError,
      );
      expect(
        () => decryptBlock(_fileKey, 0, 0, validCipher),
        throwsArgumentError,
      );
      expect(
        () => decryptBlock(_fileKey, -1, 1, validCipher),
        throwsArgumentError,
      );
      expect(
        () => decryptBlock(_fileKey, 1, 1, validCipher),
        throwsArgumentError,
      );
    });
  });

  group('decryptRange', () {
    test('never reads untouched blocks and returns exact slices', () {
      final plain = _randomBytes(100, 11);
      final encrypted = _encryptAll(plain);
      final read = <int>[];
      Uint8List slice(int start, int length) {
        read.clear();
        return decryptRange(
          getCipherBlock: (i) {
            read.add(i);
            return encrypted[i];
          },
          fileKey: _fileKey,
          start: start,
          length: length,
          blockSize: _blockSize,
          totalPlainSize: plain.length,
        );
      }

      expect(slice(0, 1), plain.sublist(0, 1));
      expect(read, [0]);
      expect(slice(15, 2), plain.sublist(15, 17));
      expect(read, [0, 1]);
      expect(slice(16, 16), plain.sublist(16, 32));
      expect(read, [1]);
      expect(slice(99, 1), plain.sublist(99, 100));
      expect(read, [6]);
      expect(slice(50, 0), isEmpty);
      expect(read, isEmpty);
    });

    test('nonce and aad shapes', () {
      expect(nonceForBlock(_fileKey, 3).length, 24);
      expect(nonceForBlock(_fileKey, 3), nonceForBlock(_fileKey, 3));
      expect(nonceForBlock(_fileKey, 3), isNot(nonceForBlock(_fileKey, 4)));
      final aad = aadForBlock(3, 10, false, 42);
      expect(aad.length, 1 + 8 + 8 + 1 + 4);
      expect(aad[0], 1);
      expect(aad[17], 0);
      expect(aadForBlock(9, 10, true, 42)[17], 1);
    });
  });
}
