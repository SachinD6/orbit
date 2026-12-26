import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_cipher.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_crypto/crypto_worker.dart';
import 'package:path/path.dart' as p;

Uint8List _bytes(int length, [int seed = 17]) => Uint8List.fromList(
      List<int>.generate(length, (i) => (i * 31 + seed) % 256),
    );

Uint8List _sealThumb({
  required Uint8List key,
  required Uint8List aad,
  required List<int> color,
  required Uint8List jpeg,
  int nonceSeed = 5,
}) {
  final nonce = _bytes(24, nonceSeed);
  final plain = Uint8List(3 + jpeg.length)
    ..setAll(0, color)
    ..setAll(3, jpeg);
  final sealed = defaultBlockCipher.seal(
    key: key,
    nonce: nonce,
    aad: aad,
    plaintext: plain,
  );
  return Uint8List(nonce.length + sealed.length)
    ..setAll(0, nonce)
    ..setAll(nonce.length, sealed);
}

Uint8List _expectedCipher(
  Uint8List key,
  Uint8List plain,
  int blockSize,
) {
  final chunks = chunkPlaintext(plain, blockSize);
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < chunks.length; i++) {
    out.add(encryptBlock(key, i, chunks.length, chunks[i]));
  }
  return out.takeBytes();
}

void main() {
  group('CryptoWorker pool', () {
    late CryptoWorker pool;
    late Directory tempDir;

    setUp(() {
      pool = CryptoWorker.forTesting(forceIsolate: true, poolSize: 4);
      tempDir = Directory.systemTemp.createTempSync('orbit-crypto-pool-');
    });

    tearDown(() async {
      await pool.dispose();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('validates poolSize and clamps defaultPoolSize to [2, 4]', () {
      expect(CryptoWorker.defaultPoolSize, inInclusiveRange(2, 4));
      expect(pool.poolSize, 4);
      expect(pool.spawnedWorkerCount, 0);
      expect(
        () => CryptoWorker.forTesting(poolSize: 0),
        throwsArgumentError,
      );
      expect(
        () => CryptoWorker.forTesting(poolSize: -2),
        throwsArgumentError,
      );
    });

    test(
        'dispatches 16 concurrent encrypt/decrypt calls across multiple workers',
        () async {
      final key = _bytes(32, 11);
      const blockSize = 64 * 1024;
      const chunkCount = 16;
      final inputs = [
        for (var i = 0; i < chunkCount; i++) _bytes(256 * 1024, i * 13 + 3),
      ];
      final expectedCiphers = [
        for (final plain in inputs) _expectedCipher(key, plain, blockSize),
      ];

      final stopwatch = Stopwatch()..start();
      final ciphers = await Future.wait([
        for (final plain in inputs)
          pool.encryptPartBlocks(
            fileKey: key,
            firstBlockIndex: 0,
            totalBlocks: totalBlocksFor(plain.length, blockSize),
            blockSize: blockSize,
            plaintext: plain,
          ),
      ]);
      expect(pool.spawnedWorkerCount, inInclusiveRange(2, 4));

      final decryptedRuns = await Future.wait([
        for (var i = 0; i < chunkCount; i++)
          pool.decryptContiguousRun(
            fileKey: key,
            firstBlockIndex: 0,
            blockCount: totalBlocksFor(inputs[i].length, blockSize),
            totalBlocks: totalBlocksFor(inputs[i].length, blockSize),
            blockSize: blockSize,
            fileSize: inputs[i].length,
            cipherBytes: ciphers[i],
          ),
      ]);
      stopwatch.stop();

      final totalPlainBytes =
          inputs.fold<int>(0, (sum, bytes) => sum + bytes.length) * 2;
      final mb = totalPlainBytes / (1024 * 1024);
      final seconds = stopwatch.elapsedMicroseconds / 1e6;
      final mbPerSec = seconds > 0 ? mb / seconds : 0;
      // ignore: avoid_print
      print(
        'bench crypto_pool workers=${pool.spawnedWorkerCount} '
        'bytes=${totalPlainBytes}B elapsed=${stopwatch.elapsedMilliseconds}ms '
        '${mbPerSec.toStringAsFixed(1)} MB/s',
      );

      for (var i = 0; i < chunkCount; i++) {
        expect(ciphers[i], expectedCiphers[i]);
        final joined = BytesBuilder(copy: false);
        for (final block in decryptedRuns[i]) {
          joined.add(block);
        }
        expect(joined.takeBytes(), inputs[i]);
      }
    });

    test(
        'readAndDecryptThumbnail handles hit, fallback, missing, wrong key, and tamper',
        () async {
      final key = _bytes(32, 23);
      final wrongKey = _bytes(32, 99);
      final aad = Uint8List.fromList(utf8.encode('orbit-thumb-v1-test'));
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ..._bytes(80)]);
      final fallbackJpeg =
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ..._bytes(60, 77)]);

      final primary = File(p.join(tempDir.path, 'ab', 'primary.thumb'));
      final fallback = File(p.join(tempDir.path, 'fallback.thumb'));
      final missing = File(p.join(tempDir.path, 'missing.thumb'));

      // Both missing.
      expect(
        await pool.readAndDecryptThumbnail(
          primaryPath: primary.path,
          fallbackPath: fallback.path,
          key: key,
          aad: aad,
        ),
        isNull,
      );

      // Legacy fallback hit when primary is absent.
      fallback.writeAsBytesSync(
        _sealThumb(
          key: key,
          aad: aad,
          color: const [10, 20, 30],
          jpeg: fallbackJpeg,
          nonceSeed: 12,
        ),
      );
      final fromFallback = await pool.readAndDecryptThumbnail(
        primaryPath: primary.path,
        fallbackPath: fallback.path,
        key: key,
        aad: aad,
      );
      expect(fromFallback, isNotNull);
      expect(fromFallback!.color, [10, 20, 30]);
      expect(fromFallback.jpegBytes, fallbackJpeg);

      // Primary hit takes precedence over fallback.
      primary.parent.createSync(recursive: true);
      final sealedPrimary = _sealThumb(
        key: key,
        aad: aad,
        color: const [40, 50, 60],
        jpeg: jpeg,
        nonceSeed: 18,
      );
      primary.writeAsBytesSync(sealedPrimary);
      final fromPrimary = await pool.readAndDecryptThumbnail(
        primaryPath: primary.path,
        fallbackPath: fallback.path,
        key: key,
        aad: aad,
      );
      expect(fromPrimary, isNotNull);
      expect(fromPrimary!.color, [40, 50, 60]);
      expect(fromPrimary.jpegBytes, jpeg);

      // Wrong key returns null.
      expect(
        await pool.readAndDecryptThumbnail(
          primaryPath: primary.path,
          fallbackPath: fallback.path,
          key: wrongKey,
          aad: aad,
        ),
        isNull,
      );

      // Wrong AAD returns null.
      expect(
        await pool.readAndDecryptThumbnail(
          primaryPath: primary.path,
          fallbackPath: fallback.path,
          key: key,
          aad: Uint8List.fromList(utf8.encode('other-aad')),
        ),
        isNull,
      );

      // Tampered primary returns null (does not fall back to stale legacy file).
      final tampered = Uint8List.fromList(sealedPrimary);
      tampered[tampered.length - 1] ^= 0xFF;
      primary.writeAsBytesSync(tampered);
      expect(
        await pool.readAndDecryptThumbnail(
          primaryPath: primary.path,
          fallbackPath: fallback.path,
          key: key,
          aad: aad,
        ),
        isNull,
      );

      // Truncated file returns null.
      primary.writeAsBytesSync(Uint8List(10));
      expect(
        await pool.readAndDecryptThumbnail(
          primaryPath: primary.path,
          fallbackPath: missing.path,
          key: key,
          aad: aad,
        ),
        isNull,
      );
    });

    test(
        'encryptPlaintextFileToCipherFile handles empty, single, multi-block, and cleans up temp on failure',
        () async {
      final key = _bytes(32, 37);
      const blockSize = 64;

      // Empty file.
      final emptySrc = File(p.join(tempDir.path, 'empty.bin'))
        ..writeAsBytesSync(const <int>[]);
      final emptyDst = File(p.join(tempDir.path, 'nested', 'empty.enc'));
      await pool.encryptPlaintextFileToCipherFile(
        sourcePath: emptySrc.path,
        destinationPath: emptyDst.path,
        fileKey: key,
        blockSize: blockSize,
        totalBlocks: 1,
      );
      expect(
        emptyDst.readAsBytesSync(),
        encryptBlock(key, 0, 1, Uint8List(0)),
      );
      expect(File('${emptyDst.path}.tmp').existsSync(), isFalse);

      // Single block.
      final singlePlain = _bytes(40, 41);
      final singleSrc = File(p.join(tempDir.path, 'single.bin'))
        ..writeAsBytesSync(singlePlain);
      final singleDst = File(p.join(tempDir.path, 'single.enc'));
      await pool.encryptPlaintextFileToCipherFile(
        sourcePath: singleSrc.path,
        destinationPath: singleDst.path,
        fileKey: key,
        blockSize: blockSize,
        totalBlocks: 1,
      );
      expect(
        singleDst.readAsBytesSync(),
        encryptBlock(key, 0, 1, singlePlain),
      );

      // Multi-block non-aligned.
      final multiPlain = _bytes(blockSize * 4 + 19, 53);
      final multiSrc = File(p.join(tempDir.path, 'multi.bin'))
        ..writeAsBytesSync(multiPlain);
      final multiDst = File(p.join(tempDir.path, 'multi.enc'));
      await pool.encryptPlaintextFileToCipherFile(
        sourcePath: multiSrc.path,
        destinationPath: multiDst.path,
        fileKey: key,
        blockSize: blockSize,
        totalBlocks: totalBlocksFor(multiPlain.length, blockSize),
      );
      expect(
        multiDst.readAsBytesSync(),
        _expectedCipher(key, multiPlain, blockSize),
      );
      expect(File('${multiDst.path}.tmp').existsSync(), isFalse);

      // Failure cleans up .tmp and leaves destination absent.
      final failDst = File(p.join(tempDir.path, 'fail.enc'));
      await expectLater(
        pool.encryptPlaintextFileToCipherFile(
          sourcePath: multiSrc.path,
          destinationPath: failDst.path,
          fileKey: key,
          blockSize: blockSize,
          totalBlocks: 1,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(failDst.existsSync(), isFalse);
      expect(File('${failDst.path}.tmp').existsSync(), isFalse);

      // Invalid key length throws.
      await expectLater(
        pool.encryptPlaintextFileToCipherFile(
          sourcePath: singleSrc.path,
          destinationPath: failDst.path,
          fileKey: Uint8List(16),
          blockSize: blockSize,
          totalBlocks: 1,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(File('${failDst.path}.tmp').existsSync(), isFalse);
    });

    test('dispose tears down all workers and subsequent calls respawn cleanly',
        () async {
      final key = _bytes(32, 67);
      const blockSize = 32;
      final plain = _bytes(128, 71);

      final before = await pool.encryptPartBlocks(
        fileKey: key,
        firstBlockIndex: 0,
        totalBlocks: totalBlocksFor(plain.length, blockSize),
        blockSize: blockSize,
        plaintext: plain,
      );
      expect(pool.spawnedWorkerCount, 1);

      await pool.dispose();
      expect(pool.spawnedWorkerCount, 0);

      final after = await pool.encryptPartBlocks(
        fileKey: key,
        firstBlockIndex: 0,
        totalBlocks: totalBlocksFor(plain.length, blockSize),
        blockSize: blockSize,
        plaintext: plain,
      );
      expect(pool.spawnedWorkerCount, 1);
      expect(after, before);
      expect(after, _expectedCipher(key, plain, blockSize));
    });
  });
}
