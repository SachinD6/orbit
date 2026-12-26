import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/streaming_upload.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/streaming_server/block_source.dart';
import 'package:orbit/streaming_server/stream_server.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

Uint8List _deterministicBytes(int length, int seed) {
  final out = Uint8List(length);
  var state = (seed * 0x9E3779B1) & 0xFFFFFFFF;
  final words = Uint32List.sublistView(
    out,
    0,
    length - (length % 4),
  );
  for (var i = 0; i < words.length; i++) {
    state = (state ^ (state << 13)) & 0xFFFFFFFF;
    state = (state ^ (state >> 17)) & 0xFFFFFFFF;
    state = (state ^ (state << 5)) & 0xFFFFFFFF;
    words[i] = state;
  }
  for (var i = words.length * 4; i < length; i++) {
    out[i] = (seed + i * 31) & 0xFF;
  }
  return out;
}

String _sha256Hex(List<int> bytes) => crypto.sha256.convert(bytes).toString();

class _CountingGateway implements TelegramGateway {
  _CountingGateway(this.inner);

  final TelegramGateway inner;
  int sendCount = 0;
  final List<int> sentSizes = <int>[];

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
    sendCount++;
    sentSizes.add(bytes.length);
    return inner.sendPart(uploadId, partNumber, partCount, bytes);
  }
}

class _VaultHarness {
  _VaultHarness({
    required this.root,
    required this.db,
    required this.gateway,
    required this.session,
    required this.vault,
    required this.clock,
  });

  final Directory root;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final VaultSession session;
  final VaultService vault;
  final HybridClock Function() clock;
}

Future<_VaultHarness> _openHarness({TelegramGateway? gatewayOverride}) async {
  final root = Directory.systemTemp.createTempSync('orbit-32mb-');
  addTearDown(() => root.deleteSync(recursive: true));
  final appDir = Directory(p.join(root.path, 'app'))
    ..createSync(recursive: true);
  final dataDir = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final localGateway = await LocalGateway.open(dataDir);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (i) => i + 7)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'format-compat',
    );
  }

  final vault = VaultService(
    db: db,
    gateway: gatewayOverride ?? localGateway,
    metadataGateway: LocalMetadataGateway(dataDir),
    session: session,
    clockFactory: clock,
    appDirectory: appDir,
  );
  return _VaultHarness(
    root: root,
    db: db,
    gateway: localGateway,
    session: session,
    vault: vault,
    clock: clock,
  );
}

Future<({int statusCode, Uint8List body})> _httpGetRange(
  String url,
  String rangeHeader,
) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.rangeHeader, rangeHeader);
    final response = await request.close();
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return (statusCode: response.statusCode, body: builder.takeBytes());
  } finally {
    client.close(force: true);
  }
}

Future<String> _uploadAndFinalize({
  required _VaultHarness harness,
  required String name,
  required Uint8List bytes,
  required int partBlockCount,
  required String uploadId,
  required String nodeId,
}) async {
  final tempFile = File(p.join(harness.root.path, 'src-$uploadId.bin'));
  await tempFile.writeAsBytes(bytes);
  try {
    final result = await uploadFileStreaming(
      file: tempFile,
      size: bytes.length,
      fileKey: Uint8List.fromList(
        List<int>.generate(32, (i) => (i + uploadId.codeUnitAt(0)) & 0xFF),
      ),
      wrappingKey: harness.session.filewrapKey,
      dedupSecret: harness.session.dedupKey,
      blockSize: importBlockSize,
      partBlockCount: partBlockCount,
      uploadId: uploadId,
      nodeId: nodeId,
      skipPartLookup: true,
      gateway: harness.gateway,
      clockFactory: harness.clock,
    );
    return harness.vault.finalizeImport(
      parentId: null,
      name: name,
      version: result.version,
      parts: result.parts,
      clock: harness.clock(),
    );
  } finally {
    if (await tempFile.exists()) await tempFile.delete();
  }
}

void main() {
  test('legacy 4 MiB vault reads image, PDF, and seeks video byte-for-byte',
      () async {
    final harness = await _openHarness();
    final imageBytes = _deterministicBytes(300 * 1024, 1);
    final pdfBytes = Uint8List.fromList([
      ...utf8.encode('%PDF-1.4\n'),
      ..._deterministicBytes(600 * 1024, 2),
    ]);
    final videoBytes = _deterministicBytes(5 * 1024 * 1024 + 12345, 3);

    final imageId = await _uploadAndFinalize(
      harness: harness,
      name: 'legacy.png',
      bytes: imageBytes,
      partBlockCount: legacyImportPartBlockCount,
      uploadId: '00000000000000000000000000000001',
      nodeId: '10000000000000000000000000000001',
    );
    final pdfId = await _uploadAndFinalize(
      harness: harness,
      name: 'legacy.pdf',
      bytes: pdfBytes,
      partBlockCount: legacyImportPartBlockCount,
      uploadId: '00000000000000000000000000000002',
      nodeId: '10000000000000000000000000000002',
    );
    final videoId = await _uploadAndFinalize(
      harness: harness,
      name: 'legacy.mp4',
      bytes: videoBytes,
      partBlockCount: legacyImportPartBlockCount,
      uploadId: '00000000000000000000000000000003',
      nodeId: '10000000000000000000000000000003',
    );

    final videoVersion = await harness.db.currentVersionWithParts(videoId);
    expect(videoVersion!.version.partBlockCount, legacyImportPartBlockCount);
    expect(videoVersion.parts, hasLength(2));

    expect(await harness.vault.readFileBytes(imageId), imageBytes);
    expect(await harness.vault.readFileBytes(pdfId), pdfBytes);
    expect(await harness.vault.readFileBytes(videoId), videoBytes);

    final stream = await harness.vault.openMediaStream(videoId);
    addTearDown(stream.stop);

    final ranges = <(int, int)>[
      (0, 1023),
      (1024 * 1024, 1024 * 1024 + 65535),
      (4 * 1024 * 1024 - 4096, 4 * 1024 * 1024 + 4095),
      (videoBytes.length - 4096, videoBytes.length - 1),
    ];
    for (final (start, end) in ranges) {
      final response = await _httpGetRange(stream.url, 'bytes=$start-$end');
      expect(response.statusCode, HttpStatus.partialContent);
      expect(response.body, videoBytes.sublist(start, end + 1));
    }
  });

  test('mixed vault coexists across 4 MiB, 32 MiB, and 32 MiB bundle formats',
      () async {
    final harness = await _openHarness();
    final legacyBytes = _deterministicBytes(5 * 1024 * 1024 + 77, 11);
    final part32MbBytes = _deterministicBytes(34 * 1024 * 1024 + 321, 12);
    final bundleA = _deterministicBytes(1024 * 1024, 13);
    final bundleB = _deterministicBytes(700 * 1024, 14);
    final bundleC = _deterministicBytes(1500 * 1024, 15);

    final legacyId = await _uploadAndFinalize(
      harness: harness,
      name: 'mixed-legacy.mp4',
      bytes: legacyBytes,
      partBlockCount: legacyImportPartBlockCount,
      uploadId: '00000000000000000000000000000011',
      nodeId: '20000000000000000000000000000011',
    );
    final largeId = await _uploadAndFinalize(
      harness: harness,
      name: 'mixed-32mb.mp4',
      bytes: part32MbBytes,
      partBlockCount: importPartBlockCount,
      uploadId: '00000000000000000000000000000012',
      nodeId: '20000000000000000000000000000012',
    );

    final fA = File(p.join(harness.root.path, 'bundle-a.jpg'))
      ..writeAsBytesSync(bundleA);
    final fB = File(p.join(harness.root.path, 'bundle-b.pdf'))
      ..writeAsBytesSync(bundleB);
    final fC = File(p.join(harness.root.path, 'bundle-c.mp4'))
      ..writeAsBytesSync(bundleC);

    final bundledIds = await harness.vault.importFilesBundledFromFiles([
      (
        nodeId: null,
        parentId: null,
        name: 'bundle-a.jpg',
        file: fA,
        size: bundleA.length,
        dedupHash: null,
      ),
      (
        nodeId: null,
        parentId: null,
        name: 'bundle-b.pdf',
        file: fB,
        size: bundleB.length,
        dedupHash: null,
      ),
      (
        nodeId: null,
        parentId: null,
        name: 'bundle-c.mp4',
        file: fC,
        size: bundleC.length,
        dedupHash: null,
      ),
    ]);

    final allPage = await harness.db.categoryFilesPage(null, limit: 20);
    final listedIds = {for (final entry in allPage) entry.row.id};
    expect(listedIds, containsAll([legacyId, largeId, ...bundledIds]));

    final hits = await harness.db.searchByName('mixed');
    expect(
      {for (final row in hits) row.id},
      containsAll([legacyId, largeId]),
    );
    final bundleHits = await harness.db.searchByName('bundle');
    expect({for (final row in bundleHits) row.id}, containsAll(bundledIds));

    expect(await harness.vault.readFileBytes(legacyId), legacyBytes);
    expect(await harness.vault.readFileBytes(largeId), part32MbBytes);
    expect(await harness.vault.readFileBytes(bundledIds[0]), bundleA);
    expect(await harness.vault.readFileBytes(bundledIds[1]), bundleB);
    expect(await harness.vault.readFileBytes(bundledIds[2]), bundleC);

    for (final (nodeId, expected) in [
      (legacyId, legacyBytes),
      (largeId, part32MbBytes),
      (bundledIds[2], bundleC),
    ]) {
      final stream = await harness.vault.openMediaStream(nodeId);
      final resp = await _httpGetRange(stream.url, 'bytes=4096-12287');
      await stream.stop();
      expect(resp.statusCode, HttpStatus.partialContent);
      expect(resp.body, expected.sublist(4096, 12288));
    }
  });

  test('bundle byte-range extraction verifies 1st, 13th, and 25th members',
      () async {
    final harness = await _openHarness();
    final spy = _CountingGateway(harness.gateway);
    final memberFiles = <({
      String? nodeId,
      String? parentId,
      String name,
      File file,
      int size,
      String? dedupHash,
    })>[];
    final expectedHashes = <String>[];
    final expectedSizes = <int>[];

    for (var i = 0; i < 25; i++) {
      final size = 1048576 + i * 8192; // ~1.0 to 1.2 MiB each (< 4 MiB)
      final bytes = _deterministicBytes(size, 100 + i);
      final file = File(p.join(harness.root.path, 'small-$i.bin'));
      await file.writeAsBytes(bytes);
      expectedHashes.add(_sha256Hex(bytes));
      expectedSizes.add(size);
      memberFiles.add((
        nodeId: null,
        parentId: null,
        name: 'small-$i.bin',
        file: file,
        size: size,
        dedupHash: null,
      ));
    }

    final nodeIds = await harness.vault.importFilesBundledFromFiles(
      memberFiles,
      gateway: spy,
    );
    expect(nodeIds, hasLength(25));
    expect(spy.sendCount, 1,
        reason: '~27.5 MiB bundle fits in one 32 MiB part');

    for (final index in const [0, 12, 24]) {
      final version = await harness.db.currentVersionWithParts(nodeIds[index]);
      expect(version, isNotNull);
      final entryRow =
          await harness.db.bundleEntryForVersion(version!.version.id);
      expect(entryRow, isNotNull);
      final bundle =
          await harness.db.bundleVersionWithParts(entryRow!.bundleId);
      expect(bundle, isNotNull);
      final bundleKey = unwrapFileKey(
        harness.session.filewrapKey,
        bundle!.version.wrappedFileKey,
      );
      final source = BundledBlockSource(
        bundleParts: bundle.parts,
        bundleVersion: bundle.version,
        fileKey: bundleKey,
        gateway: harness.gateway,
        entry: BundleEntry(
          versionId: entryRow.versionId,
          bundleOffset: entryRow.bundleOffset,
          length: entryRow.length,
        ),
      );
      final out = BytesBuilder(copy: false);
      var offset = 0;
      const chunkSize = 192 * 1024;
      while (offset < expectedSizes[index]) {
        final remaining = expectedSizes[index] - offset;
        final take = remaining < chunkSize ? remaining : chunkSize;
        out.add(await source.readPlaintextRange(offset, take));
        offset += take;
      }
      expect(_sha256Hex(out.takeBytes()), expectedHashes[index]);
    }
  });

  test('loopback HTTP Range seeking on 100 MiB+ 32 MiB-part video stays <100ms',
      () async {
    final harness = await _openHarness();
    const totalSize = 100 * 1024 * 1024 + 12345;
    final videoBytes = _deterministicBytes(totalSize, 42);
    final sourceFile = File(p.join(harness.root.path, 'big-video.mp4'));
    await sourceFile.writeAsBytes(videoBytes);

    final spy = _CountingGateway(harness.gateway);
    final upload = await uploadFileStreaming(
      file: sourceFile,
      size: totalSize,
      fileKey: Uint8List.fromList(List<int>.filled(32, 9)),
      wrappingKey: harness.session.filewrapKey,
      dedupSecret: harness.session.dedupKey,
      blockSize: importBlockSize,
      partBlockCount: importPartBlockCount,
      uploadId: '00000000000000000000000000000099',
      nodeId: '99000000000000000000000000000099',
      skipPartLookup: true,
      gateway: spy,
      clockFactory: harness.clock,
    );
    await sourceFile.delete();

    expect(importPartBlockCount, 128);
    expect(upload.parts, hasLength(4));

    final server = LocalStreamServer();
    await server.start();
    addTearDown(server.stop);
    server.registerVersion(
      upload.version,
      GatewayBlockSource(
        parts: upload.parts,
        version: upload.version,
        fileKey: Uint8List.fromList(List<int>.filled(32, 9)),
        gateway: harness.gateway,
      ),
    );
    final url = server.streamUrl(upload.version.id);

    final seeks = <(String, int, int)>[
      ('head', 0, 1023),
      ('mid_part_17mb', 17 * 1024 * 1024, 17 * 1024 * 1024 + 65535),
      ('cross_32mb', 32 * 1024 * 1024 - 4096, 32 * 1024 * 1024 + 4095),
      ('cross_64mb', 64 * 1024 * 1024 - 4096, 64 * 1024 * 1024 + 4095),
      ('near_end_95mb', 95 * 1024 * 1024, 95 * 1024 * 1024 + 65535),
    ];

    for (final (label, start, end) in seeks) {
      final sw = Stopwatch()..start();
      final response = await _httpGetRange(url, 'bytes=$start-$end');
      sw.stop();
      // ignore: avoid_print
      print('bench video_seek_32mb label=$label ms=${sw.elapsedMilliseconds}');
      expect(response.statusCode, HttpStatus.partialContent);
      expect(response.body, videoBytes.sublist(start, end + 1));
      expect(sw.elapsedMilliseconds, lessThan(100));
    }
  });
}
