import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_cipher.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_crypto/sodium_crypto.dart';
import 'package:orbit/core_models/models.dart';

Uint8List _bytes(int length, int seed) {
  final out = Uint8List(length);
  var state = seed * 2654435761 + 1;
  for (var i = 0; i < length; i++) {
    state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
    out[i] = state >> 16;
  }
  return out;
}

void main() {
  SodiumCrypto? sodium;
  Object? loadError;
  try {
    sodium = SodiumCrypto();
  } catch (error) {
    loadError = error;
  }
  final skipReason =
      loadError == null ? null : 'libsodium did not load: $loadError';
  final key = _bytes(32, 1);
  const dart = DartBlockCipher();

  group('sodium accessors', () {
    test('nonce and tag lengths come from libsodium', () {
      expect(sodium!.nonceBytes, 24);
      expect(sodium.tagBytes, 16);
      expect(defaultBlockCipher.name, 'libsodium');
    });
  }, skip: skipReason);

  group('cross compatibility', () {
    const sizes = <int>[0, 1, 15, 16, 17, 4096, 2 * 1024 * 1024 + 3];
    for (final size in sizes) {
      test('size $size', () {
        final plain = _bytes(size, size + 11);
        final nonce = _bytes(24, size + 99);
        final aad = _bytes(22, size + 7);
        final dartSealed = dart.seal(
          key: key,
          nonce: nonce,
          aad: aad,
          plaintext: plain,
        );
        final sodiumSealed = sodium!.seal(
          key: key,
          nonce: nonce,
          aad: aad,
          plaintext: plain,
        );
        expect(sodiumSealed, dartSealed);
        expect(
          sodium.open(key: key, nonce: nonce, aad: aad, ciphertext: dartSealed),
          plain,
        );
        expect(
          dart.open(key: key, nonce: nonce, aad: aad, ciphertext: sodiumSealed),
          plain,
        );
        expect(dartSealed.length, size + 16);
      });
    }
  }, skip: skipReason);

  group('authentication failures', () {
    final nonce = _bytes(24, 5);
    final aad = _bytes(22, 6);
    final plain = _bytes(4096, 7);

    Uint8List sealWith(BlockCipher cipher) => cipher.seal(
          key: key,
          nonce: nonce,
          aad: aad,
          plaintext: plain,
        );

    test('tampered ciphertext fails on both backends', () {
      for (final cipher in <BlockCipher>[dart, sodium!]) {
        final tampered = sealWith(cipher);
        tampered[10] ^= 1;
        expect(
          () =>
              dart.open(key: key, nonce: nonce, aad: aad, ciphertext: tampered),
          throwsA(isA<CryptoFailure>()),
        );
        expect(
          () => sodium!.open(
            key: key,
            nonce: nonce,
            aad: aad,
            ciphertext: tampered,
          ),
          throwsA(isA<CryptoFailure>()),
        );
      }
    });

    test('wrong aad fails on both backends', () {
      final wrongAad = Uint8List.fromList(aad);
      wrongAad[0] ^= 1;
      for (final cipher in <BlockCipher>[dart, sodium!]) {
        final sealed = sealWith(cipher);
        expect(
          () => dart.open(
            key: key,
            nonce: nonce,
            aad: wrongAad,
            ciphertext: sealed,
          ),
          throwsA(isA<CryptoFailure>()),
        );
        expect(
          () => sodium!.open(
            key: key,
            nonce: nonce,
            aad: wrongAad,
            ciphertext: sealed,
          ),
          throwsA(isA<CryptoFailure>()),
        );
      }
    });

    test('wrong key fails on both backends', () {
      final wrongKey = _bytes(32, 2);
      for (final cipher in <BlockCipher>[dart, sodium!]) {
        final sealed = sealWith(cipher);
        expect(
          () => dart.open(
            key: wrongKey,
            nonce: nonce,
            aad: aad,
            ciphertext: sealed,
          ),
          throwsA(isA<CryptoFailure>()),
        );
        expect(
          () => sodium!.open(
            key: wrongKey,
            nonce: nonce,
            aad: aad,
            ciphertext: sealed,
          ),
          throwsA(isA<CryptoFailure>()),
        );
      }
    });
  }, skip: skipReason);

  group('on disk layout', () {
    test('nonce || ciphertext || tag is plain + 40 bytes', () {
      final plain = _bytes(1000, 8);
      for (final cipher in <BlockCipher>[dart, sodium!]) {
        final sealed = encryptBlock(key, 2, 5, plain, cipher: cipher);
        expect(sealed.length, plain.length + 40);
        expect(sealed.sublist(0, 24), nonceForBlock(key, 2));
        expect(decryptBlock(key, 2, 5, sealed, cipher: cipher), plain);
      }
    });
  }, skip: skipReason);

  group('backend selection', () {
    test('android load failure throws instead of falling back', () {
      expect(
        () => selectBlockCipher(
          () => SodiumCrypto(libraryPath: '/nonexistent/libsodium.so'),
          isAndroid: true,
        ),
        throwsA(isA<CryptoFailure>()),
      );
    });

    test('desktop load failure falls back to dart', () {
      final cipher = selectBlockCipher(
        () => SodiumCrypto(libraryPath: '/nonexistent/libsodium.so'),
        isAndroid: false,
      );
      expect(cipher, isA<DartBlockCipher>());
      expect(cipher.name, 'dart');
    });

    test('successful loader is used as is', () {
      final cipher = selectBlockCipher(() => dart, isAndroid: true);
      expect(cipher, same(dart));
    });
  });
}
