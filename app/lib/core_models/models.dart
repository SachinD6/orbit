import 'dart:typed_data';

/// Hybrid logical clock. Order is physical, then counter, then deviceId.
class HybridClock implements Comparable<HybridClock> {
  const HybridClock({
    required this.physicalMillis,
    required this.counter,
    required this.deviceId,
  });

  final int physicalMillis;
  final int counter;
  final String deviceId;

  @override
  int compareTo(HybridClock other) {
    final byPhysical = physicalMillis.compareTo(other.physicalMillis);
    if (byPhysical != 0) return byPhysical;
    final byCounter = counter.compareTo(other.counter);
    if (byCounter != 0) return byCounter;
    return deviceId.compareTo(other.deviceId);
  }

  bool operator <(HybridClock other) => compareTo(other) < 0;
  bool operator >(HybridClock other) => compareTo(other) > 0;
  bool operator <=(HybridClock other) => compareTo(other) <= 0;
  bool operator >=(HybridClock other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is HybridClock &&
      other.physicalMillis == physicalMillis &&
      other.counter == counter &&
      other.deviceId == deviceId;

  @override
  int get hashCode => Object.hash(physicalMillis, counter, deviceId);

  @override
  String toString() =>
      'HybridClock($physicalMillis, $counter, $deviceId)';
}

enum NodeKind { folder, fileNode }

class OrbitNode {
  OrbitNode({
    required this.id,
    required this.parentId,
    required this.name,
    required this.kind,
    required this.createdClock,
    required this.updatedClock,
    this.deletedClock,
  });

  final String id;
  String? parentId;
  String name;
  final NodeKind kind;
  final HybridClock createdClock;
  HybridClock updatedClock;
  HybridClock? deletedClock;

  bool get isDeleted => deletedClock != null;
}

class FileVersion {
  const FileVersion({
    required this.id,
    required this.nodeId,
    required this.size,
    required this.blockSize,
    required this.partBlockCount,
    required this.totalBlocks,
    required this.wrappedFileKey,
    required this.dedupHash,
    required this.createdClock,
  });

  final String id;
  final String nodeId;
  final int size;
  final int blockSize;
  final int partBlockCount;
  final int totalBlocks;
  final Uint8List wrappedFileKey;
  final String dedupHash;
  final HybridClock createdClock;
}

class PartRef {
  const PartRef({
    required this.versionId,
    required this.partNumber,
    required this.chatId,
    required this.messageId,
    required this.remoteFileId,
    required this.remoteUniqueId,
    required this.offset,
    required this.size,
    required this.blockCount,
  });

  final String versionId;
  final int partNumber;
  final String chatId;
  final int messageId;
  final String remoteFileId;
  final String remoteUniqueId;
  final int offset;
  final int size;
  final int blockCount;
}

enum OpKind {
  createFolder,
  putVersion,
  rename,
  move,
  deleteTombstone,
  restore,
  purge,
}

class OrbitOp {
  const OrbitOp({
    required this.id,
    required this.clock,
    required this.deviceId,
    required this.kind,
    required this.nodeId,
    this.name,
    this.parentId,
    this.versionId,
  });

  final String id;
  final HybridClock clock;
  final String deviceId;
  final OpKind kind;
  final String nodeId;
  final String? name;
  final String? parentId;
  final String? versionId;
}

enum JobState { queued, active, paused, failed, complete, cancelled }

/// Allowed job transitions. Anything not listed here is rejected.
const Map<JobState, Set<JobState>> jobTransitions = {
  JobState.queued: {JobState.active, JobState.cancelled},
  JobState.active: {
    JobState.queued,
    JobState.paused,
    JobState.failed,
    JobState.complete,
    JobState.cancelled,
  },
  JobState.paused: {JobState.queued, JobState.active, JobState.cancelled},
  JobState.failed: {JobState.queued, JobState.cancelled},
  JobState.complete: <JobState>{},
  JobState.cancelled: <JobState>{},
};

bool canTransitionJob(JobState from, JobState to) =>
    jobTransitions[from]?.contains(to) ?? false;

class BundleEntry {
  const BundleEntry({
    required this.versionId,
    required this.bundleOffset,
    required this.length,
  });

  final String versionId;
  final int bundleOffset;
  final int length;
}

class FloodWaitException implements Exception {
  const FloodWaitException(this.waitSeconds);

  final int waitSeconds;

  @override
  String toString() => 'FloodWaitException(waitSeconds: $waitSeconds)';
}

class GatewayFailure implements Exception {
  const GatewayFailure(this.message);

  final String message;

  @override
  String toString() => 'GatewayFailure($message)';
}

class CryptoFailure implements Exception {
  const CryptoFailure(this.message);

  final String message;

  @override
  String toString() => 'CryptoFailure($message)';
}
