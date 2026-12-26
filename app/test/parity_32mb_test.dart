import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/streaming_upload.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/parity.dart';
import 'package:orbit/vault/parity_collector.dart';
import 'package:path/path.dart' as p;

Uint8List _deterministicBytes(int length, int seed) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = (i * 37 + seed * 13 + (i >> 8)) & 0xff;
  }
  return out;
}

class _MapGateway implements TelegramGateway {
  _MapGateway(this._parts);

  final Map<String, Uint8List> _parts;
  int downloadCalls = 0;

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) async {
    downloadCalls++;
    final bytes = _parts[remoteFileId]!;
    return Uint8List.fromList(bytes.sublist(offset, offset + limit));
  }

  @override
  Future<String> createVaultChannel() => throw UnimplementedError();

  @override
  Future<int> captionLengthMax() => throw UnimplementedError();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      throw UnimplementedError();

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      throw UnimplementedError();
}

class _CountingListGateway implements TelegramGateway {
  _CountingListGateway(this.inner);

  final TelegramGateway inner;
  int listCalls = 0;
  final List<int> sentParts = [];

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
  ) {
    sentParts.add(partNumber);
    return inner.sendPart(uploadId, partNumber, partCount, bytes);
  }
}

void main() {
  test(
      'streamed 1 MiB-slice parity matches direct ReedSolomon bit-for-bit and '
      'recovers a missing part', () async {
    const shardSize = 5 * 1024 * 1024;
    expect(
        shardSize, greaterThan(ParityCollection.streamedShardThresholdBytes));
    const tailSize = 1234567; // Shorter and unaligned to 1 MiB.
    final partBytes = <Uint8List>[
      _deterministicBytes(shardSize, 1),
      _deterministicBytes(shardSize, 2),
      _deterministicBytes(shardSize, 3),
      _deterministicBytes(tailSize, 4),
    ];
    final sortedParts = <PartRef>[
      for (var i = 0; i < partBytes.length; i++)
        PartRef(
          versionId: 'version-streamed',
          partNumber: i + 1,
          chatId: 'chat',
          messageId: i + 1,
          remoteFileId: 'remote-${i + 1}',
          remoteUniqueId: 'unique-${i + 1}',
          offset: i * shardSize,
          size: partBytes[i].length,
          blockCount: 1,
        ),
    ];

    final root = Directory.systemTemp.createTempSync('orbit-parity-streamed-');
    addTearDown(() => root.deleteSync(recursive: true));
    final collection = ParityCollection(
      root: root,
      versionId: 'version-streamed',
      partCount: 4,
      shardSize: shardSize,
      totalSize: 3 * shardSize + tailSize,
    );
    final gateway = _MapGateway({
      for (var i = 0; i < partBytes.length; i++)
        'remote-${i + 1}': partBytes[i],
    });

    // Feed out of order (2, 3, 4, 1) to exercise disk spilling & reorder.
    for (final partNumber in [2, 3, 4, 1]) {
      final pending = collection.addPart(partNumber, partBytes[partNumber - 1]);
      if (pending != null) await pending;
    }
    final result = await collection.finish(
      gateway: gateway,
      sortedParts: sortedParts,
    );

    expect(gateway.downloadCalls, 0);
    expect(result.shardPaths, hasLength(parityShardCount));
    final parityDir =
        Directory(p.join(root.path, 'parity', 'version-streamed'));
    final leftoverTemp = parityDir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('.stripe-part-'))
        .toList();
    expect(leftoverTemp, isEmpty);

    final directShards = [
      for (final bytes in partBytes)
        bytes.length == shardSize ? bytes : padToShardSize(bytes, shardSize),
    ];
    final expectedParity =
        const ReedSolomon().encode(directShards, parityShardCount);
    final actualParity = [
      for (final relative in result.shardPaths)
        File(p.join(root.path, relative)).readAsBytesSync(),
    ];
    for (var i = 0; i < parityShardCount; i++) {
      expect(actualParity[i], expectedParity[i]);
    }

    // Lose part 2 and verify exact byte-for-byte recovery.
    final decoded = const ReedSolomon().decode(
      {
        0: directShards[0],
        2: directShards[2],
        3: directShards[3],
        4: actualParity[0],
        5: actualParity[1],
      },
      parityGroupSize,
      parityGroupSize + parityShardCount,
      shardSize,
    );
    expect(decoded[1], partBytes[1]);
  });

  test('discard removes spilled .stripe-part-*.tmp files', () async {
    const shardSize = 5 * 1024 * 1024;
    final root = Directory.systemTemp.createTempSync('orbit-parity-discard-');
    addTearDown(() => root.deleteSync(recursive: true));
    final collection = ParityCollection(
      root: root,
      versionId: 'version-discard',
      partCount: 4,
      shardSize: shardSize,
      totalSize: 4 * shardSize,
    );

    final w1 = collection.addPart(1, _deterministicBytes(shardSize, 10));
    final w2 = collection.addPart(2, _deterministicBytes(shardSize, 11));
    await Future.wait([if (w1 != null) w1, if (w2 != null) w2]);

    final parityDir = Directory(p.join(root.path, 'parity', 'version-discard'));
    final spilled = parityDir
        .listSync()
        .whereType<File>()
        .map((f) => p.basename(f.path))
        .toSet();
    expect(spilled, {'.stripe-part-1.tmp', '.stripe-part-2.tmp'});

    await collection.discard();
    expect(parityDir.existsSync(), isFalse);
  });

  test(
      'uploadPreEncryptedFile supports skipPartLookup and resumes existing '
      'parts without re-encrypting', () async {
    final root = Directory.systemTemp.createTempSync('orbit-preenc-');
    addTearDown(() => root.deleteSync(recursive: true));
    final dataDir = Directory(p.join(root.path, 'data'))
      ..createSync(recursive: true);
    final localGateway = await LocalGateway.open(dataDir);
    final gateway = _CountingListGateway(localGateway);

    final masterKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 5));
    final fileKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 40));
    final wrappingKey = deriveOrbitKey(masterKey, 'filewrap');
    final dedupSecret = deriveOrbitKey(masterKey, 'dedup');
    const blockSize = 64;
    const partBlockCount = 2;
    final plain = _deterministicBytes(300, 9);
    final hash = dedupHash(dedupSecret, plain);
    final blocks = chunkPlaintext(plain, blockSize);
    final encrypted = BytesBuilder(copy: false);
    for (var i = 0; i < blocks.length; i++) {
      encrypted.add(encryptBlock(fileKey, i, blocks.length, blocks[i]));
    }
    final encryptedBytes = encrypted.takeBytes();
    final encryptedFile = File(p.join(root.path, 'preenc.bin'))
      ..writeAsBytesSync(encryptedBytes, flush: true);

    var tick = 0;
    HybridClock clock() {
      tick++;
      return HybridClock(
        physicalMillis: 1700000000000 + tick,
        counter: tick,
        deviceId: 'preenc-test',
      );
    }

    final fresh = await uploadPreEncryptedFile(
      encryptedFile: encryptedFile,
      plainSize: plain.length,
      fileKey: fileKey,
      wrappingKey: wrappingKey,
      dedupHash: hash,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      uploadId: 'up-preenc-fresh',
      nodeId: 'node-preenc',
      skipPartLookup: true,
      gateway: gateway,
      clockFactory: clock,
      partConcurrency: 2,
    );
    expect(gateway.listCalls, 0);
    expect(gateway.sentParts.toSet(), {1, 2, 3});
    final roundTrip = await reassemble(
      parts: fresh.parts,
      version: fresh.version,
      fileKey: fileKey,
      gateway: localGateway,
    );
    expect(roundTrip, plain);

    // Resume into a second uploadId where part 1 is already present.
    const part1Len = 2 * (blockSize + cipherBlockOverhead);
    await localGateway.sendPart(
      'up-preenc-resume',
      1,
      3,
      Uint8List.sublistView(encryptedBytes, 0, part1Len),
    );
    gateway.sentParts.clear();
    final resumed = await uploadPreEncryptedFile(
      encryptedFile: encryptedFile,
      plainSize: plain.length,
      fileKey: fileKey,
      wrappingKey: wrappingKey,
      dedupHash: hash,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      uploadId: 'up-preenc-resume',
      nodeId: 'node-preenc',
      gateway: gateway,
      clockFactory: clock,
      partConcurrency: 2,
    );
    expect(gateway.listCalls, 1);
    expect(gateway.sentParts.toSet(), {2, 3});
    expect(
      await reassemble(
        parts: resumed.parts,
        version: resumed.version,
        fileKey: fileKey,
        gateway: localGateway,
      ),
      plain,
    );

    // Also verify skipPartLookup on uploadFileStreaming even with dedupHash set.
    final plainFile = File(p.join(root.path, 'plain.bin'))
      ..writeAsBytesSync(plain, flush: true);
    final listBefore = gateway.listCalls;
    await uploadFileStreaming(
      file: plainFile,
      size: plain.length,
      fileKey: fileKey,
      wrappingKey: wrappingKey,
      dedupSecret: dedupSecret,
      dedupHash: hash,
      blockSize: blockSize,
      partBlockCount: partBlockCount,
      uploadId: 'up-stream-skip',
      nodeId: 'node-stream',
      skipPartLookup: true,
      gateway: gateway,
      clockFactory: clock,
    );
    expect(gateway.listCalls, listBefore);
  });
}
