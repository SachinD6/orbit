import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core_crypto/block_crypto.dart';
import '../core_models/models.dart';
import '../db/database.dart';
import '../telegram_gateway/gateway.dart';
import '../telegram_gateway/local_gateway.dart';
import 'parity.dart';
import 'resilient_channel.dart';
import 'vault_service.dart' show pendingUploadChatId;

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

  int get verified =>
      parts.where((p) => p.status == PartHealthStatus.verified).length;
  int get missing =>
      parts.where((p) => p.status == PartHealthStatus.missing).length;
  int get unreadable =>
      parts.where((p) => p.status == PartHealthStatus.unreadable).length;
  bool get healthy => missing == 0 && unreadable == 0;
}

/// Outcome of one repair attempt. Repaired and unrepaired part numbers
/// are both reported, so a partial repair never looks complete.
class RepairReport {
  const RepairReport({
    required this.versionId,
    required this.repairedPartNumbers,
    required this.unrepairedPartNumbers,
    this.detail,
  });

  final String versionId;
  final List<int> repairedPartNumbers;
  final List<int> unrepairedPartNumbers;
  final String? detail;

  bool get fullyRepaired => unrepairedPartNumbers.isEmpty && detail == null;
}

/// Verifies that every part is present and that one block per part still
/// authenticates. Honest by construction: a missing part is named in the
/// report, and [repairVersion] only rewrites it when parity can rebuild
/// it byte exact.
class HealthScanner {
  HealthScanner({
    required OrbitDatabase db,
    required TelegramGateway gateway,
    required List<int> filewrapKey,
    Directory? vaultRoot,
    TelegramGateway? parityGateway,
    Future<void> Function()? onVersionRepaired,
  })  : _db = db,
        _gateway = gateway,
        _filewrapKey = Uint8List.fromList(filewrapKey),
        _vaultRoot = vaultRoot,
        _parityGateway = parityGateway,
        _onVersionRepaired = onVersionRepaired;

  final OrbitDatabase _db;
  final TelegramGateway _gateway;
  final Uint8List _filewrapKey;
  final Directory? _vaultRoot;
  final TelegramGateway? _parityGateway;
  final Future<void> Function()? _onVersionRepaired;

  Future<HealthReport> scan({
    Future<bool> Function()? shouldStop,
    List<VersionWithParts>? versions,
  }) async {
    final started = DateTime.now();
    final entries = versions ?? await _db.allVersionsWithParts();
    final results = <PartHealth>[];
    for (final entry in entries) {
      for (final part in entry.parts) {
        if (part.chatId == pendingUploadChatId) continue;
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

  /// Repairs every missing part of one version that parity can rebuild.
  /// Missing parts without usable parity stay unrepaired in the report.
  Future<RepairReport> repairVersion(String versionId) async {
    final entry = await _db.versionWithParts(versionId);
    if (entry == null) {
      return RepairReport(
        versionId: versionId,
        repairedPartNumbers: const [],
        unrepairedPartNumbers: const [],
        detail: 'version not found',
      );
    }
    final missing = <int>{};
    final unreadable = <int>{};
    for (final part in entry.parts) {
      if (part.chatId == pendingUploadChatId) continue;
      final health = await _checkPart(entry.version, part);
      if (health.status == PartHealthStatus.missing) {
        missing.add(part.partNumber);
      } else if (health.status == PartHealthStatus.unreadable) {
        unreadable.add(part.partNumber);
      }
    }
    if (missing.isEmpty && unreadable.isEmpty) {
      return RepairReport(
        versionId: versionId,
        repairedPartNumbers: const [],
        unrepairedPartNumbers: const [],
      );
    }
    final root = _vaultRoot;
    final parityGateway = _parityGateway;
    VersionParity? parity;
    if (root != null || parityGateway != null) {
      parity = await _db.parityFor(versionId);
    }
    if (parity == null && parityGateway != null && entry.parts.length >= 2) {
      parity = _deriveRemoteParity(entry.version, entry.parts.length);
    }
    if (parity == null) {
      return RepairReport(
        versionId: versionId,
        repairedPartNumbers: const [],
        unrepairedPartNumbers: _sortedPartNumbers({...missing, ...unreadable}),
        detail: root == null && parityGateway == null
            ? 'vault root unavailable'
            : 'parity absent',
      );
    }
    if (!_isUsableParitySet(parity.set)) {
      return RepairReport(
        versionId: versionId,
        repairedPartNumbers: const [],
        unrepairedPartNumbers: _sortedPartNumbers({...missing, ...unreadable}),
        detail: 'invalid parity set',
      );
    }
    final remoteRefs = parityGateway == null
        ? null
        : await _loadRemoteParityRefs(versionId, parityGateway);
    final repaired = <int>[];
    final unrepaired = <int>{...unreadable};
    final details = <String>{};
    final updatedRefs = {
      for (final part in entry.parts) part.partNumber: part,
    };
    final stripes = parityStripes(entry.parts.length, parity.set.k);
    for (var stripeIndex = 0; stripeIndex < stripes.length; stripeIndex++) {
      final stripeParts = [
        for (final position in stripes[stripeIndex]) entry.parts[position],
      ];
      if (!stripeParts.any((part) => missing.contains(part.partNumber))) {
        continue;
      }
      final result = await _repairStripe(
        version: entry.version,
        totalPartCount: entry.parts.length,
        stripeParts: stripeParts,
        missing: missing,
        unreadable: unreadable,
        parity: parity,
        root: root,
        stripeIndex: stripeIndex,
        parityGateway: parityGateway,
        remoteRefs: remoteRefs,
      );
      repaired.addAll(result.repairedPartNumbers);
      unrepaired.addAll(result.unrepairedPartNumbers);
      if (result.detail != null) details.add(result.detail!);
      for (final ref in result.updatedRefs) {
        updatedRefs[ref.partNumber] = ref;
      }
    }
    final originalByNumber = {
      for (final part in entry.parts) part.partNumber: part,
    };
    if (updatedRefs.values.any(
      (ref) => !_sameRef(ref, originalByNumber[ref.partNumber]!),
    )) {
      await _db.saveVersion(entry.version, [
        for (final part in entry.parts) updatedRefs[part.partNumber]!,
      ]);
      await _onVersionRepaired?.call();
    }
    if (unreadable.isNotEmpty) details.add('unreadable part');
    repaired.sort();
    return RepairReport(
      versionId: versionId,
      repairedPartNumbers: repaired,
      unrepairedPartNumbers: _sortedPartNumbers(unrepaired),
      detail: details.isEmpty ? null : details.join('; '),
    );
  }

  /// Repairs every version in the database. One version failing to
  /// repair never stops the others.
  Future<List<RepairReport>> repairAll() async {
    final reports = <RepairReport>[];
    for (final entry in await _db.allVersionsWithParts()) {
      reports.add(await repairVersion(entry.version.id));
    }
    return reports;
  }

  bool _isUsableParitySet(ParitySetRow set) =>
      set.k >= 1 &&
      set.k <= ReedSolomon.maxDataShards &&
      set.parityCount >= 1 &&
      set.parityCount <= ReedSolomon.maxParityShards &&
      set.shardSize > 0;

  List<int> _sortedPartNumbers(Set<int> partNumbers) =>
      partNumbers.toList()..sort();

  bool _sameRef(PartRef left, PartRef right) =>
      left.remoteFileId == right.remoteFileId &&
      left.messageId == right.messageId &&
      left.chatId == right.chatId &&
      left.remoteUniqueId == right.remoteUniqueId;

  VersionParity? _deriveRemoteParity(FileVersion version, int partCount) {
    try {
      final geometry = parityGeometryForVersion(
        version,
        partCount: partCount,
      );
      return VersionParity(
        set: ParitySetRow(
          versionId: version.id,
          k: geometry.k,
          parityCount: geometry.parityCount,
          shardSize: geometry.shardSize,
          totalSize: geometry.totalSize,
        ),
        shardPaths: const <String>[],
      );
    } on Object {
      return null;
    }
  }

  Future<Map<int, PartRef>?> _loadRemoteParityRefs(
    String versionId,
    TelegramGateway gateway,
  ) async {
    if (!isSafeParityVersionId(versionId)) return null;
    List<PartRef>? refs;
    try {
      refs = await _db.remoteParityFor(versionId);
    } on Object {
      refs = null;
    }
    if (refs == null || refs.isEmpty) {
      try {
        refs = await gateway.listPartRefs(parityUploadIdFor(versionId));
        if (refs.isNotEmpty) {
          try {
            await _db.saveRemoteParity(versionId: versionId, refs: refs);
          } on Object {
            // Caching is optional; repair can still use the fresh refs.
          }
        }
      } on Object {
        return null;
      }
    }
    if (refs.isEmpty) return null;
    final byPartNumber = <int, PartRef>{};
    for (final ref in refs) {
      if (ref.partNumber < 1) continue;
      byPartNumber.putIfAbsent(ref.partNumber, () => ref);
    }
    return byPartNumber;
  }

  Future<_StripeRepair> _repairStripe({
    required FileVersion version,
    required int totalPartCount,
    required List<PartRef> stripeParts,
    required Set<int> missing,
    required Set<int> unreadable,
    required VersionParity parity,
    required Directory? root,
    required int stripeIndex,
    Map<int, PartRef>? remoteRefs,
    TelegramGateway? parityGateway,
  }) async {
    final localMissing = {
      for (final part in stripeParts)
        if (missing.contains(part.partNumber)) part.partNumber,
    };
    if (stripeParts.any((part) => unreadable.contains(part.partNumber))) {
      return _StripeRepair(
        unrepairedPartNumbers: [
          for (final part in stripeParts)
            if (localMissing.contains(part.partNumber) ||
                unreadable.contains(part.partNumber))
              part.partNumber,
        ],
        detail: 'unreadable part in stripe',
      );
    }
    final available = <int, Uint8List>{};
    await _loadStripeData(
      stripeParts: stripeParts,
      missing: localMissing,
      shardSize: parity.set.shardSize,
      available: available,
    );
    await _loadStripeParity(
      parity: parity,
      root: root,
      stripeIndex: stripeIndex,
      stripeLength: stripeParts.length,
      available: available,
      remoteRefs: remoteRefs,
      parityGateway: parityGateway,
    );
    if (available.length < stripeParts.length) {
      return _StripeRepair(
        unrepairedPartNumbers: _sortedPartNumbers(localMissing),
        detail: 'insufficient parity',
      );
    }
    final List<Uint8List> decoded;
    try {
      decoded = const ReedSolomon().decode(
        available,
        stripeParts.length,
        stripeParts.length + parity.set.parityCount,
        parity.set.shardSize,
      );
    } on ParityRepairException {
      return _StripeRepair(
        unrepairedPartNumbers: _sortedPartNumbers(localMissing),
        detail: 'insufficient parity',
      );
    } on ArgumentError {
      return _StripeRepair(
        unrepairedPartNumbers: _sortedPartNumbers(localMissing),
        detail: 'invalid parity set',
      );
    }
    return _rewriteStripeParts(
      version: version,
      totalPartCount: totalPartCount,
      stripeParts: stripeParts,
      missing: localMissing,
      decoded: decoded,
    );
  }

  Future<void> _loadStripeData({
    required List<PartRef> stripeParts,
    required Set<int> missing,
    required int shardSize,
    required Map<int, Uint8List> available,
  }) async {
    for (var position = 0; position < stripeParts.length; position++) {
      final part = stripeParts[position];
      if (missing.contains(part.partNumber)) continue;
      try {
        final bytes = await _gateway.downloadRange(
          part.remoteFileId,
          0,
          part.size,
        );
        if (bytes.length != part.size) {
          throw const GatewayFailure('short read');
        }
        available[position] = padToShardSize(bytes, shardSize);
      } on GatewayFailure {
        missing.add(part.partNumber);
      } on ArgumentError {
        missing.add(part.partNumber);
      }
    }
  }

  Future<void> _loadStripeParity({
    required VersionParity parity,
    required Directory? root,
    required int stripeIndex,
    required int stripeLength,
    required Map<int, Uint8List> available,
    Map<int, PartRef>? remoteRefs,
    TelegramGateway? parityGateway,
  }) async {
    final localRoot = root;
    if (localRoot != null) {
      for (var parityIndex = 0;
          parityIndex < parity.set.parityCount;
          parityIndex++) {
        final fileIndex = stripeIndex * parity.set.parityCount + parityIndex;
        if (fileIndex >= parity.shardPaths.length) continue;
        final relative = parity.shardPaths[fileIndex];
        if (p.isAbsolute(relative) ||
            relative.split(p.separator).contains('..')) {
          continue;
        }
        try {
          final file = File(p.join(localRoot.path, relative));
          if (!await file.exists()) continue;
          final bytes = await file.readAsBytes();
          if (bytes.length != parity.set.shardSize) continue;
          available[stripeLength + parityIndex] = bytes;
        } on FileSystemException {
          // A missing parity file just leaves fewer shards to repair from.
        }
      }
    }
    if (parityGateway == null || remoteRefs == null) return;
    for (var parityIndex = 0;
        parityIndex < parity.set.parityCount;
        parityIndex++) {
      final slot = stripeLength + parityIndex;
      if (available.containsKey(slot)) continue;
      final shardIndex = stripeIndex * parity.set.parityCount + parityIndex;
      final ref = remoteRefs[shardIndex + 1];
      if (ref == null || ref.size <= 0 || ref.size > parity.set.shardSize) {
        continue;
      }
      try {
        final bytes = await parityGateway.downloadRange(
          ref.remoteFileId,
          0,
          ref.size,
        );
        if (bytes.length != ref.size) continue;
        final shard = bytes.length == parity.set.shardSize
            ? bytes
            : padToShardSize(bytes, parity.set.shardSize);
        if (shard.length != parity.set.shardSize) continue;
        available[slot] = shard;
      } on GatewayFailure {
        // A missing remote shard just leaves fewer shards to repair from.
      } on ArgumentError {
        // An invalid remote ref is ignored like a missing local shard.
      }
    }
  }

  Future<_StripeRepair> _rewriteStripeParts({
    required FileVersion version,
    required int totalPartCount,
    required List<PartRef> stripeParts,
    required Set<int> missing,
    required List<Uint8List> decoded,
  }) async {
    final repaired = <int>[];
    final unrepaired = <int>[];
    final updatedRefs = <PartRef>[];
    final details = <String>{};
    Uint8List? fileKey;
    try {
      fileKey = unwrapFileKey(_filewrapKey, version.wrappedFileKey);
    } on CryptoFailure {
      fileKey = null;
    }
    for (var position = 0; position < stripeParts.length; position++) {
      final part = stripeParts[position];
      if (!missing.contains(part.partNumber)) continue;
      final bytes = trimShard(decoded[position], part.size);
      if (fileKey == null ||
          !_authenticateReconstructedPart(fileKey, version, part, bytes)) {
        unrepaired.add(part.partNumber);
        details.add('reconstructed part failed authentication');
        continue;
      }
      final sent = await _resendPart(version, totalPartCount, part, bytes);
      if (sent == null) {
        unrepaired.add(part.partNumber);
        details.add('gateway could not replace part');
        continue;
      }
      repaired.add(part.partNumber);
      updatedRefs.add(
        PartRef(
          versionId: part.versionId,
          partNumber: part.partNumber,
          chatId: sent.chatId,
          messageId: sent.messageId,
          remoteFileId: sent.remoteFileId,
          remoteUniqueId: sent.remoteUniqueId,
          offset: part.offset,
          size: part.size,
          blockCount: part.blockCount,
        ),
      );
    }
    return _StripeRepair(
      repairedPartNumbers: repaired,
      unrepairedPartNumbers: unrepaired,
      updatedRefs: updatedRefs,
      detail: details.isEmpty ? null : details.join('; '),
    );
  }

  /// Re-sends [bytes] for [part] under the same upload id and part
  /// number. The local gateway answers an existing upload id with the
  /// old ref without rewriting a deleted file, so a ref whose bytes do
  /// not read back is dropped and sent again, then adopted by the caller.
  Future<PartRef?> _resendPart(
    FileVersion version,
    int totalPartCount,
    PartRef part,
    Uint8List bytes,
  ) async {
    final uploadId = _uploadIdFor(version);
    try {
      var sent = await _gateway.sendPart(
        uploadId,
        part.partNumber,
        totalPartCount,
        bytes,
      );
      if (await _readsBack(sent.remoteFileId, bytes)) return sent;
      final gateway = _gateway;
      if (gateway is! LocalGateway) return null;
      await gateway.deleteStoredParts([sent.remoteFileId]);
      sent = await _gateway.sendPart(
        uploadId,
        part.partNumber,
        totalPartCount,
        bytes,
      );
      return await _readsBack(sent.remoteFileId, bytes) ? sent : null;
    } on Object {
      return null;
    }
  }

  Future<bool> _readsBack(String remoteFileId, Uint8List bytes) async {
    try {
      final back = await _gateway.downloadRange(remoteFileId, 0, bytes.length);
      return _bytesEqual(back, bytes);
    } on Object {
      return false;
    }
  }

  bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  bool _authenticateReconstructedPart(
    Uint8List fileKey,
    FileVersion version,
    PartRef part,
    Uint8List bytes,
  ) {
    if (part.blockCount <= 0 || version.blockSize <= 0) return false;
    final firstBlock = _sampleBlock(version, part).blockIndex;
    var offset = 0;
    for (var i = 0; i < part.blockCount; i++) {
      final blockIndex = firstBlock + i;
      if (blockIndex < 0 || blockIndex >= version.totalBlocks) return false;
      final plainLength = _plainLength(version, blockIndex);
      if (plainLength < 0) return false;
      final cipherLength = plainLength + cipherBlockOverhead;
      if (offset + cipherLength > bytes.length) return false;
      final slice = Uint8List.sublistView(bytes, offset, offset + cipherLength);
      try {
        decryptBlock(fileKey, blockIndex, version.totalBlocks, slice);
      } on CryptoFailure {
        return false;
      } on ArgumentError {
        return false;
      }
      offset += cipherLength;
    }
    return offset == bytes.length;
  }

  String _uploadIdFor(FileVersion version) {
    for (final prefix in const ['version-', 'bundle-']) {
      if (version.id.startsWith(prefix) && version.id.length > prefix.length) {
        return version.id.substring(prefix.length);
      }
    }
    return version.id;
  }

  Future<PartHealth> _checkPart(FileVersion version, PartRef part) async {
    try {
      final sample = _sampleBlock(version, part);
      if (sample.blockIndex < 0 || sample.blockIndex >= version.totalBlocks) {
        return PartHealth(
          versionId: version.id,
          partNumber: part.partNumber,
          status: PartHealthStatus.unreadable,
          detail: 'block failed authentication',
        );
      }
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
      if (part.blockCount > 1) {
        final lastBlockIndex = sample.blockIndex + part.blockCount - 1;
        final lastOffset =
            (part.blockCount - 1) * (version.blockSize + cipherBlockOverhead);
        if (lastBlockIndex >= version.totalBlocks) {
          return PartHealth(
            versionId: version.id,
            partNumber: part.partNumber,
            status: PartHealthStatus.unreadable,
            detail: 'block failed authentication',
          );
        }
        final lastCipherLength =
            _plainLength(version, lastBlockIndex) + cipherBlockOverhead;
        if (lastOffset + lastCipherLength > part.size) {
          return PartHealth(
            versionId: version.id,
            partNumber: part.partNumber,
            status: PartHealthStatus.unreadable,
            detail: 'short read',
          );
        }
        final lastCipher = await _gateway.downloadRange(
          part.remoteFileId,
          lastOffset,
          lastCipherLength,
        );
        if (lastCipher.length != lastCipherLength) {
          return PartHealth(
            versionId: version.id,
            partNumber: part.partNumber,
            status: PartHealthStatus.unreadable,
            detail: 'short read',
          );
        }
        decryptBlock(
          fileKey,
          lastBlockIndex,
          version.totalBlocks,
          lastCipher,
        );
      }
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
    final blockIndex = (part.partNumber >= 1 && version.partBlockCount > 0)
        ? (part.partNumber - 1) * version.partBlockCount
        : part.offset ~/ cipherBlockLength;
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

class _StripeRepair {
  const _StripeRepair({
    this.repairedPartNumbers = const [],
    this.unrepairedPartNumbers = const [],
    this.updatedRefs = const [],
    this.detail,
  });

  final List<int> repairedPartNumbers;
  final List<int> unrepairedPartNumbers;
  final List<PartRef> updatedRefs;
  final String? detail;
}

class _BlockSample {
  const _BlockSample({required this.blockIndex, required this.cipherLength});

  final int blockIndex;
  final int cipherLength;
}
