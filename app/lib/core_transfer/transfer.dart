import 'dart:typed_data';

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../telegram_gateway/gateway.dart';

class UploadResult {
  const UploadResult({required this.version, required this.parts});

  final FileVersion version;
  final List<PartRef> parts;
}

/// Upload plaintext through [gateway] as encrypted blocks grouped in parts.
///
/// Idempotent resume: parts the gateway already lists for [uploadId] are
/// skipped, never resent. Encryption is deterministic for a given
/// [fileKey], so a retry with the same arguments reproduces the same
/// ciphertext for the parts it still has to send. A mid-upload failure
/// propagates and already sent parts stay in storage.
///
/// [fileKey] is the per-file key. [wrappingKey] and [dedupSecret] come
/// from the master key through deriveOrbitKey with the filewrap and
/// dedup labels. The wrapping key must never derive from the file key.
/// The dedup secret must stay constant across the vault or equal
/// content under different file keys will never match.
Future<UploadResult> uploadFile({
  required List<int> plaintext,
  required List<int> fileKey,
  required List<int> wrappingKey,
  required List<int> dedupSecret,
  required int blockSize,
  required int partBlockCount,
  required String uploadId,
  required String nodeId,
  required TelegramGateway gateway,
  required HybridClock Function() clockFactory,
}) async {
  final plainTextBytes = Uint8List.fromList(plaintext);
  final plainBlocks = chunkPlaintext(plainTextBytes, blockSize);
  final totalBlocks = plainBlocks.length;
  final cipherBlocks = [
    for (var i = 0; i < totalBlocks; i++)
      encryptBlock(fileKey, i, totalBlocks, plainBlocks[i]),
  ];
  final version = _buildVersion(
    uploadId: uploadId,
    nodeId: nodeId,
    plainTextBytes: plainTextBytes,
    fileKey: fileKey,
    blockSize: blockSize,
    partBlockCount: partBlockCount,
    totalBlocks: totalBlocks,
    dedupSecret: dedupSecret,
    wrappingKey: wrappingKey,
    clockFactory: clockFactory,
  );
  final parts = await _sendParts(
    gateway: gateway,
    uploadId: uploadId,
    versionId: version.id,
    cipherBlocks: cipherBlocks,
    partBlockCount: partBlockCount,
  );
  return UploadResult(version: version, parts: parts);
}

FileVersion _buildVersion({
  required String uploadId,
  required String nodeId,
  required Uint8List plainTextBytes,
  required List<int> fileKey,
  required int blockSize,
  required int partBlockCount,
  required int totalBlocks,
  required List<int> dedupSecret,
  required List<int> wrappingKey,
  required HybridClock Function() clockFactory,
}) {
  return FileVersion(
    id: 'version-$uploadId',
    nodeId: nodeId,
    size: plainTextBytes.length,
    blockSize: blockSize,
    partBlockCount: partBlockCount,
    totalBlocks: totalBlocks,
    wrappedFileKey: wrapFileKey(wrappingKey, fileKey),
    dedupHash: dedupHash(dedupSecret, plainTextBytes),
    createdClock: clockFactory(),
  );
}

Future<List<PartRef>> _sendParts({
  required TelegramGateway gateway,
  required String uploadId,
  required String versionId,
  required List<Uint8List> cipherBlocks,
  required int partBlockCount,
}) async {
  final grouped = splitBlocksIntoParts(cipherBlocks, partBlockCount);
  final existing = await gateway.listPartRefs(uploadId);
  final existingByNumber = {for (final r in existing) r.partNumber: r};
  final refs = <PartRef>[];
  var offset = 0;
  for (var i = 0; i < grouped.length; i++) {
    final partBytes = _concat(grouped[i]);
    final ref = await _sendOrReusePart(
      gateway: gateway,
      uploadId: uploadId,
      partIndex: i,
      partCount: grouped.length,
      partBytes: partBytes,
      versionId: versionId,
      offset: offset,
      blockCount: grouped[i].length,
      existing: existingByNumber[i + 1],
    );
    refs.add(ref);
    offset += partBytes.length;
  }
  return refs;
}

Future<PartRef> _sendOrReusePart({
  required TelegramGateway gateway,
  required String uploadId,
  required int partIndex,
  required int partCount,
  required Uint8List partBytes,
  required String versionId,
  required int offset,
  required int blockCount,
  required PartRef? existing,
}) async {
  final partNumber = partIndex + 1;
  final sent = existing ??
      await gateway.sendPart(uploadId, partNumber, partCount, partBytes);
  return PartRef(
    versionId: versionId,
    partNumber: partNumber,
    chatId: sent.chatId,
    messageId: sent.messageId,
    remoteFileId: sent.remoteFileId,
    remoteUniqueId: sent.remoteUniqueId,
    offset: offset,
    size: partBytes.length,
    blockCount: blockCount,
  );
}

Uint8List _concat(List<Uint8List> chunks) {
  final builder = BytesBuilder(copy: false);
  for (final chunk in chunks) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

/// Download and decrypt a plaintext range from stored parts.
/// Only cipher blocks overlapping the range are fetched from the gateway.
Future<Uint8List> downloadRangeFromParts({
  required List<PartRef> parts,
  required FileVersion version,
  required List<int> fileKey,
  required TelegramGateway gateway,
  required int start,
  required int length,
}) async {
  final needed = blockIndicesOverlapping(
    start,
    length,
    version.blockSize,
    version.size,
  );
  final fetched = <int, Uint8List>{};
  for (final index in needed) {
    fetched[index] = await _fetchCipherBlock(
      parts: parts,
      version: version,
      gateway: gateway,
      blockIndex: index,
    );
  }
  return decryptRange(
    getCipherBlock: (i) => fetched[i]!,
    fileKey: fileKey,
    start: start,
    length: length,
    blockSize: version.blockSize,
    totalPlainSize: version.size,
  );
}

/// Reassemble the whole file byte exact from its parts.
Future<Uint8List> reassemble({
  required List<PartRef> parts,
  required FileVersion version,
  required List<int> fileKey,
  required TelegramGateway gateway,
}) {
  return downloadRangeFromParts(
    parts: parts,
    version: version,
    fileKey: fileKey,
    gateway: gateway,
    start: 0,
    length: version.size,
  );
}

Future<Uint8List> _fetchCipherBlock({
  required List<PartRef> parts,
  required FileVersion version,
  required TelegramGateway gateway,
  required int blockIndex,
}) async {
  final cipherOffset = blockIndex * (version.blockSize + cipherBlockOverhead);
  final cipherLength = _cipherBlockLength(version, blockIndex);
  final part = _partContaining(parts, cipherOffset);
  final intraOffset = cipherOffset - part.offset;
  return gateway.downloadRange(part.remoteFileId, intraOffset, cipherLength);
}

int _cipherBlockLength(FileVersion version, int blockIndex) {
  final plain = _plainBlockLength(version, blockIndex);
  return plain + cipherBlockOverhead;
}

int _plainBlockLength(FileVersion version, int blockIndex) {
  if (version.size == 0) return 0;
  final start = blockIndex * version.blockSize;
  final end = start + version.blockSize;
  return end > version.size ? version.size - start : version.blockSize;
}

PartRef _partContaining(List<PartRef> parts, int cipherOffset) {
  for (final part in parts) {
    if (cipherOffset >= part.offset &&
        cipherOffset < part.offset + part.size) {
      return part;
    }
  }
  throw GatewayFailure('no part contains cipher offset $cipherOffset');
}
