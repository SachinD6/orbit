import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_crypto/crypto_worker.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/transfers/transfer_queue.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

Uint8List _patternBytes(int length, int seed) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = (seed + i * 37 + (i >> 8)) & 0xFF;
  }
  return out;
}

Uint8List _minimalPngBytes() => Uint8List.fromList(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);

String _hexId(int value) => value.toRadixString(16).padLeft(32, '0');

class _SpyGateway implements TelegramGateway {
  _SpyGateway(this.inner);

  final TelegramGateway inner;
  Completer<void>? sendGate;
  int listPartRefsCalls = 0;
  final Map<String, int> listCallsByUpload = <String, int>{};
  int acceptedSends = 0;
  final List<(String uploadId, int partNumber)> sentParts = [];
  final Set<String> duplicateParts = <String>{};
  final Set<String> _seenPartKeys = <String>{};

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) {
    listPartRefsCalls++;
    listCallsByUpload[uploadId] = (listCallsByUpload[uploadId] ?? 0) + 1;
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
  ) async {
    final gate = sendGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    final key = '$uploadId:$partNumber';
    if (!_seenPartKeys.add(key)) {
      duplicateParts.add(key);
    }
    sentParts.add((uploadId, partNumber));
    final ref = await inner.sendPart(uploadId, partNumber, partCount, bytes);
    acceptedSends++;
    return ref;
  }
}

class _Harness {
  _Harness({
    required this.root,
    required this.appDir,
    required this.dataDir,
    required this.stagingRoot,
    required this.db,
    required this.gateway,
    required this.metadataGateway,
    required this.session,
    required this.vault,
    required this.clock,
  });

  final Directory root;
  final Directory appDir;
  final Directory dataDir;
  final Directory stagingRoot;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final LocalMetadataGateway metadataGateway;
  final VaultSession session;
  final VaultService vault;
  final HybridClock Function() clock;

  TransferQueue queue(
    TelegramGateway gatewayOverride, {
    bool localFirstIngest = true,
    int? bundleThresholdBytes = 4 * 1024 * 1024,
    int bundleMaxBytes = 32 * 1024 * 1024,
    Duration bundleIdleDelay = const Duration(hours: 1),
    int maxConcurrentJobs = 4,
    int partConcurrency = 2,
  }) =>
      TransferQueue(
        db: db,
        vault: vault,
        gateway: gatewayOverride,
        stagingRoot: stagingRoot,
        session: session,
        sleep: (_) async {},
        clockFactory: clock,
        localFirstIngest: localFirstIngest,
        bundleThresholdBytes: bundleThresholdBytes,
        bundleMaxBytes: bundleMaxBytes,
        bundleIdleDelay: bundleIdleDelay,
        maxConcurrentJobs: maxConcurrentJobs,
        partConcurrency: partConcurrency,
      );
}

Future<_Harness> _openHarness() async {
  final root = Directory.systemTemp.createTempSync('orbit-two-stage-');
  addTearDown(() => root.deleteSync(recursive: true));
  final appDir = Directory(p.join(root.path, 'app'))
    ..createSync(recursive: true);
  final dataDir = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final stagingRoot = Directory(p.join(root.path, 'staging'))
    ..createSync(recursive: true);
  final gateway = await LocalGateway.open(dataDir);
  final metadataGateway = LocalMetadataGateway(dataDir);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (i) => i + 3)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'two-stage-test',
    );
  }

  final vault = VaultService(
    db: db,
    gateway: gateway,
    metadataGateway: metadataGateway,
    session: session,
    clockFactory: clock,
    appDirectory: appDir,
    stagingDirectory: stagingRoot,
  );
  return _Harness(
    root: root,
    appDir: appDir,
    dataDir: dataDir,
    stagingRoot: stagingRoot,
    db: db,
    gateway: gateway,
    metadataGateway: metadataGateway,
    session: session,
    vault: vault,
    clock: clock,
  );
}

UploadJob _decodeJob(JobRow row) =>
    UploadJob.fromJson(jsonDecode(row.payload) as Map<String, dynamic>);

Future<List<JobRow>> _waitForAll(
  OrbitDatabase db,
  List<String> jobIds,
  bool Function(JobRow row) predicate, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final rows = <JobRow>[];
    var done = true;
    for (final id in jobIds) {
      final row = await db.jobById(id);
      if (row == null || !predicate(row)) {
        done = false;
        break;
      }
      rows.add(row);
    }
    if (done) return rows;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  final summary = [
    for (final id in jobIds)
      await db.jobById(id).then(
            (row) => row == null
                ? '$id:missing'
                : '$id:state=${JobState.values[row.state].name},'
                    'stage=${_decodeJob(row).stage.name},'
                    'staging=${row.staging},'
                    'err=${_decodeJob(row).error}',
          ),
  ];
  fail('Timed out waiting for jobs: ${summary.join(' | ')}');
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

void main() {
  test(
      'Stage 1 makes images and >4 MiB video visible, readable, and streamable '
      'before gateway accepts an upload', () async {
    final harness = await _openHarness();
    final gate = Completer<void>();
    final spy = _SpyGateway(harness.gateway)..sendGate = gate;
    final queue = harness.queue(spy, localFirstIngest: true);
    addTearDown(queue.dispose);

    final img1Bytes = _minimalPngBytes();
    final img2Bytes = _minimalPngBytes();
    final videoBytes = _patternBytes(5 * 1024 * 1024 + 543, 21);

    final img1 = File(p.join(harness.root.path, 'pic1.png'))
      ..writeAsBytesSync(img1Bytes);
    final img2 = File(p.join(harness.root.path, 'pic2.png'))
      ..writeAsBytesSync(img2Bytes);
    final video = File(p.join(harness.root.path, 'clip.mp4'))
      ..writeAsBytesSync(videoBytes);

    final ids = await queue.enqueueUploadBatch([
      (parentId: null, name: 'pic1.png', source: img1, moveSource: false),
      (parentId: null, name: 'pic2.png', source: img2, moveSource: false),
      (parentId: null, name: 'clip.mp4', source: video, moveSource: false),
    ]);

    final stagedRows = await _waitForAll(
      harness.db,
      ids,
      (row) {
        final job = _decodeJob(row);
        // Large (>4 MiB) non-bundled files may be picked up by Stage 2 and
        // block on spy.sendGate between polls; both stages prove Stage 1
        // finished while spy.acceptedSends stays 0.
        return !job.staging &&
            (job.stage == UploadStage.encryptedLocal ||
                job.stage == UploadStage.uploading);
      },
    );
    expect(spy.acceptedSends, 0);

    final stagedJobs = stagedRows.map(_decodeJob).toList();
    final children = await harness.vault.childrenOf(null);
    final childIds = {for (final row in children) row.id};
    expect(childIds, containsAll(stagedJobs.map((j) => j.nodeId)));

    final page = await harness.db.categoryFilesPage(null, limit: 20);
    expect(
      {for (final entry in page) entry.row.id},
      containsAll(stagedJobs.map((j) => j.nodeId)),
    );

    for (final job in stagedJobs) {
      final pending =
          File(p.join(harness.stagingRoot.path, '${job.id}.pending'));
      final cleanupDeadline = DateTime.now().add(const Duration(seconds: 2));
      while (pending.existsSync() && DateTime.now().isBefore(cleanupDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(pending.existsSync(), isFalse);
      expect(
          File(p.join(harness.stagingRoot.path, '${job.id}.enc')).existsSync(),
          isTrue);
    }

    expect(await harness.vault.readFileBytes(stagedJobs[0].nodeId), img1Bytes);
    expect(await harness.vault.readFileBytes(stagedJobs[1].nodeId), img2Bytes);
    expect(await harness.vault.readFileBytes(stagedJobs[2].nodeId), videoBytes);

    final stream = await harness.vault.openMediaStream(stagedJobs[2].nodeId);
    final range = await _httpGetRange(stream.url, 'bytes=1048576-1064959');
    await stream.stop();
    expect(range.statusCode, HttpStatus.partialContent);
    expect(range.body, videoBytes.sublist(1048576, 1064960));

    // A metadata snapshot triggered while files are local-only must exclude them.
    await harness.vault.createFolder(null, 'Synced Folder');
    final sync = MetadataSync(
      gateway: harness.metadataGateway,
      metadataKey: harness.session.metadataKey,
      snapshotKey: harness.session.snapshotKey,
      vaultId: harness.session.vaultId,
    );
    final preSnapshot = await sync.loadLatestSnapshot();
    expect(preSnapshot, isNotNull);
    final preNodeIds = {for (final node in preSnapshot!.nodes) node.id};
    for (final job in stagedJobs) {
      expect(preNodeIds, isNot(contains(job.nodeId)));
    }
    expect(
      preSnapshot.versions.any(
        (v) => v.parts.any((part) => part.chatId == pendingUploadChatId),
      ),
      isFalse,
    );

    gate.complete();
    await queue.flushBundles();
    await _waitForAll(
      harness.db,
      ids,
      (row) =>
          row.state == JobState.complete.index &&
          _decodeJob(row).stage == UploadStage.synced,
    );
    for (final job in stagedJobs) {
      expect(
          File(p.join(harness.stagingRoot.path, '${job.id}.enc')).existsSync(),
          isFalse);
      expect(
        await harness.vault.readFileBytes(job.nodeId),
        job.name == 'clip.mp4' ? videoBytes : img1Bytes,
      );
    }
  });

  test('fresh uploads make zero listPartRefs calls', () async {
    final harness = await _openHarness();
    final spy = _SpyGateway(harness.gateway);
    final queue = harness.queue(spy, localFirstIngest: true);
    addTearDown(queue.dispose);

    final small = File(p.join(harness.root.path, 'small.bin'))
      ..writeAsBytesSync(_patternBytes(128 * 1024, 1));
    final large = File(p.join(harness.root.path, 'large.bin'))
      ..writeAsBytesSync(_patternBytes(5 * 1024 * 1024, 2));

    final ids = await queue.enqueueUploadBatch(
      [
        (parentId: null, name: 'small.bin', source: small, moveSource: false),
        (parentId: null, name: 'large.bin', source: large, moveSource: false),
      ],
    );
    await _waitForAll(
      harness.db,
      ids,
      (row) =>
          row.state == JobState.complete.index ||
          (_decodeJob(row).stage == UploadStage.encryptedLocal &&
              !_decodeJob(row).staging),
    );
    await queue.flushBundles();
    await _waitForAll(
      harness.db,
      ids,
      (row) => row.state == JobState.complete.index,
    );
    expect(spy.listPartRefsCalls, 0);
  });

  test(
      'crash recovery skips re-encryption for encryptedLocal jobs and reuses '
      'existing parts for uploading jobs with zero duplicates', () async {
    final harness = await _openHarness();
    final spy = _SpyGateway(harness.gateway);

    final expectedData = <String, Uint8List>{};
    final encryptedLocalIds = <String>[];
    final uploadingIds = <String>[];
    final uploadingUploadIds = <String>[];
    final encPaths = <String>[];

    // 10 jobs in encryptedLocal: .enc present, .pending absent, uploadStarted=false.
    for (var i = 0; i < 10; i++) {
      final jobId = _hexId(0xA000 + i);
      final nodeId = _hexId(0xB000 + i);
      final uploadId = _hexId(0xC000 + i);
      final data = _patternBytes(64 * 1024 + i * 1024, 30 + i);
      expectedData[nodeId] = data;
      final fileKey = Uint8List.fromList(List<int>.filled(32, 10 + i));
      const blockSize = 32 * 1024;
      final totalBlocks = totalBlocksFor(data.length, blockSize);
      final src = File(p.join(harness.root.path, 'tmp-enc-$i.bin'))
        ..writeAsBytesSync(data);
      final encFile = File(p.join(harness.stagingRoot.path, '$jobId.enc'));
      await CryptoWorker.instance.encryptPlaintextFileToCipherFile(
        sourcePath: src.path,
        destinationPath: encFile.path,
        fileKey: fileKey,
        blockSize: blockSize,
        totalBlocks: totalBlocks,
      );
      await src.delete();
      encPaths.add(encFile.path);

      final wrapped = wrapFileKey(harness.session.filewrapKey, fileKey);
      final hash = dedupHash(harness.session.dedupKey, data);
      final clock = harness.clock();
      final version = FileVersion(
        id: 'version-$uploadId',
        nodeId: nodeId,
        size: data.length,
        blockSize: blockSize,
        partBlockCount: 4,
        totalBlocks: totalBlocks,
        wrappedFileKey: wrapped,
        dedupHash: hash,
        createdClock: clock,
      );
      await harness.vault.stageLocalEncryptedBatch([
        (
          nodeId: nodeId,
          parentId: null,
          name: 'local-$i.bin',
          version: version,
          jobId: jobId,
          clock: clock,
          plaintextForThumb: null,
        ),
      ]);
      final payload = UploadJob(
        id: jobId,
        nodeId: nodeId,
        uploadId: uploadId,
        parentId: null,
        name: 'local-$i.bin',
        size: data.length,
        blockSize: blockSize,
        partBlockCount: 4,
        totalBlocks: totalBlocks,
        wrappedFileKey: base64Encode(wrapped),
        dedupHash: hash,
        stage: UploadStage.encryptedLocal,
        uploadStarted: false,
      );
      await harness.db.saveJob(
        JobRow(
          id: jobId,
          kind: uploadJobKind,
          state: JobState.queued.index,
          payload: jsonEncode(payload.toJson()),
          attempts: 0,
          nextRunAt: 0,
          createdAt: 1000 + i,
          updatedAt: 1000 + i,
        ),
      );
      encryptedLocalIds.add(jobId);
    }

    // 3 multi-part jobs in uploading: state=active, uploadStarted=true, part 1 already stored.
    for (var i = 0; i < 3; i++) {
      final jobId = _hexId(0xD000 + i);
      final nodeId = _hexId(0xE000 + i);
      final uploadId = _hexId(0xF000 + i);
      const blockSize = 16 * 1024;
      const partBlockCount = 2; // 32 KiB per part -> 3 parts total
      final data = _patternBytes(80 * 1024 + i * 512, 80 + i);
      expectedData[nodeId] = data;
      final fileKey = Uint8List.fromList(List<int>.filled(32, 50 + i));
      final totalBlocks = totalBlocksFor(data.length, blockSize);
      final src = File(p.join(harness.root.path, 'tmp-up-$i.bin'))
        ..writeAsBytesSync(data);
      final encFile = File(p.join(harness.stagingRoot.path, '$jobId.enc'));
      await CryptoWorker.instance.encryptPlaintextFileToCipherFile(
        sourcePath: src.path,
        destinationPath: encFile.path,
        fileKey: fileKey,
        blockSize: blockSize,
        totalBlocks: totalBlocks,
      );
      await src.delete();
      encPaths.add(encFile.path);

      // Pre-upload part 1 directly to the gateway to simulate a mid-upload crash.
      const part1Len = 2 * (blockSize + cipherBlockOverhead);
      final raf = await encFile.open();
      final part1Bytes = await raf.read(part1Len);
      await raf.close();
      await harness.gateway.sendPart(uploadId, 1, 3, part1Bytes);

      final wrapped = wrapFileKey(harness.session.filewrapKey, fileKey);
      final hash = dedupHash(harness.session.dedupKey, data);
      final clock = harness.clock();
      final version = FileVersion(
        id: 'version-$uploadId',
        nodeId: nodeId,
        size: data.length,
        blockSize: blockSize,
        partBlockCount: partBlockCount,
        totalBlocks: totalBlocks,
        wrappedFileKey: wrapped,
        dedupHash: hash,
        createdClock: clock,
      );
      await harness.vault.stageLocalEncryptedBatch([
        (
          nodeId: nodeId,
          parentId: null,
          name: 'uploading-$i.bin',
          version: version,
          jobId: jobId,
          clock: clock,
          plaintextForThumb: null,
        ),
      ]);
      final payload = UploadJob(
        id: jobId,
        nodeId: nodeId,
        uploadId: uploadId,
        parentId: null,
        name: 'uploading-$i.bin',
        size: data.length,
        blockSize: blockSize,
        partBlockCount: partBlockCount,
        totalBlocks: totalBlocks,
        wrappedFileKey: base64Encode(wrapped),
        dedupHash: hash,
        partsDone: 1,
        bytesDone: part1Len,
        stage: UploadStage.uploading,
        uploadStarted: true,
      );
      await harness.db.saveJob(
        JobRow(
          id: jobId,
          kind: uploadJobKind,
          state: JobState.active.index,
          payload: jsonEncode(payload.toJson()),
          attempts: 0,
          nextRunAt: 0,
          createdAt: 2000 + i,
          updatedAt: 2000 + i,
        ),
      );
      uploadingIds.add(jobId);
      uploadingUploadIds.add(uploadId);
    }

    final allIds = [...encryptedLocalIds, ...uploadingIds];
    final restarted = harness.queue(spy, localFirstIngest: true);
    addTearDown(restarted.dispose);
    await restarted.start();

    await _waitForAll(
      harness.db,
      allIds,
      (row) =>
          row.state == JobState.complete.index &&
          _decodeJob(row).stage == UploadStage.synced,
    );

    // 10 encryptedLocal jobs made 0 listPartRefs calls and never re-encrypted (.pending absent).
    for (var i = 0; i < 10; i++) {
      final uploadId = _hexId(0xC000 + i);
      expect(spy.listCallsByUpload[uploadId] ?? 0, 0);
    }
    // 3 uploading jobs called listPartRefs, reused part 1, and sent only parts 2 & 3.
    for (final uploadId in uploadingUploadIds) {
      expect(spy.listCallsByUpload[uploadId], 1);
      final sentForUpload = [
        for (final entry in spy.sentParts)
          if (entry.$1 == uploadId) entry.$2,
      ]..sort();
      expect(sentForUpload, [2, 3]);
    }
    expect(spy.duplicateParts, isEmpty);

    for (final path in encPaths) {
      expect(File(path).existsSync(), isFalse);
    }
    for (final entry in expectedData.entries) {
      expect(await harness.vault.readFileBytes(entry.key), entry.value);
    }

    await harness.vault.flushPendingSnapshot();
    final sync = MetadataSync(
      gateway: harness.metadataGateway,
      metadataKey: harness.session.metadataKey,
      snapshotKey: harness.session.snapshotKey,
      vaultId: harness.session.vaultId,
    );
    final snapshot = await sync.loadLatestSnapshot();
    expect(snapshot, isNotNull);
    final snapshotNodeIds = {for (final node in snapshot!.nodes) node.id};
    expect(snapshotNodeIds, containsAll(expectedData.keys));
    expect(
      snapshot.versions.any(
        (v) => v.parts.any((part) => part.chatId == pendingUploadChatId),
      ),
      isFalse,
    );
  });

  test('local-first bundling packs 5 images into 1 bundle part in place',
      () async {
    final harness = await _openHarness();
    final spy = _SpyGateway(harness.gateway);
    final queue = harness.queue(
      spy,
      localFirstIngest: true,
      bundleThresholdBytes: 4 * 1024 * 1024,
      bundleMaxBytes: 32 * 1024 * 1024,
      bundleIdleDelay: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    final payloads = <String, Uint8List>{};
    final batch =
        <({String? parentId, String name, File source, bool moveSource})>[];
    for (var i = 0; i < 5; i++) {
      final bytes = Uint8List.fromList([
        ..._minimalPngBytes(),
        ..._patternBytes(4096 + i * 256, 200 + i),
      ]);
      final name = 'photo-$i.png';
      final file = File(p.join(harness.root.path, name))
        ..writeAsBytesSync(bytes);
      payloads[name] = bytes;
      batch.add((parentId: null, name: name, source: file, moveSource: false));
    }

    final jobIds = await queue.enqueueUploadBatch(batch);
    final stagedRows = await _waitForAll(
      harness.db,
      jobIds,
      (row) =>
          _decodeJob(row).stage == UploadStage.encryptedLocal &&
          !row.staging!.isOdd,
    );
    expect(spy.acceptedSends, 0);

    final preNodeIds = {
      for (final row in stagedRows)
        _decodeJob(row).nodeId: _decodeJob(row).name,
    };
    final childrenBefore = await harness.vault.childrenOf(null);
    expect(
      {for (final row in childrenBefore) row.id},
      containsAll(preNodeIds.keys),
    );

    await queue.flushBundles();
    await _waitForAll(
      harness.db,
      jobIds,
      (row) =>
          row.state == JobState.complete.index &&
          _decodeJob(row).stage == UploadStage.synced,
    );

    expect(spy.acceptedSends, 1, reason: '5 small images pack into 1 bundle');
    final childrenAfter = await harness.vault.childrenOf(null);
    expect(childrenAfter, hasLength(5));
    expect(
      {for (final row in childrenAfter) row.id},
      equals(preNodeIds.keys.toSet()),
    );

    for (final entry in preNodeIds.entries) {
      final versions = await harness.db.versionsWithPartsForNodes({entry.key});
      expect(
        versions.any(
          (v) => v.parts.any((part) => part.chatId == pendingUploadChatId),
        ),
        isFalse,
      );
      expect(
          await harness.vault.readFileBytes(entry.key), payloads[entry.value]);
    }
    for (final jobId in jobIds) {
      expect(
        File(p.join(harness.stagingRoot.path, '$jobId.enc')).existsSync(),
        isFalse,
      );
    }
  });

  test('bundled upload persists computed dedupHash when job starts without one',
      () async {
    final harness = await _openHarness();
    final spy = _SpyGateway(harness.gateway);
    final queue = harness.queue(spy, localFirstIngest: false);
    addTearDown(queue.dispose);

    final data = _patternBytes(64 * 1024, 55);
    final source = File(p.join(harness.root.path, 'no-hmac.bin'))
      ..writeAsBytesSync(data);
    // moveSource skips the staging copy and fused HMAC so dedupHash starts null.
    final jobId = await queue.enqueueUpload(
      name: 'no-hmac.bin',
      source: source,
      moveSource: true,
      stageInBackground: false,
    );
    final beforeFlush = await harness.db.jobById(jobId);
    expect(beforeFlush, isNotNull);
    final queuedPayload = _decodeJob(beforeFlush!);
    expect(queuedPayload.dedupHash, isNull);
    expect(spy.acceptedSends, 0);

    await queue.flushBundles();
    final doneRows = await _waitForAll(
      harness.db,
      [jobId],
      (row) => row.state == JobState.complete.index,
    );
    final donePayload = _decodeJob(doneRows.single);
    expect(spy.acceptedSends, 1);
    expect(spy.listPartRefsCalls, 0);
    // Confirm the upload used the bundle path (uploadId != job's uploadId).
    expect(spy.sentParts, hasLength(1));
    expect(spy.sentParts.single.$1, isNot(queuedPayload.uploadId));
    final versionEntries =
        await harness.db.versionsWithPartsForNodes({donePayload.nodeId});
    expect(versionEntries, hasLength(1));
    expect(
      versionEntries.single.version.id,
      isNot('version-${queuedPayload.uploadId}'),
    );
    expect(
      donePayload.dedupHash,
      dedupHash(harness.session.dedupKey, data),
    );
  });

  test('legacy UploadJob JSON without uploadStarted defaults to true', () {
    final job = UploadJob.fromJson({
      'id': _hexId(1),
      'nodeId': _hexId(2),
      'uploadId': _hexId(3),
      'parentId': null,
      'name': 'legacy.bin',
      'size': 1024,
      'blockSize': 4096,
      'partBlockCount': 2,
      'totalBlocks': 1,
      'wrappedFileKey': base64Encode(List<int>.filled(48, 0)),
    });
    expect(job.uploadStarted, isTrue);
    expect(job.localNodeCommitted, isFalse);
    expect(job.toJson()['uploadStarted'], isTrue);
    final committed = job.copyWith(
      stage: UploadStage.encryptedLocal,
      localNodeCommitted: true,
    );
    final uploading = committed.copyWith(stage: UploadStage.uploading);
    final roundTripped = UploadJob.fromJson(uploading.toJson());
    expect(roundTripped.localNodeCommitted, isTrue);
  });

  test('Stage-1 job requeued across freezeForMigration resumes after thaw',
      () async {
    final harness = await _openHarness();
    final queue = harness.queue(harness.gateway, localFirstIngest: true);
    addTearDown(queue.dispose);

    final bytes = _patternBytes(64 * 1024, 91);
    final src = File(p.join(harness.root.path, 'freeze-stage1.bin'))
      ..writeAsBytesSync(bytes);
    await queue.start();
    await queue.freezeForMigration();
    final jobId = await queue.enqueueUpload(
      name: 'freeze-stage1.bin',
      source: src,
      stageInBackground: true,
    );
    queue.thaw();
    await _waitForAll(
      harness.db,
      [jobId],
      (row) =>
          !_decodeJob(row).staging &&
          (_decodeJob(row).stage == UploadStage.encryptedLocal ||
              _decodeJob(row).stage == UploadStage.synced),
    );
    await queue.flushBundles();
    final done = await _waitForAll(
      harness.db,
      [jobId],
      (row) => row.state == JobState.complete.index,
    );
    expect(_decodeJob(done.single).stage, UploadStage.synced);
    expect(
      await harness.vault.readFileBytes(_decodeJob(done.single).nodeId),
      bytes,
    );
  });
}
