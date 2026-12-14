import 'dart:typed_data';

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../db/database.dart';
import '../telegram_gateway/gateway.dart';

/// One scanned part and what the gateway returned for it.
class PartHealth {
  const PartHealth({
    required this.versionId,
    required this.partNumber,
    required this.status,
    this.detail,
  });

  final String versionId;
  final int partNumber;
  final PartHealthStatus status;
  final String? detail;
}

enum PartHealthStatus { verified, missing, unreadable }

class HealthReport {
  HealthReport({
    required this.parts,
    required this.startedAt,
    required this.finishedAt,
  });

  final List<PartHealth> parts;
  final DateTime startedAt;
  final DateTime finishedAt;

  int get verified => parts.where((p) => p.status == PartHealthStatus.verified).length;
  int get missing => parts.where((p) => p.status == PartHealthStatus.missing).length;
  int get unreadable =>
      parts.where((p) => p.status == PartHealthStatus.unreadable).length;
  bool get healthy => missing == 0 && unreadable == 0;
}

/// Verifies that every part is present and that one block per part still
/// authenticates. Honest by construction: a missing part cannot be repaired
/// without parity or a cached copy, so the report names it instead of hiding it.
class HealthScanner {
  HealthScanner({
    required OrbitDatabase db,
    required TelegramGateway gateway,
    required List<int> filewrapKey,
  })  : _db = db,
        _gateway = gateway,
        _filewrapKey = Uint8List.fromList(filewrapKey);

  final OrbitDatabase _db;
  final TelegramGateway _gateway;
  final Uint8List _filewrapKey;

  Future<HealthReport> scan({
    Future<bool> Function()? shouldStop,
  }) async {
    final started = DateTime.now();
    final versions = await _db.allVersionsWithParts();
    final results = <PartHealth>[];
    for (final entry in versions) {
      for (final part in entry.parts) {
        if (shouldStop != null && !await shouldStop()) {
          return HealthReport(
            parts: results,
            startedAt: started,
            finishedAt: DateTime.now(),
          );
        }
        results.add(await _checkPart(entry.version, part));
      }
    }
    return HealthReport(
      parts: results,
      startedAt: started,
      finishedAt: DateTime.now(),
    );
  }

  Future<PartHealth> _checkPart(FileVersion version, PartRef part) async {
    try {
      final sample = _sampleBlock(version, part);
      final cipher = await _gateway.downloadRange(
        part.remoteFileId,
        0,
        sample.cipherLength,
      );
      if (cipher.length != sample.cipherLength) {
        return PartHealth(
          versionId: version.id,
          partNumber: part.partNumber,
          status: PartHealthStatus.unreadable,
          detail: 'short read',
        );
      }
      final fileKey = unwrapFileKey(_filewrapKey, version.wrappedFileKey);
      decryptBlock(
        fileKey,
        sample.blockIndex,
        version.totalBlocks,
        cipher,
      );
      return PartHealth(
        versionId: version.id,
        partNumber: part.partNumber,
        status: PartHealthStatus.verified,
      );
    } on CryptoFailure {
      return PartHealth(
        versionId: version.id,
        partNumber: part.partNumber,
        status: PartHealthStatus.unreadable,
        detail: 'block failed authentication',
      );
    } on GatewayFailure {
      return PartHealth(
        versionId: version.id,
        partNumber: part.partNumber,
        status: PartHealthStatus.missing,
        detail: 'part not available',
      );
    }
  }

  _BlockSample _sampleBlock(FileVersion version, PartRef part) {
    final cipherBlockLength = version.blockSize + cipherBlockOverhead;
    final blockIndex = part.offset ~/ cipherBlockLength;
    final plainLength = _plainLength(version, blockIndex);
    return _BlockSample(
      blockIndex: blockIndex,
      cipherLength: plainLength + cipherBlockOverhead,
    );
  }

  int _plainLength(FileVersion version, int blockIndex) {
    if (version.size == 0) return 0;
    final start = blockIndex * version.blockSize;
    final end = start + version.blockSize;
    return end > version.size ? version.size - start : version.blockSize;
  }
}

class _BlockSample {
  const _BlockSample({required this.blockIndex, required this.cipherLength});

  final int blockIndex;
  final int cipherLength;
}
