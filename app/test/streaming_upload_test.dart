import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/streaming_upload.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:path/path.dart' as p;

final Uint8List _fileKey = Uint8List.fromList(
  List<int>.generate(32, (i) => (i * 7 + 3) % 256),
);
final Uint8List _masterKey = Uint8List.fromList(
  List<int>.generate(32, (i) => 200 - i),
);
final Uint8List _wrappingKey = deriveOrbitKey(_masterKey, 'filewrap');
final Uint8List _dedupSecret = deriveOrbitKey(_masterKey, 'dedup');

class _CountingGateway implements TelegramGateway {
  _CountingGateway(this.inner);

  final TelegramGateway inner;
  final List<int> sentParts = [];
  final List<int> sentByteLengths = [];
  int? failOnPart;

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      inner.listPartRefs(uploadId);

  @override
  Future<Uint8List> downloadRange(String remoteFileId, int offset, int limit) =>
      inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    if (failOnPart == partNumber) {
      failOnPart = null;
      throw const GatewayFailure('injected send failure');
    }
    sentParts.add(partNumber);
    sentByteLengths.add(bytes.length);
    return inner.sendPart(uploadId, partNumber, partCount, bytes);
  }
}

class _BlockingListGateway implements TelegramGateway {
  _BlockingListGateway(this.inner);

  final TelegramGateway inner;
  final Completer<void> _release = Completer<void>();
  int listCalls = 0;

  void release() {
    if (!_release.isCompleted) _release.complete();
  }

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) async {
    listCalls++;
    await _release.future;
    return inner.listPartRefs(uploadId);
  }

  @override
  Future<Uint8List> downloadRange(String remoteFileId, int offset, int limit) =>
      inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      inner.sendPart(uploadId, partNumber, partCount, bytes);
}

class _Harness {
  const _Harness(this.root, this.dataDirectory, this.gateway);

  final Directory root;
  final Directory dataDirectory;
  final LocalGateway gateway;
}

Future<_Harness> _harness() async {
  final root = Directory.systemTemp.createTempSync('orbit-stream-');
  addTearDown(() => root.deleteSync(recursive: true));
  final dataDirectory = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final gateway = await LocalGateway.open(dataDirectory);
  return _Harness(root, dataDirectory, gateway);
}

File _writeSource(Directory root, List<int> bytes) {
  final file = File(p.join(root.path, 'source.bin'));
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

File _writeZeros(Directory root, String name, int length) {
  final file = File(p.join(root.path, name));
  final raf = file.openSync(mode: FileMode.write);
  final chunk = Uint8List(64 * 1024);
  try {
    var remaining = length;
    while (remaining > 0) {
      final count = remaining < chunk.length ? remaining : chunk.length;
      raf.writeFromSync(chunk, 0, count);
      remaining -= count;
    }
  } finally {
    raf.closeSync();
  }
  return file;
}

Uint8List _patternBytes(int length, [int seed = 11]) => Uint8List.fromList(
      List<int>.generate(length, (i) => (i * 29 + seed) % 256),
    );

HybridClock Function() _clockFactory() {
  var tick = 0;
  return () {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'stream-test',
    );
  };
}

Future<UploadResult> _upload({
  required File file,
  required int size,
  required TelegramGateway gateway,
  required String uploadId,
  String nodeId = 'node-1',
  int blockSize = 16,
  int partBlockCount = 2,
  void Function(UploadProgress)? onProgress,
  bool Function()? shouldPause,
  bool Function()? shouldCancel,
  HybridClock Function()? clockFactory,
  int partConcurrency = 1,
  bool skipPartLookupIfFresh = false,
  FutureOr<void> Function(String)? onDedupHash,
  String? dedupHash,
}) {
  return uploadFileStreaming(
    file: file,
    size: size,
    fileKey: _fileKey,
    wrappingKey: _wrappingKey,
    dedupSecret: _dedupSecret,
    blockSize: blockSize,
    partBlockCount: partBlockCount,
    uploadId: uploadId,
    nodeId: nodeId,
    gateway: gateway,
    clockFactory: clockFactory ?? _clockFactory(),
    onProgress: onProgress,
    shouldPause: shouldPause,
    shouldCancel: shouldCancel,
    partConcurrency: partConcurrency,
    skipPartLookupIfFresh: skipPartLookupIfFresh,
    onDedupHash: onDedupHash,
    dedupHash: dedupHash,
  );
}

Uint8List _cipherPart(
  List<int> plain,
  int totalBlocks,
  int blockSize,
  int firstBlock,
  int blockCount,
) {
  final builder = BytesBuilder(copy: false);
  for (var block = firstBlock; block < firstBlock + blockCount; block++) {
    final start = block * blockSize;
    var end = start + blockSize;
    if (end > plain.length) end = plain.length;
    if (start > plain.length) end = start;
    builder.add(
        encryptBlock(_fileKey, block, totalBlocks, plain.sublist(start, end)));
  }
  return builder.takeBytes();
}

class _OverlapGateway implements TelegramGateway {
  _OverlapGateway(this.inner);

  final TelegramGateway inner;
  final Completer<void> _overlap = Completer<void>();
  int started = 0;
  int active = 0;
  int maxActive = 0;

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      inner.listPartRefs(uploadId);

  @override
  Future<Uint8List> downloadRange(String remoteFileId, int offset, int limit) =>
      inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) async {
    started++;
    active++;
    if (active > maxActive) maxActive = active;
    try {
      if (started == 1) {
        // A serial uploader would wait here forever. The second concurrent
        // part releases both.
        await _overlap.future;
      } else {
        if (!_overlap.isCompleted) _overlap.complete();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return await inner.sendPart(uploadId, partNumber, partCount, bytes);
    } finally {
      active--;
    }
  }
}

class _CountingListGateway implements TelegramGateway {
  _CountingListGateway(this.inner);

  final TelegramGateway inner;
  int listCalls = 0;

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) {
    listCalls++;
    return inner.listPartRefs(uploadId);
  }

  @override
  Future<Uint8List> downloadRange(String remoteFileId, int offset, int limit) =>
      inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      inner.sendPart(uploadId, partNumber, partCount, bytes);
}

void main() {
  test('multi part upload with partial final block reassembles byte exact',
      () async {
    final harness = await _harness();
    final plain = _patternBytes(100);
    final file = _writeSource(harness.root, plain);
    final progress = <UploadProgress>[];
    var clockCalls = 0;

    final result = await _upload(
      file: file,
      size: plain.length,
      gateway: harness.gateway,
      uploadId: 'up-multi',
      blockSize: 16,
      partBlockCount: 3,
      onProgress: progress.add,
      clockFactory: () {
        clockCalls++;
        return HybridClock(
          physicalMillis: 1700000000000 + clockCalls,
          counter: clockCalls,
          deviceId: 'stream-test',
        );
      },
    );

    expect(result.version.id, 'version-up-multi');
    expect(result.version.nodeId, 'node-1');
    expect(result.version.size, 100);
    expect(result.version.blockSize, 16);
    expect(result.version.partBlockCount, 3);
    expect(result.version.totalBlocks, 7);
    expect(result.version.dedupHash, dedupHash(_dedupSecret, plain));
    expect(
      unwrapFileKey(_wrappingKey, result.version.wrappedFileKey),
      _fileKey,
    );
    expect(result.version.createdClock.physicalMillis, 1700000000001);
    expect(clockCalls, 1);

    expect(result.parts.map((p) => p.partNumber), [1, 2, 3]);
    expect(result.parts.map((p) => p.offset), [0, 168, 336]);
    expect(result.parts.map((p) => p.size), [168, 168, 44]);
    expect(result.parts.map((p) => p.blockCount), [3, 3, 1]);
    expect(
      result.parts.map((p) => p.versionId).toSet(),
      {'version-up-multi'},
    );

    expect(progress.map((p) => p.partsDone), [1, 2, 3]);
    expect(progress.map((p) => p.bytesDone), [168, 336, 380]);
    expect(
      progress.every((p) => p.partCount == 3 && p.bytesTotal == 380),
      isTrue,
    );

    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: harness.gateway,
    );
    expect(back, plain);
  });

  test('empty file round trips as one empty block part', () async {
    final harness = await _harness();
    final file = _writeSource(harness.root, const <int>[]);
    final progress = <UploadProgress>[];

    final result = await _upload(
      file: file,
      size: 0,
      gateway: harness.gateway,
      uploadId: 'up-empty',
      blockSize: 16,
      partBlockCount: 2,
      onProgress: progress.add,
    );

    expect(result.version.size, 0);
    expect(result.version.totalBlocks, 1);
    expect(result.parts, hasLength(1));
    expect(result.parts.single.partNumber, 1);
    expect(result.parts.single.offset, 0);
    expect(result.parts.single.size, cipherBlockOverhead);
    expect(result.parts.single.blockCount, 1);
    expect(progress, hasLength(1));
    expect(progress.single.partsDone, 1);
    expect(progress.single.partCount, 1);
    expect(progress.single.bytesDone, cipherBlockOverhead);
    expect(progress.single.bytesTotal, cipherBlockOverhead);

    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: harness.gateway,
    );
    expect(back, isEmpty);
  });

  test('existing parts are skipped and only missing parts are sent', () async {
    final harness = await _harness();
    final plain = _patternBytes(300);
    final file = _writeSource(harness.root, plain);
    const totalBlocks = 19;
    const partCount = 10;
    final preRef = await harness.gateway.sendPart(
      'up-existing',
      1,
      partCount,
      _cipherPart(plain, totalBlocks, 16, 0, 2),
    );
    final gateway = _CountingGateway(harness.gateway);
    final progress = <UploadProgress>[];

    final result = await _upload(
      file: file,
      size: 300,
      gateway: gateway,
      uploadId: 'up-existing',
      blockSize: 16,
      partBlockCount: 2,
      onProgress: progress.add,
    );

    expect(gateway.sentParts, [2, 3, 4, 5, 6, 7, 8, 9, 10]);
    expect(result.parts, hasLength(partCount));
    expect(result.parts.first.remoteFileId, preRef.remoteFileId);
    expect(result.parts.first.messageId, preRef.messageId);
    expect(result.parts.first.offset, 0);
    expect(result.parts.first.size, 2 * (16 + cipherBlockOverhead));

    const maxPartBytes = 2 * (16 + cipherBlockOverhead);
    for (final length in gateway.sentByteLengths) {
      expect(length, lessThanOrEqualTo(maxPartBytes));
    }
    expect(gateway.sentByteLengths.last, 12 + cipherBlockOverhead);

    var lastBytes = 0;
    var lastParts = 0;
    for (final entry in progress) {
      expect(entry.partsDone, greaterThan(lastParts));
      expect(entry.bytesDone, greaterThanOrEqualTo(lastBytes));
      lastParts = entry.partsDone;
      lastBytes = entry.bytesDone;
    }
    expect(progress.map((p) => p.partsDone), [for (var i = 1; i <= 10; i++) i]);
    expect(progress.last.partsDone, partCount);
    expect(progress.last.bytesDone, 300 + totalBlocks * cipherBlockOverhead);
    expect(progress.last.bytesTotal, 300 + totalBlocks * cipherBlockOverhead);

    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: harness.gateway,
    );
    expect(back, plain);
  });

  test('forced mid failure keeps sent parts and retry sends no duplicates',
      () async {
    final harness = await _harness();
    final plain = _patternBytes(300, 23);
    final file = _writeSource(harness.root, plain);
    final gateway = _CountingGateway(harness.gateway)..failOnPart = 4;

    await expectLater(
      _upload(
        file: file,
        size: 300,
        gateway: gateway,
        uploadId: 'up-retry',
        blockSize: 16,
        partBlockCount: 2,
      ),
      throwsA(isA<GatewayFailure>()),
    );
    expect(gateway.sentParts, [1, 2, 3]);
    expect(await harness.gateway.listPartRefs('up-retry'), hasLength(3));

    final progress = <UploadProgress>[];
    final result = await _upload(
      file: file,
      size: 300,
      gateway: gateway,
      uploadId: 'up-retry',
      blockSize: 16,
      partBlockCount: 2,
      onProgress: progress.add,
    );

    expect(gateway.sentParts, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
    expect(gateway.sentParts.toSet(), hasLength(10));
    expect(await harness.gateway.listPartRefs('up-retry'), hasLength(10));
    final partFiles =
        Directory(p.join(harness.dataDirectory.path, 'gateway', 'parts'))
            .listSync()
            .whereType<File>();
    expect(partFiles, hasLength(10));
    expect(result.parts, hasLength(10));
    expect(progress.last.partsDone, 10);

    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: harness.gateway,
    );
    expect(back, plain);
  });

  test('pause throws before the next part and resume finishes the upload',
      () async {
    final harness = await _harness();
    final plain = _patternBytes(300, 37);
    final file = _writeSource(harness.root, plain);
    final gateway = _CountingGateway(harness.gateway);
    var pause = false;
    final progress = <UploadProgress>[];

    await expectLater(
      _upload(
        file: file,
        size: 300,
        gateway: gateway,
        uploadId: 'up-pause',
        blockSize: 16,
        partBlockCount: 2,
        onProgress: (entry) {
          progress.add(entry);
          if (entry.partsDone == 2) pause = true;
        },
        shouldPause: () => pause,
      ),
      throwsA(isA<TransferPaused>()),
    );
    expect(gateway.sentParts, [1, 2]);
    expect(progress.map((p) => p.partsDone), [1, 2]);

    pause = false;
    final resumedProgress = <UploadProgress>[];
    final result = await _upload(
      file: file,
      size: 300,
      gateway: gateway,
      uploadId: 'up-pause',
      blockSize: 16,
      partBlockCount: 2,
      onProgress: resumedProgress.add,
      shouldPause: () => pause,
    );

    expect(gateway.sentParts, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
    expect(gateway.sentParts.toSet(), hasLength(10));
    expect(resumedProgress.first.partsDone, 1);
    expect(resumedProgress.last.partsDone, 10);
    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: harness.gateway,
    );
    expect(back, plain);
  });

  test('cancel throws before the next part even when pause is requested',
      () async {
    final harness = await _harness();
    final plain = _patternBytes(300, 53);
    final file = _writeSource(harness.root, plain);
    final gateway = _CountingGateway(harness.gateway);
    var stop = false;
    final progress = <UploadProgress>[];

    await expectLater(
      _upload(
        file: file,
        size: 300,
        gateway: gateway,
        uploadId: 'up-cancel',
        blockSize: 16,
        partBlockCount: 2,
        onProgress: (entry) {
          progress.add(entry);
          if (entry.partsDone == 1) stop = true;
        },
        shouldPause: () => stop,
        shouldCancel: () => stop,
      ),
      throwsA(isA<TransferCancelled>()),
    );
    expect(gateway.sentParts, [1]);
    expect(progress.map((p) => p.partsDone), [1]);
  });

  test('cancel during the pre-upload hash stops before listing parts',
      () async {
    final harness = await _harness();
    const size = 32 * 1024 * 1024;
    final file = _writeZeros(harness.root, 'large-cancel.bin', size);
    final gateway = _BlockingListGateway(harness.gateway);
    addTearDown(gateway.release);
    var cancel = false;
    final timer = Timer(const Duration(milliseconds: 10), () => cancel = true);
    addTearDown(timer.cancel);
    final watch = Stopwatch()..start();

    await expectLater(
      _upload(
        file: file,
        size: size,
        gateway: gateway,
        uploadId: 'up-cancel-hash',
        blockSize: 256 * 1024,
        partBlockCount: 16,
        shouldCancel: () => cancel,
      ).timeout(const Duration(seconds: 2)),
      throwsA(isA<TransferCancelled>()),
    );

    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    expect(gateway.listCalls, 0);
  });

  test('pause during the pre-upload hash stops before listing parts', () async {
    final harness = await _harness();
    const size = 32 * 1024 * 1024;
    final file = _writeZeros(harness.root, 'large-pause.bin', size);
    final gateway = _BlockingListGateway(harness.gateway);
    addTearDown(gateway.release);
    var pause = false;
    final timer = Timer(const Duration(milliseconds: 10), () => pause = true);
    addTearDown(timer.cancel);
    final watch = Stopwatch()..start();

    await expectLater(
      _upload(
        file: file,
        size: size,
        gateway: gateway,
        uploadId: 'up-pause-hash',
        blockSize: 256 * 1024,
        partBlockCount: 16,
        shouldPause: () => pause,
      ).timeout(const Duration(seconds: 2)),
      throwsA(isA<TransferPaused>()),
    );

    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    expect(gateway.listCalls, 0);
  });

  test('invalid size and block parameters are rejected before sending',
      () async {
    final harness = await _harness();
    final file = _writeSource(harness.root, [1, 2, 3, 4]);
    final gateway = _CountingGateway(harness.gateway);

    await expectLater(
      _upload(file: file, size: -1, gateway: gateway, uploadId: 'up-bad'),
      throwsArgumentError,
    );
    await expectLater(
      _upload(file: file, size: 3, gateway: gateway, uploadId: 'up-bad'),
      throwsArgumentError,
    );
    await expectLater(
      _upload(
        file: file,
        size: 4,
        gateway: gateway,
        uploadId: 'up-bad',
        partBlockCount: 0,
      ),
      throwsArgumentError,
    );
    await expectLater(
      _upload(
        file: file,
        size: 4,
        gateway: gateway,
        uploadId: 'up-bad',
        blockSize: 0,
      ),
      throwsArgumentError,
    );
    expect(gateway.sentParts, isEmpty);
    expect(await gateway.listPartRefs('up-bad'), isEmpty);
  });

  test('parallel parts overlap and reassemble byte exact', () async {
    final harness = await _harness();
    final plain = _patternBytes(400, 5);
    final file = _writeSource(harness.root, plain);
    final gateway = _OverlapGateway(harness.gateway);

    final result = await _upload(
      file: file,
      size: plain.length,
      gateway: gateway,
      uploadId: 'up-parallel-parts',
      blockSize: 16,
      partBlockCount: 2,
      partConcurrency: 3,
    ).timeout(const Duration(seconds: 3));

    expect(gateway.maxActive, greaterThan(1));
    expect(result.parts, hasLength(13));
    expect(result.parts.map((p) => p.partNumber),
        [for (var i = 1; i <= 13; i++) i]);
    expect(
      result.parts.map((p) => p.offset),
      [for (var i = 0; i < 13; i++) i * 2 * (16 + cipherBlockOverhead)],
    );
    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: harness.gateway,
    );
    expect(back, plain);
  });

  test('resume rejects a corrupt existing part instead of trusting it',
      () async {
    final harness = await _harness();
    final plain = _patternBytes(300, 71);
    final file = _writeSource(harness.root, plain);
    const totalBlocks = 19;
    const partCount = 10;
    final corrupt = _cipherPart(plain, totalBlocks, 16, 0, 2);
    corrupt[corrupt.length - 1] ^= 0xff;
    await harness.gateway.sendPart('up-corrupt', 1, partCount, corrupt);
    final gateway = _CountingGateway(harness.gateway);

    await expectLater(
      _upload(
        file: file,
        size: 300,
        gateway: gateway,
        uploadId: 'up-corrupt',
        blockSize: 16,
        partBlockCount: 2,
      ),
      throwsA(isA<GatewayFailure>()),
    );
    expect(gateway.sentParts, isEmpty);
  });

  test('resume rejects an existing part with wrong size geometry', () async {
    final harness = await _harness();
    final plain = _patternBytes(300, 73);
    final file = _writeSource(harness.root, plain);
    const totalBlocks = 19;
    const partCount = 10;
    await harness.gateway.sendPart(
      'up-short-existing',
      1,
      partCount,
      _cipherPart(plain, totalBlocks, 16, 0, 1),
    );
    final gateway = _CountingGateway(harness.gateway);

    await expectLater(
      _upload(
        file: file,
        size: 300,
        gateway: gateway,
        uploadId: 'up-short-existing',
        blockSize: 16,
        partBlockCount: 2,
      ),
      throwsA(isA<GatewayFailure>()),
    );
    expect(gateway.sentParts, isEmpty);
  });

  test('fresh upload skips part lookup and resume lists existing parts',
      () async {
    final harness = await _harness();
    final plain = _patternBytes(120, 9);
    final file = _writeSource(harness.root, plain);
    final gateway = _CountingListGateway(harness.gateway);
    String? reported;
    final fresh = await _upload(
      file: file,
      size: plain.length,
      gateway: gateway,
      uploadId: 'up-fresh-skip',
      blockSize: 16,
      partBlockCount: 2,
      skipPartLookupIfFresh: true,
      onDedupHash: (hash) async => reported = hash,
    );
    expect(reported, fresh.version.dedupHash);
    expect(gateway.listCalls, 0);

    final resumed = await _upload(
      file: file,
      size: plain.length,
      gateway: gateway,
      uploadId: 'up-fresh-skip',
      blockSize: 16,
      partBlockCount: 2,
      dedupHash: fresh.version.dedupHash,
      skipPartLookupIfFresh: true,
    );
    expect(gateway.listCalls, 1);
    expect(resumed.parts, hasLength(fresh.parts.length));
    expect(resumed.parts.map((p) => p.remoteFileId),
        fresh.parts.map((p) => p.remoteFileId));
  });
}
