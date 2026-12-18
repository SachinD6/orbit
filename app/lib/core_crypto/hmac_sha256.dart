import 'dart:ffi';
import 'dart:typed_data';

/// Streaming HMAC-SHA256 backed by libsodium when it loads.
///
/// The Dart HMAC runs at about 54 MB/s on desktop while libsodium's C
/// implementation is several times faster, and every upload hashes its whole
/// file before the first part. Returns null when libsodium is unavailable so
/// callers keep the pure Dart fallback.
StreamingHmacSha256? startNativeHmacSha256(List<int> key) {
  final native = _SodiumHmacBindings.instance;
  if (native == null) return null;
  return native.start(key);
}

abstract interface class StreamingHmacSha256 {
  void add(List<int> bytes);

  Uint8List finish();

  /// Releases native buffers. Safe to call more than once.
  void close();
}

typedef _HmacInitNative = Int32 Function(
  Pointer<Uint8>,
  Pointer<Uint8>,
  Size,
);
typedef _HmacInit = int Function(Pointer<Uint8>, Pointer<Uint8>, int);

typedef _HmacUpdateNative = Int32 Function(
  Pointer<Uint8>,
  Pointer<Uint8>,
  Size,
);
typedef _HmacUpdate = int Function(Pointer<Uint8>, Pointer<Uint8>, int);

typedef _HmacFinalNative = Int32 Function(Pointer<Uint8>, Pointer<Uint8>);
typedef _HmacFinal = int Function(Pointer<Uint8>, Pointer<Uint8>);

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

// libsodium's crypto_auth_hmacsha256_state is two SHA-256 states. 512 bytes
// leaves plenty of headroom across versions without reading its layout.
const int _stateBytes = 512;
const int _chunkBytes = 256 * 1024;
const int _macBytes = 32;

class _HmacBuffers {
  _HmacBuffers(this._wipe, this._free, this.state, this.input, this.output);

  final _Wipe _wipe;
  final _Free _free;
  final Pointer<Uint8> state;
  final Pointer<Uint8> input;
  final Pointer<Uint8> output;
  bool released = false;

  void wipeInput(int length) => _wipe(input, length);

  void wipeOutput() => _wipe(output, _macBytes);

  void release() {
    if (released) return;
    released = true;
    _wipe(state, _stateBytes);
    _wipe(input, _chunkBytes);
    _wipe(output, _macBytes);
    for (final pointer in [state, input, output]) {
      _free(pointer.cast<Void>());
    }
  }
}

final Finalizer<_HmacBuffers> _hmacFinalizer =
    Finalizer<_HmacBuffers>((buffers) => buffers.release());

class _SodiumHmacBindings {
  _SodiumHmacBindings._(this._init, this._update, this._final, this._malloc,
      this._free, this._wipe);

  static final _SodiumHmacBindings? instance = _open();

  final _HmacInit _init;
  final _HmacUpdate _update;
  final _HmacFinal _final;
  final _Malloc _malloc;
  final _Free _free;
  final _Wipe _wipe;

  static _SodiumHmacBindings? _open() {
    try {
      final library = DynamicLibrary.open('libsodium.so');
      final init = library.lookupFunction<_HmacInitNative, _HmacInit>(
        'crypto_auth_hmacsha256_init',
      );
      final update = library.lookupFunction<_HmacUpdateNative, _HmacUpdate>(
        'crypto_auth_hmacsha256_update',
      );
      final finalize = library.lookupFunction<_HmacFinalNative, _HmacFinal>(
        'crypto_auth_hmacsha256_final',
      );
      final libc = DynamicLibrary.process();
      final malloc = libc.lookupFunction<_MallocNative, _Malloc>('malloc');
      final free = libc.lookupFunction<_FreeNative, _Free>('free');
      final wipe = _resolveWipe(library);
      return _SodiumHmacBindings._(
        init,
        update,
        finalize,
        malloc,
        free,
        wipe,
      );
    } on Object {
      return null;
    }
  }

  StreamingHmacSha256 start(List<int> key) {
    final buffers = _HmacBuffers(
      _wipe,
      _free,
      _alloc(_stateBytes),
      _alloc(_chunkBytes),
      _alloc(_macBytes),
    );
    try {
      final keyLength = key.isEmpty ? 1 : key.length;
      final keyPtr = _alloc(keyLength);
      try {
        if (key.isNotEmpty) {
          keyPtr.asTypedList(key.length).setAll(0, key);
        }
        if (_init(buffers.state, keyPtr, key.length) != 0) {
          throw StateError('HMAC init failed');
        }
      } finally {
        _wipe(keyPtr, keyLength);
        _free(keyPtr.cast<Void>());
      }
      final token = Object();
      _hmacFinalizer.attach(token, buffers, detach: token);
      return _SodiumHmacSession(this, buffers, token);
    } on Object {
      buffers.release();
      rethrow;
    }
  }

  Pointer<Uint8> _alloc(int length) {
    final pointer = _malloc(length < 1 ? 1 : length).cast<Uint8>();
    if (pointer == nullptr) {
      throw StateError('malloc failed');
    }
    return pointer;
  }
}

class _SodiumHmacSession implements StreamingHmacSha256 {
  _SodiumHmacSession(this._bindings, this._buffers, this._token);

  final _SodiumHmacBindings _bindings;
  final _HmacBuffers _buffers;
  final Object _token;
  bool _closed = false;

  @override
  void add(List<int> bytes) {
    if (_closed) throw StateError('HMAC session is closed');
    var offset = 0;
    while (offset < bytes.length) {
      final count = bytes.length - offset > _chunkBytes
          ? _chunkBytes
          : bytes.length - offset;
      final chunk = _buffers.input.asTypedList(count);
      if (bytes is Uint8List) {
        chunk.setRange(0, count, bytes, offset);
      } else {
        for (var i = 0; i < count; i++) {
          chunk[i] = bytes[offset + i];
        }
      }
      try {
        if (_bindings._update(_buffers.state, _buffers.input, count) != 0) {
          throw StateError('HMAC update failed');
        }
      } finally {
        _buffers.wipeInput(count);
      }
      offset += count;
    }
  }

  @override
  Uint8List finish() {
    if (_closed) throw StateError('HMAC session is closed');
    final result = _bindings._final(_buffers.state, _buffers.output);
    if (result != 0) {
      close();
      throw StateError('HMAC final failed');
    }
    final mac = Uint8List.fromList(_buffers.output.asTypedList(_macBytes));
    _buffers.wipeOutput();
    close();
    return mac;
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _hmacFinalizer.detach(_token);
    _buffers.release();
  }
}
