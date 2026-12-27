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

/// Optional transport hints for ranged downloads. Gateways that do not
/// implement [StreamingDownloadGateway] simply ignore these hints.
class DownloadRangeOptions {
  const DownloadRangeOptions({
    this.chatId,
    this.messageId,
    this.priority = 1,
    this.readAheadBytes = 0,
    this.keepWarm = false,
    this.partSize,
    this.isCancelled,
  });

  final String? chatId;
  final int? messageId;
  final int priority;
  final int readAheadBytes;
  final bool keepWarm;
  final int? partSize;
  final bool Function()? isCancelled;
}

/// Optional gateway capability for prioritized, cancellable streaming range
/// downloads with read-ahead and file-reference refresh support.
abstract interface class StreamingDownloadGateway {
  Future<Uint8List> downloadRangeWithOptions(
    String remoteFileId,
    int offset,
    int limit, {
    DownloadRangeOptions options = const DownloadRangeOptions(),
  });

  Future<void> cancelDownload(String remoteFileId);
}

/// Optional gateway capability for removing stored part messages. Gateways
/// that cannot delete simply do not implement it.
abstract interface class PartDeletionGateway {
  Future<void> deletePartRefs(Iterable<PartRef> refs);
}
