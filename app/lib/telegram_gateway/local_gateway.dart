import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import 'gateway.dart';

const String localChatId = 'local';
const int _indexFormat = 1;
const String _indexFileName = 'index.json';

/// On-disk stand-in for Telegram. Every byte it stores arrived through
/// [sendPart] as ciphertext; the plaintext never reaches this class.
///
/// Layout under [open]'s root:
/// * `gateway/parts/<remoteFileId>.part`
/// * `gateway/index.json`
///
/// File operations stay synchronous on host tests and use async I/O on Android
/// so part writes and index updates do not block the UI isolate.
class LocalGateway implements TelegramGateway, PartDeletionGateway {
  LocalGateway._(this._gatewayDirectory, this._partsDirectory);

  final Directory _gatewayDirectory;
  final Directory _partsDirectory;
  final Random _random = Random.secure();

  final Map<String, Map<int, PartRef>> _uploads = {};
  int _nextMessageId = 1;
  Future<void> _indexWriteChain = Future<void>.value();

  static Future<LocalGateway> open(Directory root) async {
    final gateway = Directory(p.join(root.path, 'gateway'));
    final parts = Directory(p.join(gateway.path, 'parts'));
    gateway.createSync(recursive: true);
    parts.createSync(recursive: true);
    final instance = LocalGateway._(gateway, parts);
    instance._loadIndex();
    return instance;
  }

  File get _indexFile => File(p.join(_gatewayDirectory.path, _indexFileName));

  @override
  Future<String> createVaultChannel() async => localChatId;

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    if (Platform.isAndroid) {
      return _sendPartAndroid(uploadId, partNumber, bytes);
    }
    final existing = _uploads[uploadId]?[partNumber];
    if (existing != null) return existing;

    final messageId = _nextMessageId;
    final remoteFileId = _randomHex(16);
    final ref = PartRef(
      versionId: '',
      partNumber: partNumber,
      chatId: localChatId,
      messageId: messageId,
      remoteFileId: remoteFileId,
      remoteUniqueId: 'local-$remoteFileId',
      offset: 0,
      size: bytes.length,
      blockCount: 0,
    );
    final partFile = File(p.join(_partsDirectory.path, '$remoteFileId.part'));
    final partTemp = File('${partFile.path}.tmp');
    _writeTempPart(partTemp, bytes);
    try {
      partTemp.renameSync(partFile.path);
    } on FileSystemException catch (error) {
      _deleteQuietly(partTemp);
      throw GatewayFailure('local part rename failed: ${error.message}');
    }

    _uploads.putIfAbsent(uploadId, () => {})[partNumber] = ref;
    _nextMessageId = messageId + 1;
    try {
      _writeIndex();
    } on Object {
      _uploads[uploadId]!.remove(partNumber);
      if (_uploads[uploadId]!.isEmpty) _uploads.remove(uploadId);
      _nextMessageId = messageId;
      _deleteQuietly(partFile);
      throw GatewayFailure('local index write failed for upload $uploadId');
    }
    return ref;
  }

  Future<PartRef> _sendPartAndroid(
    String uploadId,
    int partNumber,
    List<int> bytes,
  ) async {
    final existing = _uploads[uploadId]?[partNumber];
    if (existing != null) return existing;

    final messageId = _nextMessageId;
    _nextMessageId = messageId + 1;
    final remoteFileId = _randomHex(16);
    final ref = PartRef(
      versionId: '',
      partNumber: partNumber,
      chatId: localChatId,
      messageId: messageId,
      remoteFileId: remoteFileId,
      remoteUniqueId: 'local-$remoteFileId',
      offset: 0,
      size: bytes.length,
      blockCount: 0,
    );
    final partFile = File(p.join(_partsDirectory.path, '$remoteFileId.part'));
    final partTemp = File('${partFile.path}.tmp');
    await _writeTempPartAsync(partTemp, bytes);
    try {
      await partTemp.rename(partFile.path);
    } on FileSystemException catch (error) {
      await _deleteQuietlyAsync(partTemp);
      throw GatewayFailure('local part rename failed: ${error.message}');
    }

    _uploads.putIfAbsent(uploadId, () => {})[partNumber] = ref;
    try {
      await _writeIndexAsync();
    } on Object {
      _uploads[uploadId]?.remove(partNumber);
      if (_uploads[uploadId]?.isEmpty ?? false) _uploads.remove(uploadId);
      await _deleteQuietlyAsync(partFile);
      try {
        await _writeIndexAsync();
      } on Object {
        // Keep the original failure; the next write retries from memory.
      }
      throw GatewayFailure('local index write failed for upload $uploadId');
    }
    return ref;
  }

  void _writeTempPart(File temp, List<int> bytes) {
    try {
      temp.writeAsBytesSync(bytes, flush: true);
    } on FileSystemException catch (error) {
      _deleteQuietly(temp);
      throw GatewayFailure('local part write failed: ${error.message}');
    }
  }

  Future<void> _writeTempPartAsync(File temp, List<int> bytes) async {
    try {
      await temp.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (error) {
      await _deleteQuietlyAsync(temp);
      throw GatewayFailure('local part write failed: ${error.message}');
    }
  }

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) async {
    if (offset < 0 || limit < 0) {
      throw GatewayFailure('negative range $offset/$limit');
    }
    _checkRemoteId(remoteFileId);
    final file = File(p.join(_partsDirectory.path, '$remoteFileId.part'));
    if (Platform.isAndroid) {
      if (!await file.exists()) {
        throw GatewayFailure('unknown local part $remoteFileId');
      }
      final length = await file.length();
      if (offset > length || offset + limit > length) {
        throw GatewayFailure(
          'short read on $remoteFileId: wanted $offset+$limit of $length',
        );
      }
      if (limit == 0) return Uint8List(0);
      final raf = await file.open();
      try {
        await raf.setPosition(offset);
        final bytes = await raf.read(limit);
        if (bytes.length != limit) {
          throw GatewayFailure(
            'short read on $remoteFileId: got ${bytes.length} of $limit',
          );
        }
        return bytes;
      } finally {
        await raf.close();
      }
    }
    if (!file.existsSync()) {
      throw GatewayFailure('unknown local part $remoteFileId');
    }
    final length = file.lengthSync();
    if (offset > length || offset + limit > length) {
      throw GatewayFailure(
        'short read on $remoteFileId: wanted $offset+$limit of $length',
      );
    }
    if (limit == 0) return Uint8List(0);
    final raf = file.openSync();
    try {
      raf.setPositionSync(offset);
      final bytes = raf.readSync(limit);
      if (bytes.length != limit) {
        throw GatewayFailure(
          'short read on $remoteFileId: got ${bytes.length} of $limit',
        );
      }
      return bytes;
    } finally {
      raf.closeSync();
    }
  }

  @override
  Future<int> captionLengthMax() async => 1024;

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) async {
    final parts = _uploads[uploadId];
    if (parts == null) return const <PartRef>[];
    return parts.values.toList()
      ..sort((a, b) => a.partNumber.compareTo(b.partNumber));
  }

  @override
  Future<void> deletePartRefs(Iterable<PartRef> refs) =>
      deleteStoredParts(refs.map((ref) => ref.remoteFileId));

  /// Removes stored ciphertext for the given remote file ids and drops their
  /// index entries. Used by vault purge once references are checked.
  Future<void> deleteStoredParts(Iterable<String> remoteFileIds) async {
    final ids = remoteFileIds.toSet();
    if (ids.isEmpty) return;
    for (final id in ids) {
      _checkRemoteId(id);
    }
    var indexChanged = false;
    for (final upload in _uploads.values) {
      final before = upload.length;
      upload.removeWhere((_, ref) => ids.contains(ref.remoteFileId));
      indexChanged |= upload.length != before;
    }
    if (indexChanged) {
      _uploads.removeWhere((_, upload) => upload.isEmpty);
      if (Platform.isAndroid) {
        await _writeIndexAsync();
      } else {
        _writeIndex();
      }
    }
    for (final id in ids) {
      final partFile = File(p.join(_partsDirectory.path, '$id.part'));
      if (Platform.isAndroid) {
        await _deleteQuietlyAsync(partFile);
      } else {
        _deleteQuietly(partFile);
      }
    }
  }

  void _loadIndex() {
    final file = _indexFile;
    if (!file.existsSync()) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } on FormatException {
      throw const GatewayFailure('local gateway index is not valid JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const GatewayFailure('local gateway index is not an object');
    }
    if (decoded['format'] != _indexFormat) {
      throw const GatewayFailure('unsupported local gateway index format');
    }
    final nextMessageId = decoded['nextMessageId'];
    final uploads = decoded['uploads'];
    if (nextMessageId is! int || uploads is! Map<String, dynamic>) {
      throw const GatewayFailure('local gateway index is malformed');
    }
    _nextMessageId = nextMessageId;
    for (final upload in uploads.entries) {
      final parts = upload.value;
      if (parts is! Map<String, dynamic>) {
        throw const GatewayFailure('local gateway index parts are malformed');
      }
      final parsed = <int, PartRef>{};
      for (final part in parts.entries) {
        final value = part.value;
        if (value is! Map<String, dynamic>) {
          throw const GatewayFailure('local gateway index part is malformed');
        }
        final ref = _partFromJson(value);
        parsed[ref.partNumber] = ref;
      }
      _uploads[upload.key] = parsed;
    }
  }

  PartRef _partFromJson(Map<String, dynamic> json) => PartRef(
        versionId: _string(json, 'versionId'),
        partNumber: _int(json, 'partNumber'),
        chatId: _string(json, 'chatId'),
        messageId: _int(json, 'messageId'),
        remoteFileId: _string(json, 'remoteFileId'),
        remoteUniqueId: _string(json, 'remoteUniqueId'),
        offset: _int(json, 'offset'),
        size: _int(json, 'size'),
        blockCount: _int(json, 'blockCount'),
      );

  String _string(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String) return value;
    throw GatewayFailure('local gateway index "$key" is not a string');
  }

  int _int(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is int) return value;
    throw GatewayFailure('local gateway index "$key" is not an int');
  }

  void _writeIndex() {
    final temp = File('${_indexFile.path}.tmp');
    try {
      temp.writeAsStringSync(jsonEncode(_indexJson()), flush: true);
      temp.renameSync(_indexFile.path);
    } on FileSystemException catch (error) {
      _deleteQuietly(temp);
      throw GatewayFailure('local index write failed: ${error.message}');
    }
  }

  Future<void> _writeIndexAsync() {
    final write = _indexWriteChain.then((_) => _writeIndexFileAsync());
    _indexWriteChain = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Future<void> _writeIndexFileAsync() async {
    final temp = File('${_indexFile.path}.tmp');
    try {
      await temp.writeAsString(jsonEncode(_indexJson()), flush: true);
      await temp.rename(_indexFile.path);
    } on FileSystemException catch (error) {
      await _deleteQuietlyAsync(temp);
      throw GatewayFailure('local index write failed: ${error.message}');
    }
  }

  Map<String, Object?> _indexJson() => {
        'format': _indexFormat,
        'nextMessageId': _nextMessageId,
        'uploads': {
          for (final upload in _uploads.entries)
            upload.key: {
              for (final part in upload.value.entries)
                '${part.key}': _partJson(part.value),
            },
        },
      };

  Map<String, Object?> _partJson(PartRef ref) => {
        'versionId': ref.versionId,
        'partNumber': ref.partNumber,
        'chatId': ref.chatId,
        'messageId': ref.messageId,
        'remoteFileId': ref.remoteFileId,
        'remoteUniqueId': ref.remoteUniqueId,
        'offset': ref.offset,
        'size': ref.size,
        'blockCount': ref.blockCount,
      };

  /// Refs come from the local index, but never let one address a path
  /// outside the parts directory.
  void _checkRemoteId(String id) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) {
      throw const GatewayFailure('invalid local part id');
    }
  }

  String _randomHex(int byteCount) {
    final buffer = StringBuffer();
    for (var i = 0; i < byteCount; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  void _deleteQuietly(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // A leftover temp file is harmless; the index never references it.
    }
  }

  Future<void> _deleteQuietlyAsync(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // A leftover temp file is harmless; the index never references it.
    }
  }
}
