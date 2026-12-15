import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../telegram_gateway/gateway.dart';
import 'transfer.dart';

const int _dedupChunkBytes = 64 * 1024;

class TransferPaused implements Exception {
  const TransferPaused();

  @override
  String toString() => 'TransferPaused';
}

class TransferCancelled implements Exception {
  const TransferCancelled();

  @override
  String toString() => 'TransferCancelled';
}

class UploadProgress {
  const UploadProgress({
    required this.partsDone,
    required this.partCount,
    required this.bytesDone,
    required this.bytesTotal,
  });

  final int partsDone;
  final int partCount;
  final int bytesDone;
  final int bytesTotal;
}

/// Upload [file] as encrypted parts without holding the whole file in memory.
///
/// Memory stays bounded to one part: each part reads only its own plaintext
/// blocks through a [RandomAccessFile], encrypts them, and sends them. The
/// dedup hash is computed in one streaming HMAC pass that checks the pause
/// and cancel flags between chunks.
///
/// Resume is idempotent: parts the gateway already lists for [uploadId] are
/// reused and never read or sent again. [onProgress] fires after every part,
/// including reused parts. [shouldCancel] and [shouldPause] are checked before
/// each part and between blocks; they throw [TransferCancelled] and
/// [TransferPaused]. Pass [dedupHash] from a previous attempt to skip the
/// whole-file hash on resume; [onDedupHash] reports the hash once it is known
/// so callers can persist it for the next resume.
/// [versionId] overrides the default `version-<uploadId>` id. Bundle
/// uploads pass `bundle-<uploadId>` so the bundle stream is addressable
/// apart from any member file version.
Future<UploadResult> uploadFileStreaming({
  required File file,
  required int size,
  required List<int> fileKey,
  required List<int> wrappingKey,
  required List<int> dedupSecret,
  required int blockSize,
  required int partBlockCount,
  required String uploadId,
  required String nodeId,
  String? versionId,
  String? dedupHash,
  void Function(String dedupHash)? onDedupHash,
  required TelegramGateway gateway,
  required HybridClock Function() clockFactory,
  void Function(UploadProgress)? onProgress,
  bool Function()? shouldPause,
  bool Function()? shouldCancel,
}) async {
  if (versionId != null && versionId.isEmpty) {
    throw ArgumentError.value(versionId, 'versionId', 'must not be empty');
  }
  _validateRequest(size: size, partBlockCount: partBlockCount);
  _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
  final actualLength = await file.length();
  if (actualLength != size) {
    throw ArgumentError.value(
      size,
      'size',
      'does not match file length $actualLength',
    );
  }
  final totalBlocks = totalBlocksFor(size, blockSize);
  final partCount = (totalBlocks + partBlockCount - 1) ~/ partBlockCount;
  final effectiveVersionId = versionId ?? 'version-$uploadId';
  final bytesTotal = size + totalBlocks * cipherBlockOverhead;
  var dedup = dedupHash;
  if (dedup == null) {
    dedup = await _streamingDedupHash(
      file,
      dedupSecret,
      shouldPause: shouldPause,
      shouldCancel: shouldCancel,
    );
    onDedupHash?.call(dedup);
  }
  _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
  final existing = await gateway.listPartRefs(uploadId);
  _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
  final existingByNumber = {
    for (final ref in existing) ref.partNumber: ref,
  };
  final parts = <PartRef>[];
  final raf = await file.open();
  try {
    await _uploadParts(
      raf: raf,
      fileKey: fileKey,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      size: size,
      totalBlocks: totalBlocks,
      partCount: partCount,
      bytesTotal: bytesTotal,
      versionId: effectiveVersionId,
      uploadId: uploadId,
      gateway: gateway,
      existingByNumber: existingByNumber,
      parts: parts,
      onProgress: onProgress,
      shouldPause: shouldPause,
      shouldCancel: shouldCancel,
    );
  } finally {
    await raf.close();
  }
  final version = FileVersion(
    id: effectiveVersionId,
    nodeId: nodeId,
    size: size,
    blockSize: blockSize,
    partBlockCount: partBlockCount,
    totalBlocks: totalBlocks,
    wrappedFileKey: wrapFileKey(wrappingKey, fileKey),
    dedupHash: dedup,
    createdClock: clockFactory(),
  );
  return UploadResult(version: version, parts: parts);
}

void _checkStop({
  bool Function()? shouldPause,
  bool Function()? shouldCancel,
}) {
  if (shouldCancel?.call() ?? false) throw const TransferCancelled();
  if (shouldPause?.call() ?? false) throw const TransferPaused();
}

void _validateRequest({
  required int size,
  required int partBlockCount,
}) {
  if (size < 0) {
    throw ArgumentError.value(size, 'size', 'must not be negative');
  }
  if (partBlockCount <= 0) {
    throw ArgumentError.value(partBlockCount, 'partBlockCount');
  }
}

Future<void> _uploadParts({
  required RandomAccessFile raf,
  required List<int> fileKey,
  required int blockSize,
  required int partBlockCount,
  required int size,
  required int totalBlocks,
  required int partCount,
  required int bytesTotal,
  required String versionId,
  required String uploadId,
  required TelegramGateway gateway,
  required Map<int, PartRef> existingByNumber,
  required List<PartRef> parts,
  required void Function(UploadProgress)? onProgress,
  required bool Function()? shouldPause,
  required bool Function()? shouldCancel,
}) async {
  var offset = 0;
  for (var partIndex = 0; partIndex < partCount; partIndex++) {
    _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
    final firstBlock = partIndex * partBlockCount;
    final remainingBlocks = totalBlocks - firstBlock;
    final blockCount =
        remainingBlocks < partBlockCount ? remainingBlocks : partBlockCount;
    final partNumber = partIndex + 1;
    final partLength = _partCipherLength(
      size: size,
      blockSize: blockSize,
      firstBlock: firstBlock,
      blockCount: blockCount,
    );
    final existingRef = existingByNumber[partNumber];
    final source = existingRef ??
        await _sendEncryptedPart(
          raf: raf,
          fileKey: fileKey,
          blockSize: blockSize,
          size: size,
          totalBlocks: totalBlocks,
          firstBlock: firstBlock,
          blockCount: blockCount,
          uploadId: uploadId,
          partNumber: partNumber,
          partCount: partCount,
          gateway: gateway,
          shouldPause: shouldPause,
          shouldCancel: shouldCancel,
        );
    parts.add(
      PartRef(
        versionId: versionId,
        partNumber: partNumber,
        chatId: source.chatId,
        messageId: source.messageId,
        remoteFileId: source.remoteFileId,
        remoteUniqueId: source.remoteUniqueId,
        offset: offset,
        size: partLength,
        blockCount: blockCount,
      ),
    );
    offset += partLength;
    onProgress?.call(
      UploadProgress(
        partsDone: partIndex + 1,
        partCount: partCount,
        bytesDone: offset,
        bytesTotal: bytesTotal,
      ),
    );
  }
}

Future<PartRef> _sendEncryptedPart({
  required RandomAccessFile raf,
  required List<int> fileKey,
  required int blockSize,
  required int size,
  required int totalBlocks,
  required int firstBlock,
  required int blockCount,
  required String uploadId,
  required int partNumber,
  required int partCount,
  required TelegramGateway gateway,
  required bool Function()? shouldPause,
  required bool Function()? shouldCancel,
}) async {
  final builder = BytesBuilder(copy: false);
  for (var block = firstBlock; block < firstBlock + blockCount; block++) {
    _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
    final plainLength = _plainBlockLength(size, blockSize, block);
    final Uint8List plain;
    if (plainLength == 0) {
      plain = Uint8List(0);
    } else {
      await raf.setPosition(block * blockSize);
      plain = await raf.read(plainLength);
      if (plain.length != plainLength) {
        throw StateError('file ended before block $block');
      }
    }
    final encrypted = encryptBlock(fileKey, block, totalBlocks, plain);
    _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
    builder.add(encrypted);
  }
  _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
  final partBytes = builder.takeBytes();
  return gateway.sendPart(uploadId, partNumber, partCount, partBytes);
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

int _plainBlockLength(int size, int blockSize, int blockIndex) {
  if (size == 0) return 0;
  final start = blockIndex * blockSize;
  final remaining = size - start;
  return remaining > blockSize ? blockSize : remaining;
}

Future<String> _streamingDedupHash(
  File file,
  List<int> secret, {
  bool Function()? shouldPause,
  bool Function()? shouldCancel,
}) async {
  final hmac = crypto.Hmac(crypto.sha256, secret);
  final sink = _DigestSink();
  final input = hmac.startChunkedConversion(sink);
  final raf = await file.open();
  try {
    final buffer = Uint8List(_dedupChunkBytes);
    var chunks = 0;
    while (true) {
      _checkStop(shouldCancel: shouldCancel, shouldPause: shouldPause);
      final read = await raf.readInto(buffer);
      if (read == 0) break;
      input.add(Uint8List.sublistView(buffer, 0, read));
      chunks++;
      // File reads yield, but a cached read can complete without a frame.
      // Give the event loop a turn at least once per MiB of hashing.
      if (chunks % 16 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
  } finally {
    await raf.close();
  }
  input.close();
  final digest = sink.value;
  if (digest == null) {
    throw StateError('dedup hash was not produced');
  }
  final buffer = StringBuffer();
  for (final byte in digest.bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

class _DigestSink implements Sink<crypto.Digest> {
  crypto.Digest? value;

  @override
  void add(crypto.Digest data) {
    value = data;
  }

  @override
  void close() {}
}
