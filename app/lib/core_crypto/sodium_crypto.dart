import 'dart:ffi';
import 'dart:typed_data';

import '../core_models/models.dart';
import 'block_cipher.dart';

typedef _SodiumInitNative = Int32 Function();
typedef _SodiumInit = int Function();

typedef _EncryptNative = Int32 Function(
  Pointer<Uint8>,
  Pointer<Uint64>,
  Pointer<Uint8>,
  Uint64,
  Pointer<Uint8>,
  Uint64,
  Pointer<Uint8>,
  Pointer<Uint8>,
  Pointer<Uint8>,
);
typedef _Encrypt = int Function(
  Pointer<Uint8>,
  Pointer<Uint64>,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  Pointer<Uint8>,
  Pointer<Uint8>,
);

typedef _DecryptNative = Int32 Function(
  Pointer<Uint8>,
  Pointer<Uint64>,
  Pointer<Uint8>,
  Pointer<Uint8>,
  Uint64,
  Pointer<Uint8>,
  Uint64,
  Pointer<Uint8>,
  Pointer<Uint8>,
);
typedef _Decrypt = int Function(
  Pointer<Uint8>,
  Pointer<Uint64>,
  Pointer<Uint8>,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  Pointer<Uint8>,
);

typedef _SizeNative = Size Function();
typedef _Size = int Function();

typedef _MallocNative = Pointer<Void> Function(Size);
typedef _Malloc = Pointer<Void> Function(int);

typedef _FreeNative = Void Function(Pointer<Void>);
typedef _Free = void Function(Pointer<Void>);

/// libsodium XChaCha20-Poly1305 IETF block AEAD.
///
/// Keys are 32 bytes, nonces 24 bytes, and the sealed form is ciphertext ||
/// tag. Every call allocates and frees its own buffers.
class SodiumCrypto implements BlockCipher {
  SodiumCrypto({String libraryPath = 'libsodium.so'}) {
    final library = DynamicLibrary.open(libraryPath);
    _init = library.lookupFunction<_SodiumInitNative, _SodiumInit>(
      'sodium_init',
    );
    _encrypt = library.lookupFunction<_EncryptNative, _Encrypt>(
      'crypto_aead_xchacha20poly1305_ietf_encrypt',
    );
    _decrypt = library.lookupFunction<_DecryptNative, _Decrypt>(
      'crypto_aead_xchacha20poly1305_ietf_decrypt',
    );
    _abytes = library.lookupFunction<_SizeNative, _Size>(
      'crypto_aead_xchacha20poly1305_ietf_abytes',
    );
    _npubbytes = library.lookupFunction<_SizeNative, _Size>(
      'crypto_aead_xchacha20poly1305_ietf_npubbytes',
    );
    final libc = DynamicLibrary.process();
    _malloc = libc.lookupFunction<_MallocNative, _Malloc>('malloc');
    _free = libc.lookupFunction<_FreeNative, _Free>('free');
    if (!_sodiumReady) {
      if (_init() < 0) {
        throw const CryptoFailure('sodium_init failed');
      }
      _sodiumReady = true;
    }
    _tagBytes = _abytes();
    _nonceBytes = _npubbytes();
  }

  static const int _keyBytes = 32;
  static bool _sodiumReady = false;

  late final _SodiumInit _init;
  late final _Encrypt _encrypt;
  late final _Decrypt _decrypt;
  late final _Size _abytes;
  late final _Size _npubbytes;
  late final _Malloc _malloc;
  late final _Free _free;
  late final int _tagBytes;
  late final int _nonceBytes;

  @override
  String get name => 'libsodium';

  int get nonceBytes => _nonceBytes;
  int get tagBytes => _tagBytes;

  @override
  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
  }) {
    _checkKey(key);
    _checkNonce(nonce);
    Pointer<Uint8> message = nullptr;
    Pointer<Uint8> ad = nullptr;
    Pointer<Uint8> noncePtr = nullptr;
    Pointer<Uint8> keyPtr = nullptr;
    Pointer<Uint8> out = nullptr;
    Pointer<Uint64> written = nullptr;
    final outLength = plaintext.length + _tagBytes;
    try {
      message = _copy(plaintext);
      ad = _copy(aad);
      noncePtr = _copy(nonce);
      keyPtr = _copy(key);
      out = _allocBytes(outLength);
      written = _allocU64();
      final result = _encrypt(
        out,
        written,
        message,
        plaintext.length,
        ad,
        aad.length,
        nullptr,
        noncePtr,
        keyPtr,
      );
      if (result != 0) {
        throw const CryptoFailure('sodium encrypt failed');
      }
      if (written.value != outLength) {
        throw const CryptoFailure('sodium encrypt length mismatch');
      }
      return _read(out, outLength);
    } finally {
      _free(out.cast<Void>());
      _free(written.cast<Void>());
      _free(message.cast<Void>());
      _free(ad.cast<Void>());
      _free(noncePtr.cast<Void>());
      _free(keyPtr.cast<Void>());
    }
  }

  @override
  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> ciphertext,
  }) {
    _checkKey(key);
    _checkNonce(nonce);
    if (ciphertext.length < _tagBytes) {
      throw const CryptoFailure('sodium decrypt failed');
    }
    final outLength = ciphertext.length - _tagBytes;
    Pointer<Uint8> sealed = nullptr;
    Pointer<Uint8> ad = nullptr;
    Pointer<Uint8> noncePtr = nullptr;
    Pointer<Uint8> keyPtr = nullptr;
    Pointer<Uint8> out = nullptr;
    Pointer<Uint64> written = nullptr;
    try {
      sealed = _copy(ciphertext);
      ad = _copy(aad);
      noncePtr = _copy(nonce);
      keyPtr = _copy(key);
      out = _allocBytes(outLength);
      written = _allocU64();
      final result = _decrypt(
        out,
        written,
        nullptr,
        sealed,
        ciphertext.length,
        ad,
        aad.length,
        noncePtr,
        keyPtr,
      );
      if (result != 0 || written.value != outLength) {
        throw const CryptoFailure('sodium decrypt failed');
      }
      return _read(out, outLength);
    } finally {
      _free(out.cast<Void>());
      _free(written.cast<Void>());
      _free(sealed.cast<Void>());
      _free(ad.cast<Void>());
      _free(noncePtr.cast<Void>());
      _free(keyPtr.cast<Void>());
    }
  }

  void _checkKey(List<int> key) {
    if (key.length != _keyBytes) {
      throw ArgumentError.value(key.length, 'key');
    }
  }

  void _checkNonce(List<int> nonce) {
    if (nonce.length != _nonceBytes) {
      throw ArgumentError.value(nonce.length, 'nonce');
    }
  }

  Pointer<Uint8> _copy(List<int> bytes) {
    final pointer = _allocBytes(bytes.length);
    if (bytes.isNotEmpty) {
      pointer.asTypedList(bytes.length).setAll(0, bytes);
    }
    return pointer;
  }

  Pointer<Uint8> _allocBytes(int length) {
    // malloc(0) may return null, so every empty buffer gets one real byte.
    final pointer = _malloc(length < 1 ? 1 : length).cast<Uint8>();
    if (pointer == nullptr) {
      throw StateError('malloc failed');
    }
    return pointer;
  }

  Pointer<Uint64> _allocU64() {
    final pointer = _malloc(8).cast<Uint64>();
    if (pointer == nullptr) {
      throw StateError('malloc failed');
    }
    return pointer;
  }

  Uint8List _read(Pointer<Uint8> pointer, int length) {
    if (length == 0) return Uint8List(0);
    return Uint8List.fromList(pointer.asTypedList(length));
  }
}
