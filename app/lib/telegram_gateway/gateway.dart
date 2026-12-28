import 'dart:typed_data';

import '../core_models/models.dart';

export '../core_models/models.dart' show FloodWaitException, GatewayFailure;

/// Storage gateway. Telegram holds ciphertext only. Part numbers are
/// 1-based within one upload.
abstract class TelegramGateway {
  Future<String> createVaultChannel();

  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  );

  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  );

  Future<int> captionLengthMax();

  Future<List<PartRef>> listPartRefs(String uploadId);
}

/// Optional gateway capability for removing stored part messages. Gateways
/// that cannot delete simply do not implement it.
abstract interface class PartDeletionGateway {
  Future<void> deletePartRefs(Iterable<PartRef> refs);
}
