import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core_crypto/crypto_worker.dart';
import '../core_models/models.dart';
import '../telegram_gateway/gateway.dart';
import 'parity.dart';

/// Builds parity shards while parts are uploaded, so finalizing an import no
/// longer downloads the whole file back from the gateway.
///
/// Completed stripes are encoded and written as soon as their parts arrive.
/// Parts uploaded concurrently can finish out of order; a small reorder
/// buffer holds them until the stripe is contiguous. [finish] downloads only
/// parts that were never captured, such as parts reused from an earlier
/// interrupted upload.
class ParityCollection {
  ParityCollection({
    required Directory root,
    required this.versionId,
    required this.partCount,
    required this.shardSize,
    required this.totalSize,
  })  : _root = root,
        _directory = Directory(p.join(root.path, 'parity', versionId));

  final Directory _root;
  final Directory _directory;
  final String versionId;
  final int partCount;
  final int shardSize;
  final int totalSize;

  final List<String> _paths = [];
  final Map<int, Uint8List> _pending = {};
  final Map<int, _SpilledPart> _spilled = {};
  final Set<Future<void>> _inFlightWrites = <Future<void>>{};
  final Set<int> _captured = <int>{};
  Future<void> _chain = Future<void>.value();
  int _nextPart = 1;
  int _fileIndex = 0;
  bool _closed = false;
  bool _overflowed = false;
  Object? _error;

  bool get _streamed => shardSize > streamedShardThresholdBytes;

  /// Part numbers captured during this upload, not downloaded at finish time.
  Set<int> get capturedPartNumbers => Set<int>.unmodifiable(_captured);

  /// Shards strictly larger than this threshold spill to temp files and encode
  /// in [streamedSliceBytes] horizontal slices to avoid holding a full stripe
  /// in RAM.
  static const int streamedShardThresholdBytes = 4 * 1024 * 1024;

  /// Horizontal slice width used when encoding oversized shards from disk.
  static const int streamedSliceBytes = 1024 * 1024;

  /// Maximum number of out-of-order parts held in memory (or spilled ahead of
  /// [_nextPart]). A slow first part must not let the other worker race ahead
  /// and retain hundreds of parts.
  static const int _maxBufferedParts = 4;

  /// Captures one newly encrypted part. It must stay unmodified by the caller.
  /// Returns a future when a stripe was queued for encoding (or when the part
  /// is being spilled to disk on the streamed path) so the caller can apply
  /// backpressure and release its byte buffer promptly.
  ///
  /// If one part lags more than [_maxBufferedParts] parts behind, capture is
  /// abandoned and buffered bytes/temp files are dropped. [finish] then
  /// downloads the remaining parts once, keeping memory and disk bounded.
  Future<void>? addPart(int partNumber, Uint8List bytes) {
    if (_closed || _overflowed || _error != null) return null;
    if (partNumber < 1 || partNumber > partCount) return null;
    if (bytes.length > shardSize) {
      _error = StateError('part $partNumber exceeds parity shard size');
      return null;
    }
    if (_streamed) {
      return _addPartStreamed(partNumber, bytes);
    }
    if (partNumber > _nextPart + _maxBufferedParts) {
      _overflowed = true;
      _pending.clear();
      _captured.clear();
      return null;
    }
    if (_pending.containsKey(partNumber)) return null;
    _pending[partNumber] = bytes;
    _captured.add(partNumber);
    return _drainReadyStripes();
  }

  Future<void>? _addPartStreamed(int partNumber, Uint8List bytes) {
    if (partNumber > _nextPart + _maxBufferedParts) {
      _overflowed = true;
      final stale = _spilled.values.toList();
      _spilled.clear();
      _captured.clear();
      for (final entry in stale) {
        entry.cancelled = true;
      }
      if (stale.isNotEmpty) {
        _chain = _chain.then((_) async {
          for (final entry in stale) {
            try {
              await entry.write;
            } on Object {
              // Cleanup continues below.
            }
            await _deleteFileQuietly(entry.file);
          }
        });
      }
      return null;
    }
    if (_spilled.containsKey(partNumber)) return null;
    final entry = _SpilledPart(
      file: _tempPartFile(partNumber),
      length: bytes.length,
    );
    entry.write = _writeSpilledPart(entry, bytes);
    _spilled[partNumber] = entry;
    _captured.add(partNumber);
    final queued = _drainReadyStreamedStripes();
    return queued ?? entry.write;
  }

  Future<void> _writeSpilledPart(_SpilledPart entry, Uint8List bytes) {
    late final Future<void> task;
    task = () async {
      try {
        if (_closed || _error != null || entry.cancelled) return;
        await _directory.create(recursive: true);
        if (_closed || _error != null || entry.cancelled) return;
        await entry.file.writeAsBytes(bytes, flush: false);
        if (_closed || _error != null || entry.cancelled) {
          await _deleteFileQuietly(entry.file);
        }
      } on Object catch (error) {
        _error ??= error;
        await _deleteFileQuietly(entry.file);
      } finally {
        _inFlightWrites.remove(task);
      }
    }();
    _inFlightWrites.add(task);
    return task;
  }

  Future<void>? _drainReadyStripes() {
    Future<void>? queued;
    while (!_closed && _nextPart <= partCount) {
      final end = min(_nextPart + parityGroupSize - 1, partCount);
      var complete = true;
      for (var part = _nextPart; part <= end; part++) {
        if (!_pending.containsKey(part)) {
          complete = false;
          break;
        }
      }
      if (!complete) return queued;
      final shards = <Uint8List>[];
      for (var part = _nextPart; part <= end; part++) {
        final bytes = _pending.remove(part)!;
        shards.add(
          bytes.length == shardSize ? bytes : padToShardSize(bytes, shardSize),
        );
      }
      _nextPart = end + 1;
      queued = _enqueueStripe(shards);
    }
    return queued;
  }

  Future<void>? _drainReadyStreamedStripes() {
    Future<void>? queued;
    while (!_closed && _nextPart <= partCount) {
      final end = min(_nextPart + parityGroupSize - 1, partCount);
      var complete = true;
      for (var part = _nextPart; part <= end; part++) {
        if (!_spilled.containsKey(part)) {
          complete = false;
          break;
        }
      }
      if (!complete) return queued;
      final entries = <_SpilledPart>[];
      for (var part = _nextPart; part <= end; part++) {
        entries.add(_spilled.remove(part)!);
      }
      _nextPart = end + 1;
      queued = _enqueueStreamedStripe(entries);
    }
    return queued;
  }

  Future<void> _enqueueStripe(List<Uint8List> shards) {
    _chain = _chain.then((_) async {
      if (_closed || _error != null) return;
      final parity = await _encode(shards);
      if (_closed || _error != null) return;
      await _writeParity(parity);
    }).catchError((Object error) {
      _error ??= error;
    });
    return _chain;
  }

  Future<void> _enqueueStreamedStripe(List<_SpilledPart> entries) {
    _chain = _chain.then((_) async {
      try {
        for (final entry in entries) {
          await entry.write;
        }
        if (_closed || _error != null) return;
        await _encodeStreamedStripe(entries);
      } finally {
        for (final entry in entries) {
          await _deleteFileQuietly(entry.file);
        }
      }
    }).catchError((Object error) {
      _error ??= error;
    });
    return _chain;
  }

  Future<void> _encodeStreamedStripe(List<_SpilledPart> entries) async {
    await _directory.create(recursive: true);
    final startFileIndex = _fileIndex;
    _fileIndex += parityShardCount;
    final relativePaths = [
      for (var pIdx = 0; pIdx < parityShardCount; pIdx++)
        p.join('parity', versionId, 'parity-${startFileIndex + pIdx}.bin'),
    ];
    final inputs = <RandomAccessFile>[];
    final outputs = <RandomAccessFile>[];
    try {
      for (final entry in entries) {
        inputs.add(await entry.file.open(mode: FileMode.read));
      }
      for (final relative in relativePaths) {
        outputs.add(
          await File(p.join(_root.path, relative)).open(
            mode: FileMode.writeOnly,
          ),
        );
      }
      for (var offset = 0; offset < shardSize; offset += streamedSliceBytes) {
        if (_closed || _error != null) return;
        final sliceLength = min(streamedSliceBytes, shardSize - offset);
        final sliceShards = <Uint8List>[];
        for (var i = 0; i < entries.length; i++) {
          final shard = Uint8List(sliceLength);
          final available = entries[i].length - offset;
          if (available > 0) {
            final toRead = min(sliceLength, available);
            await _readExact(inputs[i], shard, toRead);
          }
          sliceShards.add(shard);
        }
        final paritySlices = await _encode(sliceShards);
        if (_closed || _error != null) return;
        for (var pIdx = 0; pIdx < paritySlices.length; pIdx++) {
          await outputs[pIdx].writeFrom(paritySlices[pIdx]);
        }
      }
      for (final output in outputs) {
        await output.flush();
      }
      _paths.addAll(relativePaths);
    } finally {
      for (final input in inputs) {
        await _closeQuietly(input);
      }
      for (final output in outputs) {
        await _closeQuietly(output);
      }
      for (final entry in entries) {
        await _deleteFileQuietly(entry.file);
      }
    }
  }

  Future<void> _readExact(
    RandomAccessFile file,
    Uint8List target,
    int length,
  ) async {
    var filled = 0;
    while (filled < length) {
      final read = await file.readInto(target, filled, length);
      if (read <= 0) {
        throw StateError('spilled parity part ended unexpectedly');
      }
      filled += read;
    }
  }

  Future<List<Uint8List>> _encode(List<Uint8List> shards) {
    return CryptoWorker.instance.encodeParityStripe(
      shards: shards,
      parityCount: parityShardCount,
    );
  }

  Future<void> _writeParity(List<Uint8List> parity) async {
    await _directory.create(recursive: true);
    for (final shard in parity) {
      final relative = p.join('parity', versionId, 'parity-$_fileIndex.bin');
      _fileIndex++;
      await File(p.join(_root.path, relative)).writeAsBytes(shard);
      _paths.add(relative);
    }
  }

  File _tempPartFile(int partNumber) =>
      File(p.join(_directory.path, '.stripe-part-$partNumber.tmp'));

  Future<void> _closeQuietly(RandomAccessFile file) async {
    try {
      await file.close();
    } on Object {
      // Best-effort cleanup.
    }
  }

  Future<void> _deleteFileQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // Best-effort cleanup.
    }
  }

  /// Finishes every remaining stripe, downloading only parts not captured
  /// during the upload. Returns the parity shard paths and geometry.
  Future<({List<String> shardPaths, int shardSize, int totalSize})> finish({
    required TelegramGateway gateway,
    required List<PartRef> sortedParts,
    void Function()? checkStop,
    void Function(int partNumber, Uint8List bytes)? onPartDownloaded,
    File? stagedEncryptedFile,
  }) async {
    await _chain;
    final backgroundError = _error;
    if (backgroundError != null) throw backgroundError;
    if (sortedParts.length != partCount) {
      throw StateError('part count changed during upload');
    }
    checkStop?.call();
    final partOffsets = <int>[];
    var runningOffset = 0;
    for (final ref in sortedParts) {
      partOffsets.add(runningOffset);
      runningOffset += ref.size;
    }
    int? stagedLength;
    if (stagedEncryptedFile != null) {
      try {
        if (await stagedEncryptedFile.exists()) {
          stagedLength = await stagedEncryptedFile.length();
        }
      } on FileSystemException {
        stagedLength = null;
      }
    }
    if (_streamed) {
      await _finishStreamed(
        gateway: gateway,
        sortedParts: sortedParts,
        checkStop: checkStop,
        onPartDownloaded: onPartDownloaded,
        stagedEncryptedFile: stagedEncryptedFile,
        stagedLength: stagedLength,
        partOffsets: partOffsets,
      );
    } else {
      while (_nextPart <= partCount) {
        final end = min(_nextPart + parityGroupSize - 1, partCount);
        final shards = <Uint8List>[];
        for (var part = _nextPart; part <= end; part++) {
          checkStop?.call();
          var bytes = _pending.remove(part);
          if (bytes == null) {
            final ref = sortedParts[part - 1];
            bytes = await _readStagedPartBytes(
              stagedEncryptedFile,
              stagedLength,
              partOffsets[part - 1],
              ref.size,
            );
            if (bytes == null) {
              bytes = await _downloadPartRange(gateway, ref, 0, ref.size);
              if (bytes.length != ref.size) {
                throw StateError('short part read');
              }
            }
            onPartDownloaded?.call(part, bytes);
          }
          shards.add(
            bytes.length == shardSize
                ? bytes
                : padToShardSize(bytes, shardSize),
          );
        }
        _nextPart = end + 1;
        final parity = await _encode(shards);
        await _writeParity(parity);
      }
    }
    _closed = true;
    _pending.clear();
    _spilled.clear();
    return (
      shardPaths: List<String>.unmodifiable(_paths),
      shardSize: shardSize,
      totalSize: totalSize,
    );
  }

  Future<void> _finishStreamed({
    required TelegramGateway gateway,
    required List<PartRef> sortedParts,
    void Function()? checkStop,
    void Function(int partNumber, Uint8List bytes)? onPartDownloaded,
    File? stagedEncryptedFile,
    int? stagedLength,
    required List<int> partOffsets,
  }) async {
    while (_nextPart <= partCount) {
      final end = min(_nextPart + parityGroupSize - 1, partCount);
      final entries = <_SpilledPart>[];
      try {
        for (var part = _nextPart; part <= end; part++) {
          checkStop?.call();
          var entry = _spilled.remove(part);
          if (entry != null) {
            await entry.write;
            final error = _error;
            if (error != null) throw error;
          } else {
            final ref = sortedParts[part - 1];
            if (ref.size > shardSize) {
              throw StateError('part $part exceeds parity shard size');
            }
            final tempFile = _tempPartFile(part);
            entry = _SpilledPart(file: tempFile, length: ref.size);
            final offset = partOffsets[part - 1];
            var loadedLocally = false;
            if (onPartDownloaded != null) {
              final stagedBytes = await _readStagedPartBytes(
                stagedEncryptedFile,
                stagedLength,
                offset,
                ref.size,
              );
              if (stagedBytes != null) {
                onPartDownloaded(part, stagedBytes);
                await _directory.create(recursive: true);
                try {
                  await tempFile.writeAsBytes(stagedBytes, flush: false);
                  loadedLocally = true;
                } on FileSystemException {
                  await _deleteFileQuietly(tempFile);
                }
              }
            } else {
              loadedLocally = await _copyStagedPartToFile(
                stagedEncryptedFile: stagedEncryptedFile,
                stagedLength: stagedLength,
                offset: offset,
                length: ref.size,
                target: tempFile,
                checkStop: checkStop,
              );
            }
            if (!loadedLocally) {
              await _downloadPartToFile(
                gateway: gateway,
                ref: ref,
                partNumber: part,
                file: tempFile,
                checkStop: checkStop,
                onPartDownloaded: onPartDownloaded,
              );
            }
          }
          entries.add(entry);
        }
        _nextPart = end + 1;
        await _encodeStreamedStripe(entries);
      } on Object {
        for (final entry in entries) {
          await _deleteFileQuietly(entry.file);
        }
        rethrow;
      }
    }
  }

  Future<Uint8List?> _readStagedPartBytes(
    File? stagedEncryptedFile,
    int? stagedLength,
    int offset,
    int length,
  ) async {
    if (stagedEncryptedFile == null ||
        stagedLength == null ||
        offset < 0 ||
        length < 0 ||
        stagedLength < offset + length) {
      return null;
    }
    if (length == 0) return Uint8List(0);
    RandomAccessFile? input;
    try {
      input = await stagedEncryptedFile.open(mode: FileMode.read);
      await input.setPosition(offset);
      final out = Uint8List(length);
      var filled = 0;
      while (filled < length) {
        final read = await input.readInto(out, filled, length);
        if (read <= 0) return null;
        filled += read;
      }
      return out;
    } on FileSystemException {
      return null;
    } finally {
      if (input != null) await _closeQuietly(input);
    }
  }

  Future<bool> _copyStagedPartToFile({
    required File? stagedEncryptedFile,
    required int? stagedLength,
    required int offset,
    required int length,
    required File target,
    void Function()? checkStop,
  }) async {
    if (stagedEncryptedFile == null ||
        stagedLength == null ||
        offset < 0 ||
        length < 0 ||
        stagedLength < offset + length) {
      return false;
    }
    await _directory.create(recursive: true);
    RandomAccessFile? input;
    RandomAccessFile? output;
    var completed = false;
    try {
      input = await stagedEncryptedFile.open(mode: FileMode.read);
      await input.setPosition(offset);
      output = await target.open(mode: FileMode.writeOnly);
      var copied = 0;
      while (copied < length) {
        checkStop?.call();
        final chunkLength = min(streamedSliceBytes, length - copied);
        final buffer = Uint8List(chunkLength);
        var filled = 0;
        while (filled < chunkLength) {
          final read = await input.readInto(buffer, filled, chunkLength);
          if (read <= 0) return false;
          filled += read;
        }
        await output.writeFrom(buffer);
        copied += chunkLength;
      }
      await output.flush();
      completed = true;
      return true;
    } on FileSystemException {
      return false;
    } finally {
      if (input != null) await _closeQuietly(input);
      if (output != null) await _closeQuietly(output);
      if (!completed) {
        await _deleteFileQuietly(target);
      }
    }
  }

  Future<Uint8List> _downloadPartRange(
    TelegramGateway gateway,
    PartRef ref,
    int offset,
    int length,
  ) {
    if (gateway is StreamingDownloadGateway) {
      return (gateway as StreamingDownloadGateway).downloadRangeWithOptions(
        ref.remoteFileId,
        offset,
        length,
        options: DownloadRangeOptions(
          chatId: ref.chatId,
          messageId: ref.messageId,
          partSize: ref.size,
        ),
      );
    }
    return gateway.downloadRange(ref.remoteFileId, offset, length);
  }

  Future<void> _downloadPartToFile({
    required TelegramGateway gateway,
    required PartRef ref,
    required int partNumber,
    required File file,
    void Function()? checkStop,
    void Function(int partNumber, Uint8List bytes)? onPartDownloaded,
  }) async {
    await _directory.create(recursive: true);
    if (onPartDownloaded != null) {
      final bytes = await _downloadPartRange(gateway, ref, 0, ref.size);
      if (bytes.length != ref.size) {
        throw StateError('short part read');
      }
      onPartDownloaded(partNumber, bytes);
      try {
        await file.writeAsBytes(bytes, flush: false);
      } on Object {
        await _deleteFileQuietly(file);
        rethrow;
      }
      return;
    }
    final output = await file.open(mode: FileMode.writeOnly);
    var completed = false;
    try {
      var written = 0;
      while (written < ref.size) {
        checkStop?.call();
        final chunkLength = min(streamedSliceBytes, ref.size - written);
        final chunk = await _downloadPartRange(
          gateway,
          ref,
          written,
          chunkLength,
        );
        if (chunk.length != chunkLength) {
          throw StateError('short part read');
        }
        await output.writeFrom(chunk);
        written += chunk.length;
      }
      await output.flush();
      completed = true;
    } finally {
      await _closeQuietly(output);
      if (!completed) {
        await _deleteFileQuietly(file);
      }
    }
  }

  /// Deletes parity shards and temp files written by this attempt. Best effort.
  Future<void> discard() async {
    _closed = true;
    _pending.clear();
    final spilledEntries = _spilled.values.toList();
    _spilled.clear();
    for (final entry in spilledEntries) {
      entry.cancelled = true;
    }
    try {
      await _chain;
    } on Object {
      // The directory delete below still runs.
    }
    final writes = _inFlightWrites.toList();
    if (writes.isNotEmpty) {
      try {
        await Future.wait(writes);
      } on Object {
        // The directory delete below still runs.
      }
    }
    try {
      if (await _directory.exists()) {
        await _directory.delete(recursive: true);
      }
    } on Object {
      // A partial parity folder without a DB row is unreadable and harmless.
    }
  }
}

class _SpilledPart {
  _SpilledPart({required this.file, required this.length});

  final File file;
  final int length;
  Future<void> write = Future<void>.value();
  bool cancelled = false;
}
