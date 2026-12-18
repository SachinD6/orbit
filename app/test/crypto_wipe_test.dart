import 'dart:ffi';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_cipher.dart';
import 'package:orbit/core_crypto/hmac_sha256.dart';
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

typedef _MallocNative = Pointer<Void> Function(Size);
typedef _Malloc = Pointer<Void> Function(int);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _Free = void Function(Pointer<Void>);
typedef _MemzeroNative = Void Function(Pointer<Void>, Size);
typedef _Memzero = void Function(Pointer<Void>, int);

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

  group('sodium workspace wipes', () {
    test('repeated seal/open calls survive failures and buffer growth', () {
      final cipher = sodium!;
      const dart = DartBlockCipher();
      final key = _bytes(32, 1);
      final nonce = _bytes(24, 2);
      final aad = _bytes(22, 3);
      for (final size in <int>[0, 1, 15, 1024, 4096, 1024 * 1024 + 7, 32]) {
        final plain = _bytes(size, size + 10);
        final sealed = cipher.seal(
          key: key,
          nonce: nonce,
          aad: aad,
          plaintext: plain,
        );
        expect(
          sealed,
          dart.seal(key: key, nonce: nonce, aad: aad, plaintext: plain),
        );
        expect(
          cipher.open(key: key, nonce: nonce, aad: aad, ciphertext: sealed),
          plain,
        );

        final tampered = Uint8List.fromList(sealed);
        tampered[tampered.length - 1] ^= 1;
        expect(
          () => cipher.open(
            key: key,
            nonce: nonce,
            aad: aad,
            ciphertext: tampered,
          ),
          throwsA(isA<CryptoFailure>()),
        );

        // The workspace must still work after the failed call.
        final again = cipher.seal(
          key: key,
          nonce: nonce,
          aad: aad,
          plaintext: plain,
          prefix: const <int>[9, 9],
        );
        expect(again.sublist(2), sealed);
        expect(
          cipher.open(
            key: key,
            nonce: nonce,
            aad: aad,
            ciphertext: again.sublist(2),
          ),
          plain,
        );
      }
    });
  }, skip: skipReason);

  group('sodium_memzero binding', () {
    test('wipes a native heap buffer to zero', () {
      final DynamicLibrary library;
      try {
        library = DynamicLibrary.open('libsodium.so');
      } on ArgumentError catch (error) {
        markTestSkipped('libsodium did not load: $error');
        return;
      }
      final _Memzero memzero;
      try {
        memzero =
            library.lookupFunction<_MemzeroNative, _Memzero>('sodium_memzero');
      } on ArgumentError {
        markTestSkipped('sodium_memzero not exported');
        return;
      }
      final libc = DynamicLibrary.process();
      final malloc = libc.lookupFunction<_MallocNative, _Malloc>('malloc');
      final free = libc.lookupFunction<_FreeNative, _Free>('free');
      final pointer = malloc(64).cast<Uint8>();
      expect(pointer, isNot(nullptr));
      try {
        pointer.asTypedList(64).fillRange(0, 64, 0xAB);
        memzero(pointer.cast<Void>(), 64);
        expect(pointer.asTypedList(64).every((byte) => byte == 0), isTrue);
      } finally {
        free(pointer.cast<Void>());
      }
    });
  });

  group('native HMAC wipes', () {
    test('streaming chunks and repeated sessions match crypto HMAC', () {
      final payload = _bytes(600000, 4);
      final cases = <(List<int>, int)>[
        (_bytes(32, 5), 70000),
        (_bytes(16, 6), 4096),
        (<int>[], payload.length),
      ];
      for (final (key, chunkSize) in cases) {
        final session = startNativeHmacSha256(key);
        if (session == null) {
          markTestSkipped('libsodium HMAC unavailable');
          return;
        }
        var offset = 0;
        while (offset < payload.length) {
          final next = offset + chunkSize;
          final end = next > payload.length ? payload.length : next;
          session.add(payload.sublist(offset, end));
          offset = end;
        }
        final expected = crypto.Hmac(crypto.sha256, key).convert(payload).bytes;
        expect(session.finish(), expected);
        expect(() => session.add(const <int>[1]), throwsStateError);
        session.close();
        session.close();
      }

      final session = startNativeHmacSha256(_bytes(32, 7));
      if (session != null) {
        session.add(const <int>[1, 2, 3]);
        session.close();
        expect(() => session.finish(), throwsStateError);
      }
    });
  });
}
