import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../core_models/models.dart';
import 'block_cipher.dart';

const _cipher = DartXchacha20.poly1305Aead();
final _hmacSha256 = DartHmac.sha256();

const int nonceLength = 24;
const int tagLength = 16;
const int cipherBlockOverhead = nonceLength + tagLength;
const String blockNonceLabel = 'orbit-block-nonce-v1';

Uint8List _u64be(int value) {
  final bytes = Uint8List(8);
  ByteData.view(bytes.buffer).setUint64(0, value, Endian.big);
  return bytes;
}

Uint8List _u32be(int value) {
  final bytes = Uint8List(4);
  ByteData.view(bytes.buffer).setUint32(0, value, Endian.big);
  return bytes;
}

Uint8List _hmac(List<int> secret, List<int> data) {
  final mac = _hmacSha256.calculateMacSync(
    data,
    secretKeyData: SecretKeyData(secret),
    nonce: const <int>[],
  );
  return Uint8List.fromList(mac.bytes);
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// HKDF-SHA256 with zero salt and the label as info, 32 bytes output.
///
/// Synchronous spelling of the package async Hkdf (pure Dart variant):
/// PRK = HMAC(salt=0*32, IKM=masterKey), T(1) = HMAC(PRK, info || 0x01).
/// The crypto test cross-checks this against the async package Hkdf.
Uint8List deriveOrbitKey(List<int> masterKey, String label) {
  final prk = _hmac(List<int>.filled(32, 0), masterKey);
  final expandInput = Uint8List.fromList([...utf8.encode(label), 1]);
  return _hmac(prk, expandInput);
}

/// Wrap a 32 byte file key. Returns nonce || ciphertext || tag (72 bytes).
Uint8List wrapFileKey(List<int> wrappingKey, List<int> fileKey) {
  if (wrappingKey.length != 32) {
    throw ArgumentError.value(wrappingKey.length, 'wrappingKey');
  }
  if (fileKey.length != 32) {
    throw ArgumentError.value(fileKey.length, 'fileKey');
  }
  final box = _cipher.encryptSync(
    fileKey,
    secretKey: SecretKeyData(wrappingKey),
  );
  return box.concatenation();
}

Uint8List unwrapFileKey(List<int> wrappingKey, List<int> wrapped) {
  if (wrappingKey.length != 32) {
    throw ArgumentError.value(wrappingKey.length, 'wrappingKey');
  }
  final List<int> plain;
  try {
    final box = SecretBox.fromConcatenation(
      wrapped,
      nonceLength: nonceLength,
      macLength: tagLength,
    );
    plain = _cipher.decryptSync(
      box,
      secretKey: SecretKeyData(wrappingKey),
    );
  } catch (_) {
    throw const CryptoFailure('unwrapFileKey authentication failed');
  }
  if (plain.length != 32) {
    throw const CryptoFailure('unwrapped key must be 32 bytes');
  }
  return Uint8List.fromList(plain);
}

/// First 24 bytes of HMAC-SHA256(fileKey, label || blockIndex u64 BE).
Uint8List nonceForBlock(List<int> fileKey, int blockIndex) {
  final data = Uint8List.fromList([
    ...utf8.encode(blockNonceLabel),
    ..._u64be(blockIndex),
  ]);
  return Uint8List.sublistView(_hmac(fileKey, data), 0, nonceLength);
}

void _checkBlockGeometry(int blockIndex, int totalBlocks, int plainLength) {
  if (totalBlocks <= 0) {
    throw ArgumentError.value(totalBlocks, 'totalBlocks');
  }
  if (blockIndex < 0 || blockIndex >= totalBlocks) {
    throw ArgumentError.value(blockIndex, 'blockIndex');
  }
  if (plainLength < 0 || plainLength > 0xFFFFFFFF) {
    throw ArgumentError.value(plainLength, 'plainLength');
  }
}

/// AAD layout: 0x01, index u64 BE, total u64 BE, final byte, length u32 BE.
Uint8List aadForBlock(
  int blockIndex,
  int totalBlocks,
  bool isFinal,
  int plainLength,
) {
  _checkBlockGeometry(blockIndex, totalBlocks, plainLength);
  return Uint8List.fromList([
    1,
    ..._u64be(blockIndex),
    ..._u64be(totalBlocks),
    isFinal ? 1 : 0,
    ..._u32be(plainLength),
  ]);
}

int totalBlocksFor(int plainSize, int blockSize) {
  if (blockSize <= 0) {
    throw ArgumentError.value(blockSize, 'blockSize');
  }
  if (plainSize < 0) {
    throw ArgumentError.value(plainSize, 'plainSize');
  }
  if (plainSize == 0) return 1;
  return (plainSize + blockSize - 1) ~/ blockSize;
}

bool _isFinalBlock(int blockIndex, int totalBlocks) =>
    blockIndex == totalBlocks - 1;

/// Encrypt one block. Returns nonce(24) || ciphertext || tag(16).
///
/// Empty plaintext rule: an empty block is allowed only as the final
/// block of an empty file (totalBlocks == 1). Any other empty block is
/// rejected, because a zero length non-final block would let a stream be
/// truncated or extended by dropping blocks without detection.
Uint8List encryptBlock(
  List<int> fileKey,
  int blockIndex,
  int totalBlocks,
  List<int> plaintext, {
  BlockCipher? cipher,
}) {
  _checkBlockGeometry(blockIndex, totalBlocks, plaintext.length);
  final backend = cipher ?? defaultBlockCipher;
  final isFinal = _isFinalBlock(blockIndex, totalBlocks);
  if (plaintext.isEmpty && !(isFinal && totalBlocks == 1)) {
    throw ArgumentError(
      'empty plaintext only allowed as the sole final block',
    );
  }
  final nonce = nonceForBlock(fileKey, blockIndex);
  return backend.seal(
    key: fileKey,
    nonce: nonce,
    aad: aadForBlock(blockIndex, totalBlocks, isFinal, plaintext.length),
    plaintext: plaintext,
    prefix: nonce,
  );
}

/// Decrypt one block produced by [encryptBlock]. Throws [CryptoFailure]
/// on any mismatch of key, nonce, AAD, ciphertext, or tag.
Uint8List decryptBlock(
  List<int> fileKey,
  int blockIndex,
  int totalBlocks,
  List<int> cipherBlock, {
  BlockCipher? cipher,
}) {
  if (totalBlocks <= 0) {
    throw ArgumentError.value(totalBlocks, 'totalBlocks');
  }
  if (blockIndex < 0 || blockIndex >= totalBlocks) {
    throw ArgumentError.value(blockIndex, 'blockIndex');
  }
  if (cipherBlock.length < cipherBlockOverhead) {
    throw const CryptoFailure('cipher block too short');
  }
  final plainLength = cipherBlock.length - cipherBlockOverhead;
  if (plainLength > 0xFFFFFFFF) {
    throw ArgumentError.value(plainLength, 'plainLength');
  }
  if (plainLength == 0 && totalBlocks != 1) {
    throw const CryptoFailure(
      'empty plaintext only allowed as the sole final block',
    );
  }
  final backend = cipher ?? defaultBlockCipher;
  final bytes =
      cipherBlock is Uint8List ? cipherBlock : Uint8List.fromList(cipherBlock);
  final isFinal = _isFinalBlock(blockIndex, totalBlocks);
  final Uint8List plain;
  try {
    plain = backend.open(
      key: fileKey,
      nonce: Uint8List.sublistView(bytes, 0, nonceLength),
      aad: aadForBlock(blockIndex, totalBlocks, isFinal, plainLength),
      ciphertext: Uint8List.sublistView(bytes, nonceLength),
    );
  } catch (_) {
    throw CryptoFailure('block $blockIndex authentication failed');
  }
  if (plain.isEmpty && totalBlocks != 1) {
    throw const CryptoFailure(
      'empty plaintext only allowed as the sole final block',
    );
  }
  return plain;
}

/// Split [bytes] into blocks of at most [blockSize]. Empty input yields
/// one empty block, matching the empty file rule in [encryptBlock].
List<Uint8List> chunkPlaintext(List<int> bytes, int blockSize) {
  if (blockSize <= 0) {
    throw ArgumentError.value(blockSize, 'blockSize');
  }
  if (bytes.isEmpty) return [Uint8List(0)];
  final source = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final blocks = <Uint8List>[];
  for (var start = 0; start < source.length; start += blockSize) {
    final end =
        start + blockSize > source.length ? source.length : start + blockSize;
    blocks.add(Uint8List.sublistView(source, start, end));
  }
  return blocks;
}

/// Group whole blocks into parts of at most [partBlockCount] blocks.
List<List<Uint8List>> splitBlocksIntoParts(
  List<Uint8List> blocks,
  int partBlockCount,
) {
  if (partBlockCount <= 0) {
    throw ArgumentError.value(partBlockCount, 'partBlockCount');
  }
  final parts = <List<Uint8List>>[];
  for (var start = 0; start < blocks.length; start += partBlockCount) {
    final end = start + partBlockCount > blocks.length
        ? blocks.length
        : start + partBlockCount;
    parts.add(blocks.sublist(start, end));
  }
  if (parts.isEmpty) parts.add(const <Uint8List>[]);
  return parts;
}

/// Block indices overlapping [start, start+length) clamped to the file.
/// Empty ranges and empty files overlap no readable block.
List<int> blockIndicesOverlapping(
  int start,
  int length,
  int blockSize,
  int totalPlainSize,
) {
  if (length <= 0 || totalPlainSize == 0) return const <int>[];
  final end = _clampedEnd(start, length, totalPlainSize);
  if (end <= start) return const <int>[];
  final first = start ~/ blockSize;
  final last = (end - 1) ~/ blockSize;
  return [for (var i = first; i <= last; i++) i];
}

int _clampedEnd(int start, int length, int totalPlainSize) {
  final end = start + length;
  return end > totalPlainSize ? totalPlainSize : end;
}

/// Decrypt only the blocks overlapping the requested range.
/// [getCipherBlock] is called once per overlapping block and never for
/// untouched blocks, which the tests prove with a counting callback.
Uint8List decryptRange({
  required Uint8List Function(int blockIndex) getCipherBlock,
  required List<int> fileKey,
  required int start,
  required int length,
  required int blockSize,
  required int totalPlainSize,
}) {
  _checkRangeArgs(start, length, blockSize, totalPlainSize);
  if (length == 0) return Uint8List(0);
  final end = _clampedEnd(start, length, totalPlainSize);
  if (end <= start) return Uint8List(0);
  final totalBlocks = totalBlocksFor(totalPlainSize, blockSize);
  final out = BytesBuilder(copy: false);
  for (final index in blockIndicesOverlapping(
    start,
    length,
    blockSize,
    totalPlainSize,
  )) {
    final plain = decryptBlock(
      fileKey,
      index,
      totalBlocks,
      getCipherBlock(index),
    );
    out.add(_sliceOfBlock(plain, index, blockSize, start, end));
  }
  return out.takeBytes();
}

void _checkRangeArgs(
  int start,
  int length,
  int blockSize,
  int totalPlainSize,
) {
  if (start < 0) throw ArgumentError.value(start, 'start');
  if (length < 0) throw ArgumentError.value(length, 'length');
  if (blockSize <= 0) throw ArgumentError.value(blockSize, 'blockSize');
  if (totalPlainSize < 0) {
    throw ArgumentError.value(totalPlainSize, 'totalPlainSize');
  }
  if (start > totalPlainSize) {
    throw RangeError.range(start, 0, totalPlainSize, 'start');
  }
}

Uint8List _sliceOfBlock(
  Uint8List plain,
  int blockIndex,
  int blockSize,
  int start,
  int end,
) {
  final blockStart = blockIndex * blockSize;
  final from = start > blockStart ? start - blockStart : 0;
  var to = end - blockStart;
  if (to > plain.length) to = plain.length;
  if (to < from) to = from;
  return Uint8List.sublistView(plain, from, to);
}

class PackedBundle {
  const PackedBundle({required this.bytes, required this.entries});

  final Uint8List bytes;
  final List<BundleEntry> entries;
}

class BundleInput {
  const BundleInput({required this.versionId, required this.bytes});

  final String versionId;
  final Uint8List bytes;
}

/// FileVersion id of the bundle stream holding [uploadId]'s parts. Member
/// versions keep their own ids and point into this stream by bundle offset.
String bundleVersionIdFor(String uploadId) => 'bundle-$uploadId';

/// Concatenate small file plaintexts in the order given. The result is the
/// bundle plaintext stream. It is encrypted with the normal block scheme
/// under one fresh bundle file key, so a member range reads back through
/// [decryptBundleRange] decrypting only the overlapping bundle blocks.
PackedBundle packBundle(List<BundleInput> files) {
  final builder = BytesBuilder(copy: false);
  final entries = <BundleEntry>[];
  var offset = 0;
  for (final file in files) {
    entries.add(
      BundleEntry(
        versionId: file.versionId,
        bundleOffset: offset,
        length: file.bytes.length,
      ),
    );
    builder.add(file.bytes);
    offset += file.bytes.length;
  }
  return PackedBundle(bytes: builder.takeBytes(), entries: entries);
}

/// Read [length] bytes at [start] inside one bundle entry.
Uint8List unpackBundleRange(
  Uint8List bundleBytes,
  BundleEntry entry,
  int start,
  int length,
) {
  if (start < 0 || length < 0 || start > entry.length) {
    throw RangeError('bundle range out of bounds');
  }
  var end = start + length;
  if (end > entry.length) end = entry.length;
  final from = entry.bundleOffset + start;
  return Uint8List.sublistView(bundleBytes, from, entry.bundleOffset + end);
}

/// Decrypt [length] bytes at [start] inside one bundle [entry]. Only the
/// bundle blocks overlapping the entry range are fetched through
/// [getCipherBlock]. The length clamps to the entry end, matching
/// [decryptRange] clamping at the bundle end.
Uint8List decryptBundleRange({
  required Uint8List Function(int blockIndex) getCipherBlock,
  required List<int> fileKey,
  required BundleEntry entry,
  required int start,
  required int length,
  required int blockSize,
  required int totalPlainSize,
}) {
  if (start < 0 || length < 0) {
    throw ArgumentError('bundle range must not be negative');
  }
  if (start > entry.length) {
    throw RangeError.range(start, 0, entry.length, 'start');
  }
  var end = start + length;
  if (end > entry.length) end = entry.length;
  return decryptRange(
    getCipherBlock: getCipherBlock,
    fileKey: fileKey,
    start: entry.bundleOffset + start,
    length: end - start,
    blockSize: blockSize,
    totalPlainSize: totalPlainSize,
  );
}

/// Read a slice of the whole bundle, possibly crossing entry boundaries.
Uint8List bundleRange(Uint8List bundleBytes, int start, int length) {
  if (start < 0 || length < 0 || start > bundleBytes.length) {
    throw RangeError('bundle range out of bounds');
  }
  var end = start + length;
  if (end > bundleBytes.length) end = bundleBytes.length;
  return Uint8List.sublistView(bundleBytes, start, end);
}

/// HMAC-SHA256 hex of the plaintext under the dedup secret.
String dedupHash(List<int> dedupSecret, List<int> plaintextBytes) {
  return _hex(_hmac(dedupSecret, plaintextBytes));
}

/// SHA256 hex helper, kept for callers that need a plain hash.
String sha256Hex(List<int> bytes) {
  final hash = const DartSha256().hashSync(bytes);
  return _hex(hash.bytes);
}
