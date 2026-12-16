import 'dart:collection';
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
///
/// Plaintext blocks are decrypted once and kept in a small LRU so sequential
/// range reads and small seeks never fetch or decrypt the same block again.
/// Missing blocks are fetched as one contiguous ciphertext run per part, so
/// small range reads become one gateway call instead of one per block.
class GatewayBlockSource implements BlockSource {
  GatewayBlockSource({
    required List<PartRef> parts,
    required this.version,
    required List<int> fileKey,
    required TelegramGateway gateway,
    int cacheBlocks = 48,
  })  : _parts = [...parts]..sort((a, b) => a.offset.compareTo(b.offset)),
        _fileKey = Uint8List.fromList(fileKey),
        _gateway = gateway,
        _cacheBlocks = cacheBlocks < 1 ? 1 : cacheBlocks;

  final FileVersion version;
  final List<PartRef> _parts;
  final Uint8List _fileKey;
  final TelegramGateway _gateway;
  final int _cacheBlocks;
  final LinkedHashMap<int, Uint8List> _plaintextCache =
      LinkedHashMap<int, Uint8List>();
  Future<void> _fillTail = Future<void>.value();

  @override
  int get plainSize => version.size;

  int get _cipherSize =>
      version.size + version.totalBlocks * cipherBlockOverhead;

  int get _cipherStride => version.blockSize + cipherBlockOverhead;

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
    final offset = _cipherOffset(blockIndex);
    return fetchCipherRange(offset, _cipherBlockLength(blockIndex));
  }

  int _cipherOffset(int blockIndex) => blockIndex * _cipherStride;

  int _cipherBlockLength(int blockIndex) {
    final plainStart = blockIndex * version.blockSize;
    final remaining = version.size - plainStart;
    final plainLength =
        remaining < version.blockSize ? remaining : version.blockSize;
    return plainLength + cipherBlockOverhead;
  }

  int _findPartIndex(int offset) {
    var low = 0;
    var high = _parts.length - 1;
    var found = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (_parts[mid].offset <= offset) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return found;
  }

  @override
  Future<Uint8List> fetchCipherRange(int offset, int length) async {
    _checkCipherRange(offset, length);
    if (length == 0) return Uint8List(0);
    final chunks = <Uint8List>[];
    final end = offset + length;
    var cursor = offset;
    while (cursor < end) {
      final index = _findPartIndex(cursor);
      if (index < 0) {
        throw GatewayFailure('parts do not cover cipher offset $cursor');
      }
      final part = _parts[index];
      final partEnd = part.offset + part.size;
      if (partEnd <= cursor) {
        throw GatewayFailure('parts do not cover cipher offset $cursor');
      }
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
      chunks.add(chunk);
      cursor += take;
    }
    if (chunks.length == 1) return chunks.single;
    final out = Uint8List(length);
    var at = 0;
    for (final chunk in chunks) {
      out.setRange(at, at + chunk.length, chunk);
      at += chunk.length;
    }
    return out;
  }

  void _checkCipherRange(int offset, int length) {
    if (offset < 0) throw RangeError.value(offset, 'offset');
    if (length < 0) throw RangeError.value(length, 'length');
    if (offset + length > _cipherSize) {
      throw RangeError('cipher range out of bounds');
    }
  }

  void _cachePut(int blockIndex, Uint8List plain) {
    _plaintextCache.remove(blockIndex);
    _plaintextCache[blockIndex] = plain;
    while (_plaintextCache.length > _cacheBlocks) {
      _plaintextCache.remove(_plaintextCache.keys.first);
    }
  }

  Uint8List? _cacheGet(int blockIndex) {
    final value = _plaintextCache.remove(blockIndex);
    if (value == null) return null;
    _plaintextCache[blockIndex] = value;
    return value;
  }

  Future<void> _ensureBlocks(int firstIndex, int lastIndex) {
    final task = _fillTail.then((_) async {
      var index = firstIndex;
      while (index <= lastIndex) {
        if (_plaintextCache.containsKey(index)) {
          index++;
          continue;
        }
        var runEnd = index;
        while (runEnd + 1 <= lastIndex &&
            !_plaintextCache.containsKey(runEnd + 1)) {
          runEnd++;
        }
        await _fetchAndDecryptRun(index, runEnd);
        index = runEnd + 1;
      }
    });
    _fillTail = task.catchError((Object _) {});
    return task;
  }

  Future<void> _fetchAndDecryptRun(int firstIndex, int lastIndex) async {
    final cipherStart = _cipherOffset(firstIndex);
    final cipherEnd = _cipherOffset(lastIndex) + _cipherBlockLength(lastIndex);
    final cipher = await fetchCipherRange(
      cipherStart,
      cipherEnd - cipherStart,
    );
    var offset = 0;
    for (var index = firstIndex; index <= lastIndex; index++) {
      final blockLength = _cipherBlockLength(index);
      final block = Uint8List.sublistView(
        cipher,
        offset,
        offset + blockLength,
      );
      offset += blockLength;
      final plain = decryptBlock(
        _fileKey,
        index,
        version.totalBlocks,
        block,
      );
      _cachePut(index, plain);
      // A 256 KiB block decrypt can take several milliseconds on weak
      // phones. Yield between blocks so playback controls and the frame
      // pipeline keep talking while a range fills.
      if (index != lastIndex) await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  Future<Uint8List> readPlaintextRange(int start, int length) async {
    if (start < 0) throw ArgumentError.value(start, 'start');
    if (length < 0) throw ArgumentError.value(length, 'length');
    if (start > version.size) {
      throw RangeError.range(start, 0, version.size, 'start');
    }
    if (length == 0 || version.size == 0) return Uint8List(0);
    final end = min(start + length, version.size);
    final indices = blockIndicesOverlapping(
      start,
      end - start,
      version.blockSize,
      version.size,
    );
    if (indices.isEmpty) return Uint8List(0);
    final out = Uint8List(end - start);
    // Fill and copy in cache-sized groups so a request larger than the cache
    // (for example a tiny file spanning many small test blocks) never evicts
    // blocks it still needs before copying them out.
    for (var groupStart = 0;
        groupStart < indices.length;
        groupStart += _cacheBlocks) {
      final groupEnd = min(groupStart + _cacheBlocks, indices.length);
      final missing = <int>[];
      final ready = <int, Uint8List>{};
      for (var pos = groupStart; pos < groupEnd; pos++) {
        final index = indices[pos];
        final cached = _cacheGet(index);
        if (cached == null) {
          missing.add(index);
        } else {
          ready[index] = cached;
        }
      }
      if (missing.isNotEmpty) {
        await _ensureBlocks(missing.first, missing.last);
        for (final index in missing) {
          final plain = _cacheGet(index);
          if (plain == null) {
            throw StateError('decrypted block $index missing after fill');
          }
          ready[index] = plain;
        }
      }
      for (var pos = groupStart; pos < groupEnd; pos++) {
        final index = indices[pos];
        final plain = ready[index];
        if (plain == null) {
          throw StateError('decrypted block $index missing after fill');
        }
        final blockStart = index * version.blockSize;
        final from = max(start, blockStart);
        final to = min(end, blockStart + plain.length);
        if (to <= from) continue;
        out.setRange(from - start, to - start, plain, from - blockStart);
      }
    }
    return out;
  }
}

/// [BlockSource] for one bundle member. The member has no cipher stream of
/// its own. A plaintext range maps to the member entry range inside the
/// bundle stream, so only the overlapping bundle blocks are decrypted.
/// Cipher level reads have no member meaning and are rejected.
class BundledBlockSource implements BlockSource {
  BundledBlockSource({
    required List<PartRef> bundleParts,
    required FileVersion bundleVersion,
    required List<int> fileKey,
    required TelegramGateway gateway,
    required BundleEntry entry,
  })  : _bundle = GatewayBlockSource(
          parts: bundleParts,
          version: bundleVersion,
          fileKey: fileKey,
          gateway: gateway,
        ),
        _bundleVersion = bundleVersion,
        _fileKey = Uint8List.fromList(fileKey),
        _entry = entry;

  final GatewayBlockSource _bundle;
  final FileVersion _bundleVersion;
  final Uint8List _fileKey;
  final BundleEntry _entry;

  @override
  int get plainSize => _entry.length;

  @override
  Future<Uint8List> readCipherBlock(int blockIndex) {
    throw UnsupportedError(
      'a bundle member has no cipher block stream of its own',
    );
  }

  @override
  Future<Uint8List> fetchCipherRange(int offset, int length) {
    throw UnsupportedError(
      'a bundle member has no cipher block stream of its own',
    );
  }

  @override
  Future<Uint8List> readPlaintextRange(int start, int length) async {
    if (start < 0 || length < 0) {
      throw ArgumentError('bundle member range must not be negative');
    }
    if (start > _entry.length) {
      throw RangeError.range(start, 0, _entry.length, 'start');
    }
    var effectiveLength = length;
    if (start + effectiveLength > _entry.length) {
      effectiveLength = _entry.length - start;
    }
    final fetched = <int, Uint8List>{};
    for (final index in blockIndicesOverlapping(
      _entry.bundleOffset + start,
      effectiveLength,
      _bundleVersion.blockSize,
      _bundleVersion.size,
    )) {
      fetched[index] = await _bundle.readCipherBlock(index);
    }
    return decryptBundleRange(
      getCipherBlock: (index) => fetched[index]!,
      fileKey: _fileKey,
      entry: _entry,
      start: start,
      length: effectiveLength,
      blockSize: _bundleVersion.blockSize,
      totalPlainSize: _bundleVersion.size,
    );
  }
}
