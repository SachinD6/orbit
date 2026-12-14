import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../core_crypto/block_cipher.dart';
import '../core_crypto/block_crypto.dart' show nonceLength, tagLength;

/// Caption prefix. A caption without it is not an Orbit part header.
const String partHeaderMarker = 'o1:';

/// The only envelope layout this build writes and reads.
const int partHeaderFormatVersion = 1;

/// Produces one 24 byte nonce. Tests inject a fixed sequence.
typedef PartNonceSource = List<int> Function();

/// A marked caption that does not authenticate or validate.
class PartHeaderError implements Exception {
  const PartHeaderError(this.message);

  final String message;

  @override
  String toString() => 'PartHeaderError: $message';
}

/// Compact, encrypted description of one uploaded part.
///
/// The caption holds no file or folder name. A channel scan that decrypts
/// these headers rebuilds the file to parts mapping without a local database.
class PartHeader {
  PartHeader({
    required this.formatVersion,
    required this.vaultId,
    required this.uploadId,
    required this.fileId,
    required this.versionId,
    required this.partNumber,
    required this.partCount,
    required this.blockSize,
    required this.partSize,
    required this.blockCount,
  }) {
    _checkFormatAndIds();
    _checkNumbers();
    _checkVersionId();
  }

  final int formatVersion;

  /// 128-bit identifiers, 32 lowercase hex chars each.
  final String vaultId;
  final String uploadId;
  final String fileId;

  /// Uploads name a version `version-<uploadId>`, so this is a bounded
  /// token of `[A-Za-z0-9_-]`, at most 64 chars, not 32 hex.
  final String versionId;

  /// 1-based within [partCount].
  final int partNumber;
  final int partCount;

  /// Plaintext block size for the file version.
  final int blockSize;

  /// Ciphertext byte length of this part.
  final int partSize;

  /// Whole blocks in this part.
  final int blockCount;

  void _checkFormatAndIds() {
    if (formatVersion != partHeaderFormatVersion) {
      throw ArgumentError.value(formatVersion, 'formatVersion');
    }
    _checkId(vaultId, 'vaultId');
    _checkId(uploadId, 'uploadId');
    _checkId(fileId, 'fileId');
  }

  void _checkNumbers() {
    if (partCount < 1 || partCount > _maxUint32) {
      throw ArgumentError.value(partCount, 'partCount');
    }
    if (partNumber < 1 || partNumber > partCount) {
      throw ArgumentError.value(partNumber, 'partNumber');
    }
    if (blockSize < 1 || blockSize > _maxUint32) {
      throw ArgumentError.value(blockSize, 'blockSize');
    }
    if (partSize < 1 || partSize > _maxInt64) {
      throw ArgumentError.value(partSize, 'partSize');
    }
    if (blockCount < 1 || blockCount > _maxUint32) {
      throw ArgumentError.value(blockCount, 'blockCount');
    }
  }

  void _checkVersionId() {
    if (!_versionIdPattern.hasMatch(versionId)) {
      throw ArgumentError.value(versionId, 'versionId');
    }
  }
}

const int _maxUint32 = 0xFFFFFFFF;
const int _maxInt64 = 0x7FFFFFFFFFFFFFFF;
const int _idBytes = 16;
const int _tailLength = 4 + 4 + 4 + 8 + 4;

/// 1 version byte, three 16 byte ids, one length-prefixed version id,
/// then partNumber, partCount, blockSize u32, partSize u64, blockCount u32.
const int _payloadFixedLength = 1 + 3 * _idBytes + 1 + _tailLength;

const _cipher = DartBlockCipher();
final _random = Random.secure();
final RegExp _idPattern = RegExp(r'^[0-9a-f]{32}$');
final RegExp _versionIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// Fixed domain label plus the layout version, nothing secret.
final Uint8List _headerAad = Uint8List.fromList([
  ...utf8.encode('orbit-part-header'),
  partHeaderFormatVersion,
]);

/// Encrypt [header] into a caption: `o1:` plus unpadded URL-safe base64 of
/// nonce || ciphertext || tag.
String encodePartHeader(
  PartHeader header,
  List<int> metadataKey,
  {PartNonceSource? nonceSource}
) {
  _checkMetadataKey(metadataKey);
  final nonce = (nonceSource ?? _secureNonce)();
  if (nonce.length != nonceLength) {
    throw ArgumentError.value(nonce.length, 'nonce');
  }
  final sealed = _cipher.seal(
    key: metadataKey,
    nonce: nonce,
    aad: _headerAad,
    plaintext: _encodePayload(header),
  );
  final envelope = Uint8List(nonce.length + sealed.length)
    ..setAll(0, nonce)
    ..setAll(nonce.length, sealed);
  return partHeaderMarker + base64Url.encode(envelope).replaceAll('=', '');
}

/// Decode one caption. Returns null when the marker is absent; throws
/// [PartHeaderError] when a marked caption is malformed or unauthentic.
PartHeader? decodePartHeader(String caption, List<int> metadataKey) {
  _checkMetadataKey(metadataKey);
  final trimmed = caption.trim();
  if (!trimmed.startsWith(partHeaderMarker)) return null;
  final envelope = _decodeBase64(trimmed.substring(partHeaderMarker.length));
  if (envelope.length < nonceLength + tagLength + _payloadFixedLength + 1) {
    throw const PartHeaderError('part header is too short');
  }
  final Uint8List payload;
  try {
    payload = _cipher.open(
      key: metadataKey,
      nonce: Uint8List.sublistView(envelope, 0, nonceLength),
      aad: _headerAad,
      ciphertext: Uint8List.sublistView(envelope, nonceLength),
    );
  } catch (_) {
    throw const PartHeaderError('part header authentication failed');
  }
  return _decodePayload(payload);
}

/// Encoded caption length for [header] under [nonce].
int captionLength(PartHeader header, List<int> metadataKey, List<int> nonce) {
  return encodePartHeader(
    header,
    metadataKey,
    nonceSource: () => nonce,
  ).length;
}

List<int> _secureNonce() => Uint8List.fromList(
      [for (var i = 0; i < nonceLength; i++) _random.nextInt(256)],
    );

void _checkId(String value, String name) {
  if (!_idPattern.hasMatch(value)) {
    throw ArgumentError.value(value, name, 'expected 32 lowercase hex chars');
  }
}

void _checkMetadataKey(List<int> key) {
  if (key.length != 32) {
    throw ArgumentError.value(key.length, 'metadataKey');
  }
}

Uint8List _decodeBase64(String body) {
  if (body.isEmpty) {
    throw const PartHeaderError('part header body is empty');
  }
  final padding = (4 - body.length % 4) % 4;
  try {
    return base64Url.decode(body + '=' * padding);
  } on FormatException {
    throw const PartHeaderError('part header is not URL-safe base64');
  }
}

Uint8List _encodePayload(PartHeader header) {
  final versionBytes = ascii.encode(header.versionId);
  final payload = Uint8List(_payloadFixedLength + versionBytes.length);
  final data = ByteData.sublistView(payload);
  var offset = 0;
  data.setUint8(offset++, header.formatVersion);
  payload.setAll(offset, _hexToBytes(header.vaultId));
  offset += _idBytes;
  payload.setAll(offset, _hexToBytes(header.uploadId));
  offset += _idBytes;
  payload.setAll(offset, _hexToBytes(header.fileId));
  offset += _idBytes;
  data.setUint8(offset++, versionBytes.length);
  payload.setAll(offset, versionBytes);
  offset += versionBytes.length;
  data.setUint32(offset, header.partNumber, Endian.big);
  offset += 4;
  data.setUint32(offset, header.partCount, Endian.big);
  offset += 4;
  data.setUint32(offset, header.blockSize, Endian.big);
  offset += 4;
  data.setUint64(offset, header.partSize, Endian.big);
  offset += 8;
  data.setUint32(offset, header.blockCount, Endian.big);
  return payload;
}

PartHeader _decodePayload(Uint8List payload) {
  if (payload.length < _payloadFixedLength + 1) {
    throw const PartHeaderError('part header payload is too short');
  }
  final data = ByteData.sublistView(payload);
  try {
    var offset = 0;
    final formatVersion = data.getUint8(offset++);
    final vaultId = _hexAt(payload, offset);
    offset += _idBytes;
    final uploadId = _hexAt(payload, offset);
    offset += _idBytes;
    final fileId = _hexAt(payload, offset);
    offset += _idBytes;
    final versionLength = data.getUint8(offset++);
    if (offset + versionLength + _tailLength != payload.length) {
      throw const PartHeaderError('part header payload has a bad length');
    }
    final versionId = String.fromCharCodes(
      Uint8List.sublistView(payload, offset, offset + versionLength),
    );
    offset += versionLength;
    final partNumber = data.getUint32(offset, Endian.big);
    offset += 4;
    final partCount = data.getUint32(offset, Endian.big);
    offset += 4;
    final blockSize = data.getUint32(offset, Endian.big);
    offset += 4;
    final partSize = data.getUint64(offset, Endian.big);
    offset += 8;
    final blockCount = data.getUint32(offset, Endian.big);
    return PartHeader(
      formatVersion: formatVersion,
      vaultId: vaultId,
      uploadId: uploadId,
      fileId: fileId,
      versionId: versionId,
      partNumber: partNumber,
      partCount: partCount,
      blockSize: blockSize,
      partSize: partSize,
      blockCount: blockCount,
    );
  } on PartHeaderError {
    rethrow;
  } on Object {
    throw const PartHeaderError('part header fields are invalid');
  }
}

Uint8List _hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _hexAt(Uint8List bytes, int start) {
  final buffer = StringBuffer();
  for (var i = start; i < start + _idBytes; i++) {
    buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}
