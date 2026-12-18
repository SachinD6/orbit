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

typedef _MemzeroNative = Void Function(Pointer<Void>, Size);
typedef _Memzero = void Function(Pointer<Void>, int);
typedef _Wipe = void Function(Pointer<Uint8>, int);

_Wipe _resolveWipe(DynamicLibrary library) {
  try {
    final memzero =
        library.lookupFunction<_MemzeroNative, _Memzero>('sodium_memzero');
    return (Pointer<Uint8> pointer, int length) {
      if (pointer == nullptr || length <= 0) return;
      memzero(pointer.cast<Void>(), length);
    };
  } on Object {
    return (Pointer<Uint8> pointer, int length) {
      if (pointer == nullptr || length <= 0) return;
      pointer.asTypedList(length).fillRange(0, length, 0);
    };
  }
}

/// Reusable native scratch space for one [SodiumCrypto] instance.
///
/// Reusing the input, output, key, nonce, and AAD buffers removes six
/// malloc/free pairs and repeated page faults from every block seal/open.
class _SodiumArena {
  _SodiumArena(this._malloc, this._free, this._wipe)
      : key = _alloc(_malloc, _keyBytes),
        nonce = _alloc(_malloc, _nonceBytes),
        written = _alloc(_malloc, 8).cast<Uint64>();

  static const int _keyBytes = 32;
  static const int _nonceBytes = 24;
  static const int _writtenBytes = 8;

  final _Malloc _malloc;
  final _Free _free;
  final _Wipe _wipe;
  final Pointer<Uint8> key;
  final Pointer<Uint8> nonce;
  final Pointer<Uint64> written;

  Pointer<Uint8> input = nullptr;
  int inputCap = 0;
  Pointer<Uint8> output = nullptr;
  int outputCap = 0;
  Pointer<Uint8> aad = nullptr;
  int aadCap = 0;
  bool _released = false;

  Pointer<Uint8> ensureInput(int length) {
    final needed = length < 1 ? 1 : length;
    if (input != nullptr && inputCap >= needed) return input;
    _freeBuffer(input, inputCap);
    input = nullptr;
    inputCap = 0;
    final cap = needed < 1024 ? 1024 : needed;
    input = _alloc(_malloc, cap);
    inputCap = cap;
    return input;
  }

  Pointer<Uint8> ensureOutput(int length) {
    final needed = length < 1 ? 1 : length;
    if (output != nullptr && outputCap >= needed) return output;
    _freeBuffer(output, outputCap);
    output = nullptr;
    outputCap = 0;
    final cap = needed < 1024 ? 1024 : needed;
    output = _alloc(_malloc, cap);
    outputCap = cap;
    return output;
  }

  Pointer<Uint8> ensureAad(int length) {
    final needed = length < 1 ? 1 : length;
    if (aad != nullptr && aadCap >= needed) return aad;
    _freeBuffer(aad, aadCap);
    aad = nullptr;
    aadCap = 0;
    final cap = needed < 1024 ? 1024 : needed;
    aad = _alloc(_malloc, cap);
    aadCap = cap;
    return aad;
  }

  void _freeBuffer(Pointer<Uint8> pointer, int cap) {
    if (pointer == nullptr) return;
    _wipe(pointer, cap);
    _free(pointer.cast<Void>());
  }

  /// Wipes the secrets left by one seal/open call while keeping the scratch
  /// allocations available for reuse.
  void wipeCall({
    required int inputLength,
    required int aadLength,
    required int outputLength,
  }) {
    _wipe(key, _keyBytes);
    _wipe(nonce, _nonceBytes);
    _wipe(written.cast<Uint8>(), _writtenBytes);
    _wipe(input, inputLength);
    _wipe(aad, aadLength);
    _wipe(output, outputLength);
  }

  static Pointer<Uint8> _alloc(_Malloc malloc, int length) {
    final pointer = malloc(length < 1 ? 1 : length).cast<Uint8>();
    if (pointer == nullptr) {
      throw StateError('malloc failed');
    }
    return pointer;
  }

  void release() {
    if (_released) return;
    _released = true;
    _wipe(key, _keyBytes);
    _wipe(nonce, _nonceBytes);
    _wipe(written.cast<Uint8>(), _writtenBytes);
    _freeBuffer(input, inputCap);
    _freeBuffer(output, outputCap);
    _freeBuffer(aad, aadCap);
    input = nullptr;
    output = nullptr;
    aad = nullptr;
    inputCap = 0;
    outputCap = 0;
    aadCap = 0;
    _free(key.cast<Void>());
    _free(nonce.cast<Void>());
    _free(written.cast<Void>());
  }
}

final Finalizer<_SodiumArena> _arenaFinalizer =
    Finalizer<_SodiumArena>((arena) => arena.release());

/// libsodium XChaCha20-Poly1305 IETF block AEAD.
///
/// Keys are 32 bytes, nonces 24 bytes, and the sealed form is ciphertext ||
/// tag. Native scratch buffers are reused across calls; each call still
/// copies its inputs in and its result out, so callers keep owning Dart
/// lists and no native memory escapes the call.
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
    final malloc = libc.lookupFunction<_MallocNative, _Malloc>('malloc');
    final free = libc.lookupFunction<_FreeNative, _Free>('free');
    final wipe = _resolveWipe(library);
    if (!_sodiumReady) {
      if (_init() < 0) {
        throw const CryptoFailure('sodium_init failed');
      }
      _sodiumReady = true;
    }
    _tagBytes = _abytes();
    _nonceBytes = _npubbytes();
    if (_tagBytes != 16 || _nonceBytes != 24) {
      throw const CryptoFailure('unexpected libsodium AEAD parameters');
    }
    _arena = _SodiumArena(malloc, free, wipe);
    _arenaFinalizer.attach(this, _arena, detach: this);
  }

  static const int _keyBytes = 32;
  static bool _sodiumReady = false;

  late final _SodiumInit _init;
  late final _Encrypt _encrypt;
  late final _Decrypt _decrypt;
  late final _Size _abytes;
  late final _Size _npubbytes;
  late final int _tagBytes;
  late final int _nonceBytes;
  late final _SodiumArena _arena;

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
    List<int> prefix = const <int>[],
  }) {
    _checkKey(key);
    _checkNonce(nonce);
    final outLength = plaintext.length + _tagBytes;
    try {
      _copyInto(_arena.key, key);
      _copyInto(_arena.nonce, nonce);
      final message = _arena.ensureInput(plaintext.length);
      _copyInto(message, plaintext);
      final aadPtr = _arena.ensureAad(aad.length);
      _copyInto(aadPtr, aad);
      final out = _arena.ensureOutput(outLength);
      final result = _encrypt(
        out,
        _arena.written,
        message,
        plaintext.length,
        aadPtr,
        aad.length,
        nullptr,
        _arena.nonce,
        _arena.key,
      );
      if (result != 0) {
        throw const CryptoFailure('sodium encrypt failed');
      }
      if (_arena.written.value != outLength) {
        throw const CryptoFailure('sodium encrypt length mismatch');
      }
      if (prefix.isEmpty) return _read(out, outLength);
      final prefixed = Uint8List(prefix.length + outLength);
      prefixed.setAll(0, prefix);
      prefixed.setRange(
        prefix.length,
        prefix.length + outLength,
        out.asTypedList(outLength),
      );
      return prefixed;
    } finally {
      _arena.wipeCall(
        inputLength: plaintext.length,
        aadLength: aad.length,
        outputLength: outLength,
      );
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
    try {
      _copyInto(_arena.key, key);
      _copyInto(_arena.nonce, nonce);
      final sealed = _arena.ensureInput(ciphertext.length);
      _copyInto(sealed, ciphertext);
      final aadPtr = _arena.ensureAad(aad.length);
      _copyInto(aadPtr, aad);
      final out = _arena.ensureOutput(outLength);
      final result = _decrypt(
        out,
        _arena.written,
        nullptr,
        sealed,
        ciphertext.length,
        aadPtr,
        aad.length,
        _arena.nonce,
        _arena.key,
      );
      if (result != 0 || _arena.written.value != outLength) {
        throw const CryptoFailure('sodium decrypt failed');
      }
      return _read(out, outLength);
    } finally {
      _arena.wipeCall(
        inputLength: ciphertext.length,
        aadLength: aad.length,
        outputLength: outLength,
      );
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

  static void _copyInto(Pointer<Uint8> pointer, List<int> bytes) {
    if (bytes.isEmpty) return;
    pointer.asTypedList(bytes.length).setAll(0, bytes);
  }

  Uint8List _read(Pointer<Uint8> pointer, int length) {
    if (length == 0) return Uint8List(0);
    return Uint8List.fromList(pointer.asTypedList(length));
  }
}
