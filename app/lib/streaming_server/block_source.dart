import 'dart:math';
import 'dart:typed_data';

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../telegram_gateway/gateway.dart';

/// Reads ciphertext for one file version and decrypts requested plaintext
/// ranges. Only blocks overlapping the request are fetched from the gateway.
abstract interface class BlockSource {
  int get plainSize;

  Future<Uint8List> readCipherBlock(int blockIndex);

  Future<Uint8List> fetchCipherRange(int offset, int length);

  Future<Uint8List> readPlaintextRange(int start, int length);
}

/// [BlockSource] backed by an uploaded version and its gateway parts.
class GatewayBlockSource implements BlockSource {
  GatewayBlockSource({
    required List<PartRef> parts,
    required this.version,
    required List<int> fileKey,
    required TelegramGateway gateway,
  })  : _parts = [...parts]..sort((a, b) => a.offset.compareTo(b.offset)),
        _fileKey = Uint8List.fromList(fileKey),
        _gateway = gateway;

  final FileVersion version;
  final List<PartRef> _parts;
  final Uint8List _fileKey;
  final TelegramGateway _gateway;

  @override
  int get plainSize => version.size;

  int get _cipherSize =>
      version.size + version.totalBlocks * cipherBlockOverhead;

  @override
  Future<Uint8List> readCipherBlock(int blockIndex) {
    if (blockIndex < 0 || blockIndex >= version.totalBlocks) {
      throw RangeError.range(
        blockIndex,
        0,
        version.totalBlocks - 1,
        'blockIndex',
      );
    }
    final offset = blockIndex * (version.blockSize + cipherBlockOverhead);
    return fetchCipherRange(offset, _cipherBlockLength(blockIndex));
  }

  int _cipherBlockLength(int blockIndex) {
    final plainStart = blockIndex * version.blockSize;
    final remaining = version.size - plainStart;
    final plainLength =
        remaining < version.blockSize ? remaining : version.blockSize;
    return plainLength + cipherBlockOverhead;
  }

  @override
  Future<Uint8List> fetchCipherRange(int offset, int length) async {
    _checkCipherRange(offset, length);
    final out = BytesBuilder(copy: false);
    final end = offset + length;
    var cursor = offset;
    for (final part in _parts) {
      if (cursor >= end) break;
      final partEnd = part.offset + part.size;
      if (partEnd <= cursor) continue;
      if (part.offset > cursor) {
        throw GatewayFailure('parts do not cover cipher offset $cursor');
      }
      final take = min(partEnd, end) - cursor;
      final chunk = await _gateway.downloadRange(
        part.remoteFileId,
        cursor - part.offset,
        take,
      );
      if (chunk.length != take) {
        throw GatewayFailure(
          'short cipher read: ${chunk.length} of $take bytes',
        );
      }
      out.add(chunk);
      cursor += take;
    }
    if (cursor < end) {
      throw GatewayFailure('parts do not cover cipher range $offset+$length');
    }
    return out.takeBytes();
  }

  void _checkCipherRange(int offset, int length) {
    if (offset < 0) throw RangeError.value(offset, 'offset');
    if (length < 0) throw RangeError.value(length, 'length');
    if (offset + length > _cipherSize) {
      throw RangeError('cipher range out of bounds');
    }
  }

  @override
  Future<Uint8List> readPlaintextRange(int start, int length) async {
    final fetched = <int, Uint8List>{};
    for (final index in blockIndicesOverlapping(
      start,
      length,
      version.blockSize,
      version.size,
    )) {
      fetched[index] = await readCipherBlock(index);
    }
    return decryptRange(
      getCipherBlock: (index) => fetched[index]!,
      fileKey: _fileKey,
      start: start,
      length: length,
      blockSize: version.blockSize,
      totalPlainSize: version.size,
    );
  }
}
