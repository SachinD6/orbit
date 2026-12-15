import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/streaming_server/block_source.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/transfers/transfer_queue.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

class _CountingGateway implements TelegramGateway {
  _CountingGateway(this.inner);

  final TelegramGateway inner;
  int storedSends = 0;
  final List<String> uploadIds = [];
  final Set<String> storedRemoteIds = {};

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
    final ref = await inner.sendPart(uploadId, partNumber, partCount, bytes);
    storedSends++;
    if (!uploadIds.contains(uploadId)) uploadIds.add(uploadId);
    storedRemoteIds.add(ref.remoteFileId);
    return ref;
  }
}

class _Harness {
  const _Harness({
    required this.root,
    required this.appDirectory,
    required this.dataDirectory,
    required this.stagingRoot,
    required this.db,
    required this.gateway,
    required this.session,
    required this.vault,
    required this.clock,
  });

  final Directory root;
  final Directory appDirectory;
  final Directory dataDirectory;
  final Directory stagingRoot;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final VaultSession session;
  final VaultService vault;
  final HybridClock Function() clock;

  TransferQueue queue(
    TelegramGateway gatewayOverride, {
    int? bundleThresholdBytes = 64 * 1024,
    int bundleMaxBytes = 16 * 1024 * 1024,
  }) {
    return TransferQueue(
      db: db,
      vault: vault,
      gateway: gatewayOverride,
      stagingRoot: stagingRoot,
      session: session,
      sleep: (duration) async {},
      clockFactory: clock,
      bundleThresholdBytes: bundleThresholdBytes,
      bundleMaxBytes: bundleMaxBytes,
      // Tests flush explicitly. The idle timer stays out of the way.
      bundleIdleDelay: const Duration(hours: 1),
    );
  }
}

Future<_Harness> _openHarness() async {
  final root = Directory.systemTemp.createTempSync('orbit-bundle-');
  addTearDown(() => root.deleteSync(recursive: true));
  final appDirectory = Directory(p.join(root.path, 'app'))
    ..createSync(recursive: true);
  final dataDirectory = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final gateway = await LocalGateway.open(dataDirectory);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (i) => i + 1)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'bundle-test',
    );
  }

  return _Harness(
    root: root,
    appDirectory: appDirectory,
    dataDirectory: dataDirectory,
    stagingRoot: Directory(p.join(root.path, 'staging')),
    db: db,
    gateway: gateway,
    session: session,
    vault: VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: LocalMetadataGateway(dataDirectory),
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
    ),
    clock: clock,
  );
}

Uint8List _patternBytes(int length, [int seed = 1]) => Uint8List.fromList(
      List<int>.generate(length, (i) => (i * 31 + seed) % 256),
    );

File _writeSource(_Harness harness, String name, List<int> bytes) {
  final file = File(p.join(harness.root.path, name));
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

Future<void> _waitAllComplete(OrbitDatabase db, List<String> ids) async {
  await db.watchJobs().firstWhere(
        (rows) => ids.every(
          (id) => rows.any(
            (row) => row.id == id && row.state == JobState.complete.index,
          ),
        ),
      );
}

List<File> _partFiles(_Harness harness) {
  final dir = Directory(p.join(harness.dataDirectory.path, 'gateway', 'parts'));
  if (!dir.existsSync()) return const <File>[];
  return dir.listSync().whereType<File>().toList();
}

List<VersionWithParts> _bundleVersions(List<VersionWithParts> versions) =>
    versions.where((e) => e.version.id.startsWith('bundle-')).toList();

void main() {
  test('30 tiny files through the queue upload as one bundle part', () async {
    final harness = await _openHarness();
    final gateway = _CountingGateway(harness.gateway);
    final queue = harness.queue(gateway);
    addTearDown(queue.dispose);

    final expected = <String, Uint8List>{};
    final jobIds = <String>[];
    for (var i = 0; i < 30; i++) {
      final name = 'file-${i.toString().padLeft(2, '0')}.txt';
      final bytes = _patternBytes(100 + i * 37, i + 1);
      expected[name] = bytes;
      jobIds.add(
        await queue.enqueueUpload(
          name: name,
          source: _writeSource(harness, name, bytes),
        ),
      );
    }
    await queue.flushBundles();
    await _waitAllComplete(harness.db, jobIds);

    // Without bundling each tiny file is its own one-part upload. 30
    // files would store 30 parts. The bundle stores one.
    expect(gateway.storedSends, 1);
    expect(gateway.storedRemoteIds, hasLength(1));
    expect(gateway.uploadIds, hasLength(1));
    expect(_partFiles(harness), hasLength(1));

    final children = await harness.vault.childrenOf(null);
    expect(children.map((node) => node.name), expected.keys.toList());
    for (final child in children) {
      expect(
        await harness.vault.readFileBytes(child.id),
        expected[child.name],
        reason: child.name,
      );
    }

    final versions = await harness.db.allVersionsWithParts();
    expect(versions, hasLength(31));
    final bundles = _bundleVersions(versions);
    expect(bundles, hasLength(1));
    expect(bundles.single.version.nodeId, isEmpty);
    expect(bundles.single.parts, hasLength(1));

    final entries =
        await harness.db.bundleEntriesForBundle(bundles.single.version.id);
    expect(entries, hasLength(30));
    var offset = 0;
    for (var i = 0; i < 30; i++) {
      expect(entries[i].bundleOffset, offset);
      expect(entries[i].length, expected.values.elementAt(i).length);
      offset += entries[i].length;
    }

    final staging = harness.stagingRoot.existsSync()
        ? harness.stagingRoot.listSync().whereType<File>().toList()
        : const <File>[];
    expect(staging, isEmpty);
  });

  test('bundled members survive a fresh restore from snapshot', () async {
    final harness = await _openHarness();
    final queue = harness.queue(harness.gateway);
    addTearDown(queue.dispose);

    final expected = <String, Uint8List>{};
    final jobIds = <String>[];
    for (var i = 0; i < 5; i++) {
      final name = 'snap-$i.txt';
      final bytes = _patternBytes(200 + i * 111, i + 40);
      expected[name] = bytes;
      jobIds.add(
        await queue.enqueueUpload(
          name: name,
          source: _writeSource(harness, name, bytes),
        ),
      );
    }
    await queue.flushBundles();
    await _waitAllComplete(harness.db, jobIds);

    // Fresh install. Same phrase, same data folder, empty database.
    final freshDb = OrbitDatabase.memory();
    addTearDown(freshDb.close);
    await VaultService.restore(
      freshDb,
      harness.session,
      harness.gateway,
      LocalMetadataGateway(harness.dataDirectory),
    );
    final restored = VaultService(
      db: freshDb,
      gateway: harness.gateway,
      metadataGateway: LocalMetadataGateway(harness.dataDirectory),
      session: harness.session,
      clockFactory: harness.clock,
      appDirectory: harness.appDirectory,
    );
    final children = await restored.childrenOf(null);
    expect(children.map((node) => node.name).toSet(), expected.keys.toSet());
    for (final child in children) {
      expect(
        await restored.readFileBytes(child.id),
        expected[child.name],
        reason: child.name,
      );
    }
  });

  test('a file over the threshold uploads normally and is not bundled',
      () async {
    final harness = await _openHarness();
    final gateway = _CountingGateway(harness.gateway);
    final queue = harness.queue(gateway);
    addTearDown(queue.dispose);

    final bytes = _patternBytes(300 * 1024, 3);
    final jobId = await queue.enqueueUpload(
      name: 'large.bin',
      source: _writeSource(harness, 'large.bin', bytes),
    );
    await _waitAllComplete(harness.db, [jobId]);

    final children = await harness.vault.childrenOf(null);
    expect(children, hasLength(1));
    expect(await harness.vault.readFileBytes(children.single.id), bytes);
    expect(_bundleVersions(await harness.db.allVersionsWithParts()), isEmpty);
    final versionId =
        (await harness.db.allVersionsWithParts()).single.version.id;
    expect(await harness.db.bundleEntryForVersion(versionId), isNull);
    expect(gateway.storedSends, 1);
  });

  test('the size cap flushes a full bundle and starts a second one', () async {
    final harness = await _openHarness();
    final gateway = _CountingGateway(harness.gateway);
    final queue = harness.queue(
      gateway,
      bundleThresholdBytes: 4096,
      bundleMaxBytes: 2500,
    );
    addTearDown(queue.dispose);

    final expected = <String, Uint8List>{};
    final jobIds = <String>[];
    for (var i = 0; i < 3; i++) {
      final name = 'cap-$i.bin';
      final bytes = _patternBytes(1000, i + 5);
      expected[name] = bytes;
      jobIds.add(
        await queue.enqueueUpload(
          name: name,
          source: _writeSource(harness, name, bytes),
        ),
      );
    }
    await queue.flushBundles();
    await _waitAllComplete(harness.db, jobIds);

    expect(gateway.storedSends, 2);
    expect(_partFiles(harness), hasLength(2));
    final bundles = _bundleVersions(await harness.db.allVersionsWithParts());
    expect(bundles, hasLength(2));
    final memberCounts = <int>[];
    for (final bundle in bundles) {
      final entries =
          await harness.db.bundleEntriesForBundle(bundle.version.id);
      memberCounts.add(entries.length);
    }
    memberCounts.sort();
    expect(memberCounts, [1, 2]);

    final children = await harness.vault.childrenOf(null);
    for (final child in children) {
      expect(await harness.vault.readFileBytes(child.id), expected[child.name]);
    }
  });

  test('range reads cross members and bundle blocks', () async {
    final harness = await _openHarness();
    final a = _patternBytes(200 * 1024, 11);
    final b = _patternBytes(200 * 1024, 22);
    final nodeIds = await harness.vault.importFilesBundled([
      (parentId: null, name: 'a.bin', bytes: a),
      (parentId: null, name: 'b.bin', bytes: b),
    ]);
    expect(await harness.vault.readFileBytes(nodeIds[0]), a);
    expect(await harness.vault.readFileBytes(nodeIds[1]), b);

    final versions = await harness.db.allVersionsWithParts();
    final bundle = _bundleVersions(versions).single;
    expect(bundle.version.totalBlocks, 2);
    final bundleKey = unwrapFileKey(
      harness.session.filewrapKey,
      bundle.version.wrappedFileKey,
    );
    final bundleSource = GatewayBlockSource(
      parts: bundle.parts,
      version: bundle.version,
      fileKey: bundleKey,
      gateway: harness.gateway,
    );

    // A slice over the member boundary inside the bundle stream.
    final crossing = await bundleSource.readPlaintextRange(
      a.length - 10,
      20,
    );
    expect(crossing, [...a.sublist(a.length - 10), ...b.sublist(0, 10)]);

    // A slice over the bundle block boundary at 256 KiB, through the
    // member view of the second file.
    final memberVersion =
        versions.singleWhere((e) => e.version.nodeId == nodeIds[1]).version;
    final row = await harness.db.bundleEntryForVersion(memberVersion.id);
    expect(row, isNotNull);
    expect(row!.bundleOffset, a.length);
    final memberSource = BundledBlockSource(
      bundleParts: bundle.parts,
      bundleVersion: bundle.version,
      fileKey: bundleKey,
      gateway: harness.gateway,
      entry: BundleEntry(
        versionId: row.versionId,
        bundleOffset: row.bundleOffset,
        length: row.length,
      ),
    );
    expect(memberSource.plainSize, b.length);
    final inSecond = a.length;
    final blockCrossing = await memberSource.readPlaintextRange(
      256 * 1024 - inSecond - 5,
      10,
    );
    expect(
      blockCrossing,
      b.sublist(256 * 1024 - inSecond - 5, 256 * 1024 - inSecond + 5),
    );
    expect(
      await memberSource.readPlaintextRange(0, 5),
      b.sublist(0, 5),
    );
  });

  test('decryptBundleRange reads one entry with clamping', () {
    final packed = packBundle([
      BundleInput(
          versionId: 'v1', bytes: Uint8List.fromList('alpha'.codeUnits)),
      BundleInput(
        versionId: 'v2',
        bytes: Uint8List.fromList('bravo!'.codeUnits),
      ),
    ]);
    final key = Uint8List.fromList(List<int>.filled(32, 7));
    const blockSize = 4;
    final blocks = chunkPlaintext(packed.bytes, blockSize);
    final cipher = [
      for (var i = 0; i < blocks.length; i++)
        encryptBlock(key, i, blocks.length, blocks[i]),
    ];
    Uint8List read(BundleEntry entry, int start, int length) {
      return decryptBundleRange(
        getCipherBlock: (index) => cipher[index],
        fileKey: key,
        entry: entry,
        start: start,
        length: length,
        blockSize: blockSize,
        totalPlainSize: packed.bytes.length,
      );
    }

    expect(read(packed.entries[1], 1, 3), 'rav'.codeUnits);
    expect(read(packed.entries[1], 4, 99), 'o!'.codeUnits);
    expect(read(packed.entries[0], 0, 5), 'alpha'.codeUnits);
  });

  test('a bundled media file streams by range', () async {
    final harness = await _openHarness();
    final bytes = _patternBytes(64, 5);
    final nodeIds = await harness.vault.importFilesBundled([
      (parentId: null, name: 'clip.mp4', bytes: bytes),
      (parentId: null, name: 'note.txt', bytes: _patternBytes(32, 9)),
    ]);
    final handle = await harness.vault.openMediaStream(nodeIds[0]);
    addTearDown(handle.stop);

    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.getUrl(Uri.parse(handle.url));
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=2-5');
    final response = await request.close();
    final body = BytesBuilder(copy: false);
    await for (final chunk in response) {
      body.add(chunk);
    }
    expect(response.statusCode, HttpStatus.partialContent);
    expect(
      response.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 2-5/64',
    );
    expect(body.takeBytes(), bytes.sublist(2, 6));
  });

  test('purge keeps bundle parts until the last member goes', () async {
    final harness = await _openHarness();
    final payloads = [
      _patternBytes(500, 31),
      _patternBytes(500, 32),
      _patternBytes(500, 33),
    ];
    final nodeIds = await harness.vault.importFilesBundled([
      for (var i = 0; i < 3; i++)
        (parentId: null, name: 'keep-$i.bin', bytes: payloads[i]),
    ]);
    final bundleId = _bundleVersions(await harness.db.allVersionsWithParts())
        .single
        .version
        .id;
    expect(_partFiles(harness), hasLength(1));

    await harness.vault.delete(nodeIds[0]);
    await harness.vault.purge(nodeIds[0]);
    expect(_partFiles(harness), hasLength(1));
    expect(await harness.db.bundleVersionWithParts(bundleId), isNotNull);
    expect(
      await harness.db.bundleEntriesForBundle(bundleId),
      hasLength(2),
    );
    expect(await harness.vault.readFileBytes(nodeIds[1]), payloads[1]);
    expect(await harness.vault.readFileBytes(nodeIds[2]), payloads[2]);

    await harness.vault.delete(nodeIds[1]);
    await harness.vault.purge(nodeIds[1]);
    expect(_partFiles(harness), hasLength(1));
    expect(await harness.vault.readFileBytes(nodeIds[2]), payloads[2]);

    await harness.vault.delete(nodeIds[2]);
    await harness.vault.purge(nodeIds[2]);
    expect(_partFiles(harness), isEmpty);
    expect(await harness.db.bundleVersionWithParts(bundleId), isNull);
    expect(await harness.db.bundleEntriesForBundle(bundleId), isEmpty);
    expect(await harness.vault.childrenOf(null), isEmpty);
  });
}
