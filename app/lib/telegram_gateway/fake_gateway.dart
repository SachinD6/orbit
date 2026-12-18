import 'dart:typed_data';

import '../core_models/models.dart';
import 'gateway.dart';

class _StoredPart {
  _StoredPart({required this.ref, required this.bytes});

  final PartRef ref;
  final Uint8List bytes;
}

/// In-memory fake gateway for tests. No live Telegram calls.
///
/// Chaos hooks, set directly by tests:
/// * [floodNextSend] makes the next new send throw
///   FloodWaitException(7) exactly once.
/// * [failAfterSends] makes sends throw GatewayFailure once that many
///   sends have succeeded, until it is set back to null.
class FakeGateway implements TelegramGateway, PartDeletionGateway {
  FakeGateway({this.chatId = 'chat-1'});

  final String chatId;
  bool floodNextSend = false;
  int? failAfterSends;

  final Map<String, _StoredPart> _byRemoteFileId = {};
  final Map<String, Map<int, _StoredPart>> _byUpload = {};
  int _nextMessageId = 1;
  int _successfulSends = 0;

  /// Every ref passed to [deletePartRefs], in call order.
  final List<PartRef> deletedRefs = [];

  int get storedPartCount => _byRemoteFileId.length;

  @override
  Future<String> createVaultChannel() async => chatId;

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    final existing = _byUpload[uploadId]?[partNumber];
    if (existing != null) return existing.ref;
    _throwIfChaosHookFires();
    final ref = _storeNewPart(uploadId, partNumber, bytes);
    _successfulSends++;
    return ref;
  }

  void _throwIfChaosHookFires() {
    if (floodNextSend) {
      floodNextSend = false;
      throw const FloodWaitException(7);
    }
    final limit = failAfterSends;
    if (limit != null && _successfulSends >= limit) {
      throw const GatewayFailure('chaos failure after sends');
    }
  }

  PartRef _storeNewPart(String uploadId, int partNumber, List<int> bytes) {
    final messageId = _nextMessageId++;
    final ref = PartRef(
      versionId: '',
      partNumber: partNumber,
      chatId: chatId,
      messageId: messageId,
      remoteFileId: 'rfile-$chatId-$messageId-$partNumber',
      remoteUniqueId: 'runique-$chatId-$messageId-$partNumber',
      offset: 0,
      size: bytes.length,
      blockCount: 0,
    );
    final stored = _StoredPart(
      ref: ref,
      bytes: Uint8List.fromList(bytes),
    );
    _byRemoteFileId[ref.remoteFileId] = stored;
    (_byUpload[uploadId] ??= {})[partNumber] = stored;
    return ref;
  }

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) async {
    final stored = _byRemoteFileId[remoteFileId];
    if (stored == null) {
      throw GatewayFailure('unknown remoteFileId $remoteFileId');
    }
    if (offset < 0 || limit < 0 || offset > stored.bytes.length) {
      throw const GatewayFailure('range out of bounds');
    }
    var end = offset + limit;
    if (end > stored.bytes.length) end = stored.bytes.length;
    return Uint8List.sublistView(stored.bytes, offset, end);
  }

  @override
  Future<int> captionLengthMax() async => 1024;

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) async {
    final parts = _byUpload[uploadId];
    if (parts == null) return const <PartRef>[];
    final refs = parts.values.map((p) => p.ref).toList()
      ..sort((a, b) => a.partNumber.compareTo(b.partNumber));
    return refs;
  }

  @override
  Future<void> deletePartRefs(Iterable<PartRef> refs) async {
    final requested = refs.toList();
    if (requested.isEmpty) return;
    deletedRefs.addAll(requested);
    for (final ref in requested) {
      _removeStoredPart(ref);
    }
  }

  void _removeStoredPart(PartRef ref) {
    final removedRemoteIds = <String>{ref.remoteFileId};
    for (final upload in _byUpload.values) {
      upload.removeWhere((_, stored) {
        final matches = stored.ref.remoteFileId == ref.remoteFileId ||
            (stored.ref.chatId == ref.chatId &&
                stored.ref.messageId == ref.messageId);
        if (matches) removedRemoteIds.add(stored.ref.remoteFileId);
        return matches;
      });
    }
    _byUpload.removeWhere((_, upload) => upload.isEmpty);
    for (final id in removedRemoteIds) {
      _byRemoteFileId.remove(id);
    }
  }
}
