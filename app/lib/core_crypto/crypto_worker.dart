import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../core_models/models.dart';
import '../core_transfer/transfer.dart' show PartVerificationFailure;
import '../vault/parity.dart';
import 'block_cipher.dart';
import 'block_crypto.dart';

const int _defaultIsolateThresholdBytes = 32 * 1024;
const int _opEncryptPartBlocks = 1;
const int _opDecryptRangeBlocks = 2;
const int _opDecryptContiguousRun = 3;
const int _opVerifyPartCipherBlocks = 4;
const int _opEncodeParityStripe = 5;
const int _opSealMetadataPayload = 6;
const int _opReadAndDecryptThumbnail = 7;
const int _opEncryptFileToEncryptedFile = 8;
const int _thumbnailNonceLength = 24;
const int _thumbnailTagLength = 16;
const int _thumbnailHeaderBytes = 3;
const int _thumbnailMinStoredBytes =
    _thumbnailNonceLength + _thumbnailTagLength + _thumbnailHeaderBytes;

const String _errPartVerification = 'part_verification';
const String _errCrypto = 'crypto';
const String _errParityRepair = 'parity_repair';
const String _errArgument = 'argument';
const String _errRange = 'range';
const String _errState = 'state';

/// Lazy persistent pool of background isolates for bulk block crypto,
/// verification, Reed-Solomon parity encoding, metadata snapshot sealing,
/// thumbnail file decryption, and streaming file encryption.
///
/// Small payloads and non-Android hosts (including `flutter_test` FakeAsync
/// widget tests) execute inline via [shouldOffload] so tests never stall on
/// isolate ports and small calls skip message-passing overhead.
class CryptoWorker {
  CryptoWorker._({bool forceIsolate = false, int? poolSize})
      : _forceIsolate = forceIsolate,
        _poolSize = poolSize ?? defaultPoolSize,
        _slots = List<_WorkerSlot>.generate(
          poolSize ?? defaultPoolSize,
          _WorkerSlot.new,
          growable: false,
        );

  /// Default worker isolate pool size: processor count clamped to `[2, 4]`.
  static int get defaultPoolSize {
    final cpus = Platform.numberOfProcessors;
    if (cpus < 2) return 2;
    if (cpus > 4) return 4;
    return cpus;
  }

  /// Process-wide lazy persistent crypto worker pool.
  static final CryptoWorker instance = CryptoWorker._();

  /// Creates an isolated worker pool instance for tests. Set [forceIsolate] to
  /// true to exercise the background isolate path regardless of platform or
  /// size.
  factory CryptoWorker.forTesting({
    bool forceIsolate = false,
    int poolSize = 2,
  }) {
    if (poolSize < 1) {
      throw ArgumentError.value(poolSize, 'poolSize', 'must be >= 1');
    }
    return CryptoWorker._(forceIsolate: forceIsolate, poolSize: poolSize);
  }

  final bool _forceIsolate;
  final int _poolSize;
  final List<_WorkerSlot> _slots;

  /// Maximum number of persistent worker isolates managed by this pool.
  int get poolSize => _poolSize;

  /// Number of worker isolate slots currently spawned or spawning.
  int get spawnedWorkerCount {
    var count = 0;
    for (final slot in _slots) {
      if (slot.isActive) count++;
    }
    return count;
  }

  /// Returns true when [byteLength] should be dispatched to the persistent
  /// worker isolate pool instead of running synchronously on the caller
  /// isolate.
  bool shouldOffload(int byteLength) =>
      _forceIsolate ||
      (Platform.isAndroid && byteLength >= _defaultIsolateThresholdBytes);

  /// Encrypts one contiguous part's [plaintext] into concatenated
  /// `nonce(24) || ciphertext || tag(16)` blocks starting at [firstBlockIndex].
  Future<Uint8List> encryptPartBlocks({
    required Uint8List fileKey,
    required int firstBlockIndex,
    required int totalBlocks,
    required int blockSize,
    required Uint8List plaintext,
  }) async {
    if (!shouldOffload(plaintext.length)) {
      return _encryptPartBlocksSync(
        fileKey: fileKey,
        firstBlockIndex: firstBlockIndex,
        totalBlocks: totalBlocks,
        blockSize: blockSize,
        plaintext: plaintext,
      );
    }
    final result = await _call(
      _opEncryptPartBlocks,
      <Object?>[
        TransferableTypedData.fromList(<Uint8List>[fileKey]),
        firstBlockIndex,
        totalBlocks,
        blockSize,
        TransferableTypedData.fromList(<Uint8List>[plaintext]),
      ],
    );
    return (result as TransferableTypedData).materialize().asUint8List();
  }

  /// Decrypts an indexed subset of cipher blocks belonging to a file version.
  /// Returns one plaintext [Uint8List] per entry in [blockIndices], in order.
  Future<List<Uint8List>> decryptRangeBlocks({
    required Uint8List fileKey,
    required int totalBlocks,
    required List<int> blockIndices,
    required List<Uint8List> cipherBlocks,
  }) async {
    if (blockIndices.length != cipherBlocks.length) {
      throw ArgumentError(
        'blockIndices (${blockIndices.length}) and cipherBlocks '
        '(${cipherBlocks.length}) must have the same length',
      );
    }
    if (blockIndices.isEmpty) return const <Uint8List>[];
    var totalBytes = 0;
    for (final block in cipherBlocks) {
      totalBytes += block.length;
    }
    if (!shouldOffload(totalBytes)) {
      return _decryptRangeBlocksSync(
        fileKey: fileKey,
        totalBlocks: totalBlocks,
        blockIndices: blockIndices,
        cipherBlocks: cipherBlocks,
      );
    }
    final transferredBlocks = [
      for (final block in cipherBlocks)
        TransferableTypedData.fromList(<Uint8List>[block]),
    ];
    final result = await _call(
      _opDecryptRangeBlocks,
      <Object?>[
        TransferableTypedData.fromList(<Uint8List>[fileKey]),
        totalBlocks,
        Int64List.fromList(blockIndices),
        transferredBlocks,
      ],
    );
    final items = result as List<Object?>;
    return [
      for (final item in items)
        (item as TransferableTypedData).materialize().asUint8List(),
    ];
  }

  /// Decrypts [blockCount] contiguous cipher blocks starting at
  /// [firstBlockIndex] from [cipherBytes]. Returns one plaintext [Uint8List]
  /// per block in ascending block order.
  Future<List<Uint8List>> decryptContiguousRun({
    required Uint8List fileKey,
    required int firstBlockIndex,
    required int blockCount,
    required int totalBlocks,
    required int blockSize,
    required int fileSize,
    required Uint8List cipherBytes,
  }) async {
    if (blockCount == 0) return const <Uint8List>[];
    if (!shouldOffload(cipherBytes.length)) {
      return _decryptContiguousRunSync(
        fileKey: fileKey,
        firstBlockIndex: firstBlockIndex,
        blockCount: blockCount,
        totalBlocks: totalBlocks,
        blockSize: blockSize,
        fileSize: fileSize,
        cipherBytes: cipherBytes,
      );
    }
    final result = await _call(
      _opDecryptContiguousRun,
      <Object?>[
        TransferableTypedData.fromList(<Uint8List>[fileKey]),
        firstBlockIndex,
        blockCount,
        totalBlocks,
        blockSize,
        fileSize,
        TransferableTypedData.fromList(<Uint8List>[cipherBytes]),
      ],
    );
    final items = result as List<Object?>;
    return [
      for (final item in items)
        (item as TransferableTypedData).materialize().asUint8List(),
    ];
  }

  /// Verifies/decrypts representative (or all) blocks from a full part
  /// ciphertext buffer. Throws [PartVerificationFailure] on geometry mismatch
  /// or authentication failure.
  Future<void> verifyPartCipherBlocks({
    required Uint8List cipherBytes,
    required List<int> fileKey,
    required int blockSize,
    required int totalBlocks,
    required int fileSize,
    required int firstBlock,
    required int blockCount,
    bool allBlocks = false,
    String? label,
  }) async {
    final keyBytes =
        fileKey is Uint8List ? fileKey : Uint8List.fromList(fileKey);
    if (!shouldOffload(cipherBytes.length)) {
      _verifyPartCipherBlocksSync(
        cipherBytes: cipherBytes,
        fileKey: keyBytes,
        blockSize: blockSize,
        totalBlocks: totalBlocks,
        fileSize: fileSize,
        firstBlock: firstBlock,
        blockCount: blockCount,
        allBlocks: allBlocks,
        label: label,
      );
      return;
    }
    await _call(
      _opVerifyPartCipherBlocks,
      <Object?>[
        TransferableTypedData.fromList(<Uint8List>[cipherBytes]),
        TransferableTypedData.fromList(<Uint8List>[keyBytes]),
        blockSize,
        totalBlocks,
        fileSize,
        firstBlock,
        blockCount,
        allBlocks,
        label,
      ],
    );
  }

  /// Encodes one Reed-Solomon parity stripe into [parityCount] parity shards.
  Future<List<Uint8List>> encodeParityStripe({
    required List<Uint8List> shards,
    int parityCount = parityShardCount,
  }) async {
    final totalBytes = shards.isEmpty ? 0 : shards.first.length * shards.length;
    if (!shouldOffload(totalBytes)) {
      return const ReedSolomon().encode(shards, parityCount);
    }
    final transferred = [
      for (final shard in shards)
        TransferableTypedData.fromList(<Uint8List>[shard]),
    ];
    final result = await _call(
      _opEncodeParityStripe,
      <Object?>[transferred, parityCount],
    );
    final items = result as List<Object?>;
    return [
      for (final item in items)
        (item as TransferableTypedData).materialize().asUint8List(),
    ];
  }

  /// Seals a metadata snapshot or op JSON payload with [defaultBlockCipher],
  /// returning `nonce(24) || ciphertext || tag(16)`.
  Future<Uint8List> sealMetadataPayload({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
    required Uint8List plaintext,
  }) async {
    if (!shouldOffload(plaintext.length)) {
      return _sealMetadataPayloadSync(
        key: key,
        nonce: nonce,
        aad: aad,
        plaintext: plaintext,
      );
    }
    final result = await _call(
      _opSealMetadataPayload,
      <Object?>[
        TransferableTypedData.fromList(<Uint8List>[key]),
        TransferableTypedData.fromList(<Uint8List>[nonce]),
        TransferableTypedData.fromList(<Uint8List>[aad]),
        TransferableTypedData.fromList(<Uint8List>[plaintext]),
      ],
    );
    return (result as TransferableTypedData).materialize().asUint8List();
  }

  /// Reads and decrypts a thumbnail file on the worker pool without touching
  /// the caller isolate filesystem.
  ///
  /// Checks [primaryPath] first, falling back to [fallbackPath] when the
  /// primary file does not exist. Returns `null` when missing, truncated, or
  /// authentication fails.
  Future<({List<int> color, Uint8List jpegBytes})?> readAndDecryptThumbnail({
    required String primaryPath,
    String? fallbackPath,
    required Uint8List key,
    required Uint8List aad,
    bool forceOffload = false,
  }) async {
    if (!(forceOffload || _forceIsolate || Platform.isAndroid)) {
      return _readAndDecryptThumbnailSync(
        primaryPath: primaryPath,
        fallbackPath: fallbackPath,
        key: key,
        aad: aad,
      );
    }
    final result = await _call(
      _opReadAndDecryptThumbnail,
      <Object?>[
        primaryPath,
        fallbackPath,
        TransferableTypedData.fromList(<Uint8List>[key]),
        TransferableTypedData.fromList(<Uint8List>[aad]),
      ],
    );
    if (result == null) return null;
    final parts = result as List<Object?>;
    final color = (parts[0] as List<Object?>).cast<int>();
    final jpegBytes =
        (parts[1] as TransferableTypedData).materialize().asUint8List();
    return (color: color, jpegBytes: jpegBytes);
  }

  /// Streams [sourcePath] in [blockSize] chunks, encrypts each block with
  /// [fileKey], writes sequentially to `$destinationPath.tmp`, flushes, closes,
  /// and atomically renames to [destinationPath].
  Future<void> encryptPlaintextFileToCipherFile({
    required String sourcePath,
    required String destinationPath,
    required Uint8List fileKey,
    required int blockSize,
    required int totalBlocks,
    bool forceOffload = false,
  }) async {
    if (!(forceOffload || _forceIsolate || Platform.isAndroid)) {
      _encryptPlaintextFileToCipherFileSync(
        sourcePath: sourcePath,
        destinationPath: destinationPath,
        fileKey: fileKey,
        blockSize: blockSize,
        totalBlocks: totalBlocks,
      );
      return;
    }
    await _call(
      _opEncryptFileToEncryptedFile,
      <Object?>[
        sourcePath,
        destinationPath,
        TransferableTypedData.fromList(<Uint8List>[fileKey]),
        blockSize,
        totalBlocks,
      ],
    );
  }

  /// Tears down all persistent worker isolates and fails any in-flight calls.
  /// Subsequent calls lazily spawn fresh worker isolates.
  Future<void> dispose() async {
    final error = StateError('CryptoWorker disposed');
    for (final slot in _slots) {
      slot.dispose(error);
    }
  }

  _WorkerSlot _selectSlot() {
    for (final slot in _slots) {
      if (slot.isIdleReady) return slot;
    }
    for (final slot in _slots) {
      if (!slot.isActive) return slot;
    }
    var best = _slots.first;
    for (var i = 1; i < _slots.length; i++) {
      final candidate = _slots[i];
      if (candidate.inFlight < best.inFlight ||
          (candidate.inFlight == best.inFlight &&
              candidate.isReady &&
              !best.isReady)) {
        best = candidate;
      }
    }
    return best;
  }

  Future<Object?> _call(int op, List<Object?> payload) {
    final slot = _selectSlot();
    return slot.call(op, payload);
  }
}

class _WorkerSlot {
  _WorkerSlot(this.index);

  final int index;

  Isolate? _isolate;
  SendPort? _sendPort;
  ReceivePort? _responsePort;
  ReceivePort? _errorPort;
  ReceivePort? _exitPort;
  Future<SendPort>? _spawning;
  int _nextId = 1;
  int _generation = 0;
  int _inFlight = 0;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};

  bool get isReady => _sendPort != null;
  bool get isActive => _isolate != null || _spawning != null;
  bool get isIdleReady => _sendPort != null && _inFlight == 0;
  int get inFlight => _inFlight;

  Future<Object?> call(int op, List<Object?> payload) async {
    _inFlight++;
    try {
      final generation = _generation;
      final sendPort = await _ensureStarted(generation);
      if (generation != _generation) {
        throw StateError('CryptoWorker disposed');
      }
      final id = _nextId++;
      final completer = Completer<Object?>();
      _pending[id] = completer;
      try {
        sendPort.send(<Object?>[id, op, ...payload]);
      } on Object catch (error, stackTrace) {
        _pending.remove(id);
        completer.completeError(error, stackTrace);
      }
      return await completer.future;
    } finally {
      _inFlight--;
    }
  }

  void dispose(Object error) {
    _tearDown(error);
  }

  Future<SendPort> _ensureStarted(int generation) {
    final existing = _sendPort;
    if (existing != null && generation == _generation) {
      return Future<SendPort>.value(existing);
    }
    final inflight = _spawning;
    if (inflight != null && generation == _generation) {
      return inflight;
    }
    final future = _spawn(generation);
    _spawning = future;
    return future;
  }

  Future<SendPort> _spawn(int generation) async {
    final handshake = ReceivePort();
    final responsePort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<SendPort>(
        _workerMain,
        handshake.sendPort,
        debugName: 'orbit-crypto-worker-$index',
      );
      if (generation != _generation) {
        isolate.kill(priority: Isolate.immediate);
        handshake.close();
        responsePort.close();
        errorPort.close();
        exitPort.close();
        throw StateError('CryptoWorker disposed');
      }
      isolate.addErrorListener(errorPort.sendPort);
      isolate.addOnExitListener(exitPort.sendPort);
      final workerPort = await handshake.first as SendPort;
      handshake.close();
      if (generation != _generation) {
        isolate.kill(priority: Isolate.immediate);
        responsePort.close();
        errorPort.close();
        exitPort.close();
        throw StateError('CryptoWorker disposed');
      }
      // Register the response port with the worker.
      workerPort.send(responsePort.sendPort);

      _isolate = isolate;
      _sendPort = workerPort;
      _responsePort = responsePort;
      _errorPort = errorPort;
      _exitPort = exitPort;
      _spawning = null;

      responsePort.listen((dynamic message) {
        if (generation != _generation) return;
        _handleResponse(message);
      });
      errorPort.listen((dynamic message) {
        if (generation != _generation) return;
        final detail = message is List && message.isNotEmpty
            ? '${message.first}'
            : '$message';
        _tearDown(StateError('CryptoWorker isolate error: $detail'));
      });
      exitPort.listen((dynamic _) {
        if (generation == _generation && _isolate != null) {
          _tearDown(StateError('CryptoWorker isolate exited unexpectedly'));
        }
      });

      return workerPort;
    } on Object {
      handshake.close();
      responsePort.close();
      errorPort.close();
      exitPort.close();
      isolate?.kill(priority: Isolate.immediate);
      if (generation == _generation) {
        _spawning = null;
      }
      rethrow;
    }
  }

  void _handleResponse(dynamic message) {
    if (message is! List || message.length < 3) return;
    final id = message[0] as int;
    final ok = message[1] as bool;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    if (ok) {
      completer.complete(message[2]);
      return;
    }
    final kind = message[2] as String;
    final text = message.length > 3 ? message[3] as String : '';
    completer.completeError(_decodeWorkerError(kind, text));
  }

  void _tearDown(Object error) {
    _generation++;
    final isolate = _isolate;
    final responsePort = _responsePort;
    final errorPort = _errorPort;
    final exitPort = _exitPort;
    _isolate = null;
    _sendPort = null;
    _responsePort = null;
    _errorPort = null;
    _exitPort = null;
    _spawning = null;

    if (_pending.isNotEmpty) {
      final pending = _pending.values.toList();
      _pending.clear();
      for (final completer in pending) {
        if (!completer.isCompleted) {
          completer.completeError(error);
        }
      }
    }
    responsePort?.close();
    errorPort?.close();
    exitPort?.close();
    isolate?.kill(priority: Isolate.immediate);
  }
}

Object _decodeWorkerError(String kind, String message) {
  switch (kind) {
    case _errPartVerification:
      return PartVerificationFailure(message);
    case _errCrypto:
      return CryptoFailure(message);
    case _errParityRepair:
      return ParityRepairException(message);
    case _errArgument:
      return ArgumentError(message);
    case _errRange:
      return RangeError(message);
    default:
      return StateError(message);
  }
}

List<Object?> _encodeWorkerError(int id, Object error) {
  if (error is PartVerificationFailure) {
    return <Object?>[id, false, _errPartVerification, error.message];
  }
  if (error is CryptoFailure) {
    return <Object?>[id, false, _errCrypto, error.message];
  }
  if (error is ParityRepairException) {
    return <Object?>[id, false, _errParityRepair, error.message];
  }
  if (error is RangeError) {
    return <Object?>[id, false, _errRange, error.toString()];
  }
  if (error is ArgumentError) {
    return <Object?>[id, false, _errArgument, error.toString()];
  }
  return <Object?>[id, false, _errState, error.toString()];
}

void _workerMain(SendPort handshakePort) {
  final commands = ReceivePort();
  handshakePort.send(commands.sendPort);
  SendPort? replyPort;

  commands.listen((dynamic message) {
    if (message is SendPort) {
      replyPort = message;
      return;
    }
    final port = replyPort;
    if (port == null || message is! List || message.length < 2) return;
    final id = message[0] as int;
    final op = message[1] as int;
    try {
      final result = _dispatchWorkerOp(op, message);
      port.send(<Object?>[id, true, result]);
    } on Object catch (error) {
      port.send(_encodeWorkerError(id, error));
    }
  });
}

Object? _dispatchWorkerOp(int op, List<dynamic> message) {
  switch (op) {
    case _opEncryptPartBlocks:
      final key =
          (message[2] as TransferableTypedData).materialize().asUint8List();
      final firstBlockIndex = message[3] as int;
      final totalBlocks = message[4] as int;
      final blockSize = message[5] as int;
      final plaintext =
          (message[6] as TransferableTypedData).materialize().asUint8List();
      final out = _encryptPartBlocksSync(
        fileKey: key,
        firstBlockIndex: firstBlockIndex,
        totalBlocks: totalBlocks,
        blockSize: blockSize,
        plaintext: plaintext,
      );
      return TransferableTypedData.fromList(<Uint8List>[out]);

    case _opDecryptRangeBlocks:
      final key =
          (message[2] as TransferableTypedData).materialize().asUint8List();
      final totalBlocks = message[3] as int;
      final blockIndices = message[4] as Int64List;
      final rawBlocks = message[5] as List<dynamic>;
      final cipherBlocks = [
        for (final item in rawBlocks)
          (item as TransferableTypedData).materialize().asUint8List(),
      ];
      final plains = _decryptRangeBlocksSync(
        fileKey: key,
        totalBlocks: totalBlocks,
        blockIndices: blockIndices,
        cipherBlocks: cipherBlocks,
      );
      return [
        for (final plain in plains)
          TransferableTypedData.fromList(<Uint8List>[plain]),
      ];

    case _opDecryptContiguousRun:
      final key =
          (message[2] as TransferableTypedData).materialize().asUint8List();
      final firstBlockIndex = message[3] as int;
      final blockCount = message[4] as int;
      final totalBlocks = message[5] as int;
      final blockSize = message[6] as int;
      final fileSize = message[7] as int;
      final cipherBytes =
          (message[8] as TransferableTypedData).materialize().asUint8List();
      final plains = _decryptContiguousRunSync(
        fileKey: key,
        firstBlockIndex: firstBlockIndex,
        blockCount: blockCount,
        totalBlocks: totalBlocks,
        blockSize: blockSize,
        fileSize: fileSize,
        cipherBytes: cipherBytes,
      );
      return [
        for (final plain in plains)
          TransferableTypedData.fromList(<Uint8List>[plain]),
      ];

    case _opVerifyPartCipherBlocks:
      final cipherBytes =
          (message[2] as TransferableTypedData).materialize().asUint8List();
      final key =
          (message[3] as TransferableTypedData).materialize().asUint8List();
      final blockSize = message[4] as int;
      final totalBlocks = message[5] as int;
      final fileSize = message[6] as int;
      final firstBlock = message[7] as int;
      final blockCount = message[8] as int;
      final allBlocks = message[9] as bool;
      final label = message[10] as String?;
      _verifyPartCipherBlocksSync(
        cipherBytes: cipherBytes,
        fileKey: key,
        blockSize: blockSize,
        totalBlocks: totalBlocks,
        fileSize: fileSize,
        firstBlock: firstBlock,
        blockCount: blockCount,
        allBlocks: allBlocks,
        label: label,
      );
      return true;

    case _opEncodeParityStripe:
      final rawShards = message[2] as List<dynamic>;
      final parityCount = message[3] as int;
      final shards = [
        for (final item in rawShards)
          (item as TransferableTypedData).materialize().asUint8List(),
      ];
      final parity = const ReedSolomon().encode(shards, parityCount);
      return [
        for (final shard in parity)
          TransferableTypedData.fromList(<Uint8List>[shard]),
      ];

    case _opSealMetadataPayload:
      final key =
          (message[2] as TransferableTypedData).materialize().asUint8List();
      final nonce =
          (message[3] as TransferableTypedData).materialize().asUint8List();
      final aad =
          (message[4] as TransferableTypedData).materialize().asUint8List();
      final plaintext =
          (message[5] as TransferableTypedData).materialize().asUint8List();
      final sealed = _sealMetadataPayloadSync(
        key: key,
        nonce: nonce,
        aad: aad,
        plaintext: plaintext,
      );
      return TransferableTypedData.fromList(<Uint8List>[sealed]);

    case _opReadAndDecryptThumbnail:
      final primaryPath = message[2] as String;
      final fallbackPath = message[3] as String?;
      final key =
          (message[4] as TransferableTypedData).materialize().asUint8List();
      final aad =
          (message[5] as TransferableTypedData).materialize().asUint8List();
      final entry = _readAndDecryptThumbnailSync(
        primaryPath: primaryPath,
        fallbackPath: fallbackPath,
        key: key,
        aad: aad,
      );
      if (entry == null) return null;
      return <Object?>[
        entry.color,
        TransferableTypedData.fromList(<Uint8List>[entry.jpegBytes]),
      ];

    case _opEncryptFileToEncryptedFile:
      final sourcePath = message[2] as String;
      final destinationPath = message[3] as String;
      final fileKey =
          (message[4] as TransferableTypedData).materialize().asUint8List();
      final blockSize = message[5] as int;
      final totalBlocks = message[6] as int;
      _encryptPlaintextFileToCipherFileSync(
        sourcePath: sourcePath,
        destinationPath: destinationPath,
        fileKey: fileKey,
        blockSize: blockSize,
        totalBlocks: totalBlocks,
      );
      return true;

    default:
      throw StateError('unknown crypto worker op: $op');
  }
}

Uint8List _encryptPartBlocksSync({
  required Uint8List fileKey,
  required int firstBlockIndex,
  required int totalBlocks,
  required int blockSize,
  required Uint8List plaintext,
}) {
  if (blockSize <= 0) {
    throw ArgumentError.value(blockSize, 'blockSize');
  }
  if (totalBlocks <= 0) {
    throw ArgumentError.value(totalBlocks, 'totalBlocks');
  }
  if (plaintext.isEmpty) {
    if (firstBlockIndex == 0 && totalBlocks == 1) {
      return encryptBlock(fileKey, 0, 1, Uint8List(0));
    }
    throw ArgumentError(
      'empty plaintext only allowed as the sole final block',
    );
  }
  final blockCount = (plaintext.length + blockSize - 1) ~/ blockSize;
  if (firstBlockIndex < 0 || firstBlockIndex + blockCount > totalBlocks) {
    throw ArgumentError.value(firstBlockIndex, 'firstBlockIndex');
  }
  final out = Uint8List(plaintext.length + blockCount * cipherBlockOverhead);
  var outOffset = 0;
  for (var i = 0; i < blockCount; i++) {
    final plainStart = i * blockSize;
    final plainEnd = plainStart + blockSize > plaintext.length
        ? plaintext.length
        : plainStart + blockSize;
    final encrypted = encryptBlock(
      fileKey,
      firstBlockIndex + i,
      totalBlocks,
      Uint8List.sublistView(plaintext, plainStart, plainEnd),
    );
    out.setRange(outOffset, outOffset + encrypted.length, encrypted);
    outOffset += encrypted.length;
  }
  return out;
}

List<Uint8List> _decryptRangeBlocksSync({
  required Uint8List fileKey,
  required int totalBlocks,
  required List<int> blockIndices,
  required List<Uint8List> cipherBlocks,
}) {
  return [
    for (var i = 0; i < blockIndices.length; i++)
      decryptBlock(fileKey, blockIndices[i], totalBlocks, cipherBlocks[i]),
  ];
}

List<Uint8List> _decryptContiguousRunSync({
  required Uint8List fileKey,
  required int firstBlockIndex,
  required int blockCount,
  required int totalBlocks,
  required int blockSize,
  required int fileSize,
  required Uint8List cipherBytes,
}) {
  if (blockSize <= 0) {
    throw ArgumentError.value(blockSize, 'blockSize');
  }
  if (totalBlocks <= 0) {
    throw ArgumentError.value(totalBlocks, 'totalBlocks');
  }
  if (blockCount < 0) {
    throw ArgumentError.value(blockCount, 'blockCount');
  }
  if (blockCount == 0) return const <Uint8List>[];
  if (firstBlockIndex < 0 || firstBlockIndex + blockCount > totalBlocks) {
    throw RangeError.range(
      firstBlockIndex,
      0,
      totalBlocks - blockCount,
      'firstBlockIndex',
    );
  }
  final plains = <Uint8List>[];
  var offset = 0;
  for (var i = 0; i < blockCount; i++) {
    final blockIndex = firstBlockIndex + i;
    final plainLength = _plainBlockLength(fileSize, blockSize, blockIndex);
    final cipherLength = plainLength + cipherBlockOverhead;
    if (offset + cipherLength > cipherBytes.length) {
      throw CryptoFailure(
        'cipher run truncated at block $blockIndex',
      );
    }
    final cipherSlice = Uint8List.sublistView(
      cipherBytes,
      offset,
      offset + cipherLength,
    );
    offset += cipherLength;
    plains.add(decryptBlock(fileKey, blockIndex, totalBlocks, cipherSlice));
  }
  if (offset != cipherBytes.length) {
    throw const CryptoFailure('cipher run length mismatch');
  }
  return plains;
}

void _verifyPartCipherBlocksSync({
  required Uint8List cipherBytes,
  required Uint8List fileKey,
  required int blockSize,
  required int totalBlocks,
  required int fileSize,
  required int firstBlock,
  required int blockCount,
  required bool allBlocks,
  required String? label,
}) {
  final name = label ?? 'part';
  if (blockCount <= 0 ||
      firstBlock < 0 ||
      firstBlock + blockCount > totalBlocks) {
    throw PartVerificationFailure('$name has invalid block geometry');
  }
  final expectedLength = _partCipherLength(
    size: fileSize,
    blockSize: blockSize,
    firstBlock: firstBlock,
    blockCount: blockCount,
  );
  if (cipherBytes.length != expectedLength) {
    throw PartVerificationFailure(
      '$name has ${cipherBytes.length} bytes, expected $expectedLength',
    );
  }
  final indices = (allBlocks || blockCount <= 2)
      ? [for (var i = 0; i < blockCount; i++) i]
      : <int>[0, blockCount - 1];
  for (final relative in indices) {
    final blockIndex = firstBlock + relative;
    final plainLength = _plainBlockLength(fileSize, blockSize, blockIndex);
    final cipherLength = plainLength + cipherBlockOverhead;
    final offset = relative * (blockSize + cipherBlockOverhead);
    try {
      decryptBlock(
        fileKey,
        blockIndex,
        totalBlocks,
        Uint8List.sublistView(cipherBytes, offset, offset + cipherLength),
      );
    } on Object {
      throw PartVerificationFailure(
        '$name block $relative failed authentication',
      );
    }
  }
}

Uint8List _sealMetadataPayloadSync({
  required Uint8List key,
  required Uint8List nonce,
  required Uint8List aad,
  required Uint8List plaintext,
}) {
  return defaultBlockCipher.seal(
    key: key,
    nonce: nonce,
    aad: aad,
    plaintext: plaintext,
    prefix: nonce,
  );
}

({List<int> color, Uint8List jpegBytes})? _readAndDecryptThumbnailSync({
  required String primaryPath,
  String? fallbackPath,
  required Uint8List key,
  required Uint8List aad,
}) {
  try {
    final primary = File(primaryPath);
    final File file;
    if (primary.existsSync()) {
      file = primary;
    } else if (fallbackPath != null) {
      final fallback = File(fallbackPath);
      if (!fallback.existsSync()) return null;
      file = fallback;
    } else {
      return null;
    }
    final stored = file.readAsBytesSync();
    if (stored.length < _thumbnailMinStoredBytes) return null;
    final plain = defaultBlockCipher.open(
      key: key,
      nonce: Uint8List.sublistView(stored, 0, _thumbnailNonceLength),
      aad: aad,
      ciphertext: Uint8List.sublistView(stored, _thumbnailNonceLength),
    );
    if (plain.length < _thumbnailHeaderBytes) return null;
    return (
      color: plain.sublist(0, _thumbnailHeaderBytes),
      jpegBytes: Uint8List.fromList(plain.sublist(_thumbnailHeaderBytes)),
    );
  } on Object {
    return null;
  }
}

void _encryptPlaintextFileToCipherFileSync({
  required String sourcePath,
  required String destinationPath,
  required Uint8List fileKey,
  required int blockSize,
  required int totalBlocks,
}) {
  if (blockSize <= 0) {
    throw ArgumentError.value(blockSize, 'blockSize', 'must be > 0');
  }
  if (totalBlocks <= 0) {
    throw ArgumentError.value(totalBlocks, 'totalBlocks', 'must be > 0');
  }
  if (fileKey.length != 32) {
    throw ArgumentError.value(fileKey.length, 'fileKey', 'must be 32 bytes');
  }

  final sourceFile = File(sourcePath);
  final tempFile = File('$destinationPath.tmp');
  RandomAccessFile? sourceHandle;
  RandomAccessFile? tempHandle;
  try {
    sourceHandle = sourceFile.openSync(mode: FileMode.read);
    final fileLength = sourceHandle.lengthSync();
    final destinationFile = File(destinationPath);
    if (!destinationFile.parent.existsSync()) {
      destinationFile.parent.createSync(recursive: true);
    }
    tempHandle = tempFile.openSync(mode: FileMode.write);

    if (fileLength == 0) {
      if (totalBlocks != 1) {
        throw ArgumentError.value(
          totalBlocks,
          'totalBlocks',
          'empty source requires totalBlocks == 1',
        );
      }
      tempHandle.writeFromSync(encryptBlock(fileKey, 0, 1, Uint8List(0)));
    } else {
      final expectedBlocks = (fileLength + blockSize - 1) ~/ blockSize;
      if (expectedBlocks != totalBlocks) {
        throw ArgumentError.value(
          totalBlocks,
          'totalBlocks',
          'expected $expectedBlocks for $fileLength byte source',
        );
      }
      final buffer = Uint8List(blockSize);
      var blockIndex = 0;
      while (true) {
        var filled = 0;
        while (filled < blockSize) {
          final read = sourceHandle.readIntoSync(buffer, filled, blockSize);
          if (read == 0) break;
          filled += read;
        }
        if (filled == 0) break;
        if (blockIndex >= totalBlocks) {
          throw StateError(
            'source file grew beyond expected $totalBlocks blocks',
          );
        }
        final plain = filled == blockSize
            ? buffer
            : Uint8List.sublistView(buffer, 0, filled);
        tempHandle.writeFromSync(
          encryptBlock(fileKey, blockIndex, totalBlocks, plain),
        );
        blockIndex++;
      }
      if (blockIndex != totalBlocks) {
        throw StateError(
          'source file shrank: encrypted $blockIndex of $totalBlocks blocks',
        );
      }
    }

    tempHandle.flushSync();
    tempHandle.closeSync();
    tempHandle = null;
    sourceHandle.closeSync();
    sourceHandle = null;
    tempFile.renameSync(destinationPath);
  } on Object {
    if (tempHandle != null) {
      try {
        tempHandle.closeSync();
      } on Object {
        // Best effort before deleting temp file.
      }
    }
    if (sourceHandle != null) {
      try {
        sourceHandle.closeSync();
      } on Object {
        // Best effort before rethrowing.
      }
    }
    try {
      if (tempFile.existsSync()) tempFile.deleteSync();
    } on Object {
      // Best effort cleanup.
    }
    rethrow;
  }
}

int _plainBlockLength(int fileSize, int blockSize, int blockIndex) {
  if (fileSize == 0) return 0;
  final start = blockIndex * blockSize;
  final remaining = fileSize - start;
  if (remaining <= 0) return 0;
  return remaining > blockSize ? blockSize : remaining;
}

int _partCipherLength({
  required int size,
  required int blockSize,
  required int firstBlock,
  required int blockCount,
}) {
  var total = 0;
  for (var block = firstBlock; block < firstBlock + blockCount; block++) {
    total += _plainBlockLength(size, blockSize, block) + cipherBlockOverhead;
  }
  return total;
}
