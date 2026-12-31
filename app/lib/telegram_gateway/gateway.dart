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

/// Byte and file counts reported by a cloud gateway's local file cache.
class GatewayStorageUsage {
  const GatewayStorageUsage({
    required this.cachedBytes,
    required this.fileCount,
  });

  static const zero = GatewayStorageUsage(cachedBytes: 0, fileCount: 0);

  final int cachedBytes;
  final int fileCount;

  GatewayStorageUsage operator +(GatewayStorageUsage other) =>
      GatewayStorageUsage(
        cachedBytes: cachedBytes + other.cachedBytes,
        fileCount: fileCount + other.fileCount,
      );
}

/// Optional gateway capability for inspecting and evicting locally cached
/// ciphertext copies without deleting remote cloud backups.
abstract interface class StorageCacheGateway {
  Future<GatewayStorageUsage> cachedStorageUsage();

  Future<GatewayStorageUsage> freeCachedStorage({
    int immunityDelaySeconds = 60,
  });
}
