import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

// secret_store.dart derives these keys but imports Flutter, so it cannot
// load in a plain Dart test. Copy its labels here, as the CLI does.
String _deriveVaultId(List<int> masterKey) {
  final derived = deriveOrbitKey(masterKey, 'vaultid').sublist(0, 16);
  return derived.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class _Fixture {
  const _Fixture({
    required this.root,
    required this.dataDir,
    required this.phraseFile,
    required this.phrase,
    required this.notesBytes,
    required this.rawBytes,
    required this.rootBytes,
  });

  final Directory root;
  final Directory dataDir;
  final File phraseFile;
  final String phrase;
  final Uint8List notesBytes;
  final Uint8List rawBytes;
  final Uint8List rootBytes;
}

class _Builder {
  _Builder({
    required this.db,
    required this.gateway,
    required this.sync,
    required this.masterKey,
  });

  final OrbitDatabase db;
  final LocalGateway gateway;
  final MetadataSync sync;
  final List<int> masterKey;

  var _tick = 0;
  var _opCount = 0;
  var _uploadCount = 0;

  HybridClock _clock() {
    _tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + _tick,
      counter: _tick,
      deviceId: 'device-test',
    );
  }

  Future<void> _append(
    HybridClock clock,
    OpKind kind, {
    required String nodeId,
    String? name,
    String? parentId,
    String? versionId,
  }) async {
    _opCount++;
    await sync.appendOp(
      OrbitOp(
        id: 'op-$_opCount',
        clock: clock,
        deviceId: clock.deviceId,
        kind: kind,
        nodeId: nodeId,
        name: name,
        parentId: parentId,
        versionId: versionId,
      ),
    );
  }

  Future<void> _snapshot() async => sync.saveSnapshot(
        VaultSnapshot(
          nodes: await db.allNodes(),
          versions: await db.allVersionsWithParts(),
          opCount: _opCount,
          bundles: await db.allBundles(),
          entries: await db.allBundleEntries(),
        ),
      );

  Future<void> createFolder(String id, String? parentId, String name) async {
    final clock = _clock();
    await db.saveNode(
      OrbitNode(
        id: id,
        parentId: parentId,
        name: name,
        kind: NodeKind.folder,
        createdClock: clock,
        updatedClock: clock,
      ),
    );
    await _append(
      clock,
      OpKind.createFolder,
      nodeId: id,
      name: name,
      parentId: parentId,
    );
    await _snapshot();
  }

  Future<void> addFile(
    String id,
    String? parentId,
    String name,
    List<int> bytes,
  ) async {
    final clock = _clock();
    _uploadCount++;
    final upload = await uploadFile(
      plaintext: bytes,
      fileKey: generateMasterKey(random: Random(1000 + _uploadCount)),
      wrappingKey: deriveOrbitKey(masterKey, 'filewrap'),
      dedupSecret: deriveOrbitKey(masterKey, 'dedup'),
      blockSize: 4096,
      partBlockCount: 2,
      uploadId: 'upload-$id',
      nodeId: id,
      gateway: gateway,
      clockFactory: () => clock,
    );
    await db.saveNode(
      OrbitNode(
        id: id,
        parentId: parentId,
        name: name,
        kind: NodeKind.fileNode,
        createdClock: clock,
        updatedClock: clock,
      ),
    );
    await db.saveVersion(upload.version, upload.parts);
    await _append(
      clock,
      OpKind.putVersion,
      nodeId: id,
      name: name,
      parentId: parentId,
      versionId: upload.version.id,
    );
    await _snapshot();
  }

  Future<void> addBundledFiles(
    List<({String id, String? parentId, String name, List<int> bytes})> files,
  ) async {
    _uploadCount++;
    const bundleUploadId = 'bundle-upload-1';
    final bundleId = bundleVersionIdFor(bundleUploadId);
    final packed = packBundle([
      for (final file in files)
        BundleInput(
          versionId: 'version-${file.id}',
          bytes: Uint8List.fromList(file.bytes),
        ),
    ]);
    final bundleClock = _clock();
    final upload = await uploadFile(
      plaintext: packed.bytes,
      fileKey: generateMasterKey(random: Random(5000 + _uploadCount)),
      wrappingKey: deriveOrbitKey(masterKey, 'filewrap'),
      dedupSecret: deriveOrbitKey(masterKey, 'dedup'),
      blockSize: 16,
      partBlockCount: 2,
      uploadId: bundleUploadId,
      nodeId: bundleId,
      gateway: gateway,
      clockFactory: () => bundleClock,
    );
    await db.saveVersion(upload.version, upload.parts);
    final bundleRows = <BundleRow>[
      BundleRow(
        id: upload.version.id,
        size: upload.version.size,
        blockSize: upload.version.blockSize,
        totalBlocks: upload.version.totalBlocks,
      ),
    ];
    final entryRows = <BundleEntryRow>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final entry = packed.entries[i];
      final clock = _clock();
      await db.saveNode(
        OrbitNode(
          id: file.id,
          parentId: file.parentId,
          name: file.name,
          kind: NodeKind.fileNode,
          createdClock: clock,
          updatedClock: clock,
        ),
      );
      await db.saveVersion(
        FileVersion(
          id: entry.versionId,
          nodeId: file.id,
          size: file.bytes.length,
          blockSize: upload.version.blockSize,
          partBlockCount: upload.version.partBlockCount,
          totalBlocks: totalBlocksFor(
            file.bytes.length,
            upload.version.blockSize,
          ),
          wrappedFileKey: upload.version.wrappedFileKey,
          dedupHash: dedupHash(deriveOrbitKey(masterKey, 'dedup'), file.bytes),
          createdClock: clock,
        ),
        const <PartRef>[],
      );
      entryRows.add(
        BundleEntryRow(
          versionId: entry.versionId,
          bundleId: upload.version.id,
          bundleOffset: entry.bundleOffset,
          length: entry.length,
        ),
      );
      await _append(
        clock,
        OpKind.putVersion,
        nodeId: file.id,
        name: file.name,
        parentId: file.parentId,
        versionId: entry.versionId,
      );
    }
    await db.saveSnapshotState(
      snapshotNodes: const <OrbitNode>[],
      versions: const <VersionWithParts>[],
      bundles: bundleRows,
      entries: entryRows,
    );
    await _snapshot();
  }

  Future<void> deleteNode(String id) async {
    final node = (await db.allNodes()).singleWhere((node) => node.id == id);
    final clock = _clock();
    node.deletedClock = clock;
    node.updatedClock = clock;
    await db.saveNode(node);
    await _append(clock, OpKind.deleteTombstone, nodeId: id);
    await _snapshot();
  }
}

Future<_Fixture> _buildFixture() async {
  final root = Directory.systemTemp.createTempSync('orbit-recover-');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final masterKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
  final phrase = encodePhrase(masterKey);
  final dataDir = Directory(
    p.join(root.path, 'support', 'orbit', _deriveVaultId(masterKey)),
  )..createSync(recursive: true);

  final gateway = await LocalGateway.open(dataDir);
  final db = OrbitDatabase.memory();
  final sync = MetadataSync(
    gateway: LocalMetadataGateway(dataDir),
    metadataKey: deriveOrbitKey(masterKey, 'metadata'),
    snapshotKey: deriveOrbitKey(masterKey, 'snapshot'),
    vaultId: _deriveVaultId(masterKey),
  );
  final builder = _Builder(
    db: db,
    gateway: gateway,
    sync: sync,
    masterKey: masterKey,
  );

  final notesBytes = Uint8List.fromList(utf8.encode('holiday notes\n'));
  final rawBytes = Uint8List.fromList(
    List<int>.generate(10000, (index) => (index * 31) % 256),
  );
  final rootBytes = Uint8List.fromList(utf8.encode('root\n'));

  await builder.createFolder('folder-photos', null, 'Photos');
  await builder.addFile('file-notes', 'folder-photos', 'notes.txt', notesBytes);
  await builder.addFile('file-raw', 'folder-photos', 'raw.bin', rawBytes);
  await builder.addFile('file-root', null, 'root.txt', rootBytes);
  await builder.addFile('file-empty', null, 'empty.txt', const <int>[]);
  await builder.addFile(
    'file-secret',
    'folder-photos',
    'secret.txt',
    utf8.encode('secret'),
  );
  await builder.deleteNode('file-secret');
  await builder.createFolder('folder-hidden', null, 'Hidden');
  await builder.addFile(
    'file-hidden',
    'folder-hidden',
    'hidden.txt',
    utf8.encode('hidden'),
  );
  await builder.deleteNode('folder-hidden');
  await db.close();

  final phraseFile = File(p.join(root.path, 'phrase.txt'))
    ..writeAsStringSync('$phrase\n');
  return _Fixture(
    root: root,
    dataDir: dataDir,
    phraseFile: phraseFile,
    phrase: phrase,
    notesBytes: notesBytes,
    rawBytes: rawBytes,
    rootBytes: rootBytes,
  );
}

String _cliEntrypoint() {
  final candidates = <String>[
    p.join(Directory.current.path, 'bin', 'orbit_recover.dart'),
  ];
  if (Platform.script.scheme == 'file') {
    var dir = File.fromUri(Platform.script).parent;
    for (var i = 0; i < 5; i++) {
      candidates.add(p.join(dir.path, 'bin', 'orbit_recover.dart'));
      dir = dir.parent;
    }
  }
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  throw StateError('cannot find bin/orbit_recover.dart');
}

Future<ProcessResult> _runCli(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      ['run', _cliEntrypoint(), ...args],
      workingDirectory: Directory.current.path,
    );

List<String> _baseArgs(_Fixture fixture, Directory out) => [
      '--phrase-file',
      fixture.phraseFile.path,
      '--data',
      fixture.dataDir.path,
      '--out',
      out.path,
    ];

String _section(String manifest, String heading, String? nextHeading) {
  final start = manifest.indexOf(heading);
  final end =
      nextHeading == null ? manifest.length : manifest.indexOf(nextHeading);
  return manifest.substring(start, end);
}

void main() {
  test(
    'exports live files byte exact and lists deleted and hidden as skipped',
    () async {
      final fixture = await _buildFixture();
      final out = Directory(p.join(fixture.root.path, 'out'));

      final result = await _runCli(_baseArgs(fixture, out));

      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('Nodes restored: 8'));
      expect(result.stdout, contains('Files exported: 4'));
      expect(result.stdout, contains('Skipped: 3'));
      expect(result.stdout, contains('Failed: 0'));
      expect(
        result.stdout,
        contains(
          'Total bytes: '
          '${fixture.notesBytes.length + fixture.rawBytes.length + fixture.rootBytes.length}',
        ),
      );
      expect(
          '${result.stdout}${result.stderr}', isNot(contains(fixture.phrase)));

      expect(
        File(p.join(out.path, 'Photos', 'notes.txt')).readAsBytesSync(),
        fixture.notesBytes,
      );
      expect(
        File(p.join(out.path, 'Photos', 'raw.bin')).readAsBytesSync(),
        fixture.rawBytes,
      );
      expect(
        File(p.join(out.path, 'root.txt')).readAsBytesSync(),
        fixture.rootBytes,
      );
      expect(File(p.join(out.path, 'empty.txt')).readAsBytesSync(), isEmpty);
      expect(
        File(p.join(out.path, 'Photos', 'secret.txt')).existsSync(),
        isFalse,
      );
      expect(
          File(p.join(out.path, 'Hidden', 'hidden.txt')).existsSync(), isFalse);

      final manifest =
          File(p.join(out.path, 'manifest.txt')).readAsStringSync();
      final exported = _section(manifest, 'exported:', 'skipped:');
      final skipped = _section(manifest, 'skipped:', 'failed:');
      expect(exported, contains(p.join('Photos', 'notes.txt')));
      expect(exported, contains(p.join('Photos', 'raw.bin')));
      expect(exported, contains('root.txt'));
      expect(exported, contains('empty.txt'));
      expect(skipped, contains(p.join('Photos', 'secret.txt')));
      expect(skipped, contains(p.join('Hidden', 'hidden.txt')));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('wrong checksum phrase exits 2 and creates no output', () async {
    final fixture = await _buildFixture();
    final words = fixture.phrase.split(' ');
    final badPhrase = [...words.sublist(0, 23), 'zoo'].join(' ');
    final badPhraseFile = File(p.join(fixture.root.path, 'bad-phrase.txt'))
      ..writeAsStringSync(badPhrase);
    final out = Directory(p.join(fixture.root.path, 'out-bad'));

    final result = await _runCli([
      '--phrase-file',
      badPhraseFile.path,
      '--data',
      fixture.dataDir.path,
      '--out',
      out.path,
    ]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('invalid recovery phrase'));
    expect(out.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('valid phrase for another vault exits 3 and creates no output',
      () async {
    final fixture = await _buildFixture();
    final otherPhraseFile = File(p.join(fixture.root.path, 'other.txt'))
      ..writeAsStringSync(encodePhrase(List<int>.filled(32, 42)));
    final out = Directory(p.join(fixture.root.path, 'out-auth'));

    final result = await _runCli([
      '--phrase-file',
      otherPhraseFile.path,
      '--data',
      fixture.dataDir.path,
      '--out',
      out.path,
    ]);

    expect(result.exitCode, 3, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stderr, contains('restore failed'));
    expect(out.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('output inside the data dir is refused', () async {
    final fixture = await _buildFixture();
    final out = Directory(p.join(fixture.dataDir.path, 'export-inside'));

    final result = await _runCli(_baseArgs(fixture, out));

    expect(result.exitCode, 2);
    expect(result.stderr, contains('outside --data'));
    expect(out.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('existing files need --overwrite', () async {
    final fixture = await _buildFixture();
    final out = Directory(p.join(fixture.root.path, 'out-overwrite'))
      ..createSync(recursive: true);
    File(p.join(out.path, 'root.txt')).writeAsStringSync('keep\n');

    final refused = await _runCli(_baseArgs(fixture, out));
    expect(refused.exitCode, 0, reason: '${refused.stdout}\n${refused.stderr}');
    expect(File(p.join(out.path, 'root.txt')).readAsStringSync(), 'keep\n');
    expect(refused.stdout, contains('Failed: 1'));
    final manifest = File(p.join(out.path, 'manifest.txt')).readAsStringSync();
    expect(_section(manifest, 'failed:', null), contains('root.txt'));

    final overwritten =
        await _runCli([..._baseArgs(fixture, out), '--overwrite']);
    expect(
      overwritten.exitCode,
      0,
      reason: '${overwritten.stdout}\n${overwritten.stderr}',
    );
    expect(
      File(p.join(out.path, 'root.txt')).readAsBytesSync(),
      fixture.rootBytes,
    );
    expect(overwritten.stdout, contains('Failed: 0'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('exports bundled files across block boundaries byte exact', () async {
    final root = Directory.systemTemp.createTempSync('orbit-recover-bundle-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final masterKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 7));
    final phrase = encodePhrase(masterKey);
    final dataDir = Directory(
      p.join(root.path, 'support', 'orbit', _deriveVaultId(masterKey)),
    )..createSync(recursive: true);
    final gateway = await LocalGateway.open(dataDir);
    final db = OrbitDatabase.memory();
    final sync = MetadataSync(
      gateway: LocalMetadataGateway(dataDir),
      metadataKey: deriveOrbitKey(masterKey, 'metadata'),
      snapshotKey: deriveOrbitKey(masterKey, 'snapshot'),
      vaultId: _deriveVaultId(masterKey),
    );
    final builder = _Builder(
      db: db,
      gateway: gateway,
      sync: sync,
      masterKey: masterKey,
    );
    final alphaBytes = Uint8List.fromList(utf8.encode('alpha-content-012345'));
    final betaBytes = Uint8List.fromList(
      List<int>.generate(45, (i) => (i * 13 + 3) % 256),
    );
    await builder.createFolder('folder-small', null, 'Small');
    await builder.addBundledFiles([
      (
        id: 'file-a',
        parentId: 'folder-small',
        name: 'a.txt',
        bytes: alphaBytes
      ),
      (id: 'file-b', parentId: 'folder-small', name: 'b.bin', bytes: betaBytes),
      (
        id: 'file-empty-b',
        parentId: 'folder-small',
        name: 'empty.txt',
        bytes: const <int>[]
      ),
    ]);
    await db.close();

    final phraseFile = File(p.join(root.path, 'phrase.txt'))
      ..writeAsStringSync('$phrase\n');
    final out = Directory(p.join(root.path, 'out'));
    final result = await _runCli([
      '--phrase-file',
      phraseFile.path,
      '--data',
      dataDir.path,
      '--out',
      out.path,
    ]);

    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, contains('Files exported: 3'));
    expect(result.stdout, contains('Failed: 0'));
    expect(
      File(p.join(out.path, 'Small', 'a.txt')).readAsBytesSync(),
      alphaBytes,
    );
    expect(
      File(p.join(out.path, 'Small', 'b.bin')).readAsBytesSync(),
      betaBytes,
    );
    expect(
      File(p.join(out.path, 'Small', 'empty.txt')).readAsBytesSync(),
      isEmpty,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('refuses symlink --out and symlink pointing inside --data', () async {
    final fixture = await _buildFixture();
    final directLink = Link(p.join(fixture.root.path, 'out-link'))
      ..createSync(p.join(fixture.root.path, 'real-out'));
    final directResult =
        await _runCli(_baseArgs(fixture, Directory(directLink.path)));
    expect(directResult.exitCode, 2);
    expect(directResult.stderr, contains('symlink'));

    final insideDir = Directory(p.join(fixture.dataDir.path, 'nested'))
      ..createSync(recursive: true);
    final dataLink = Link(p.join(fixture.root.path, 'data-link'))
      ..createSync(insideDir.path);
    final traversalOut = Directory(p.join(dataLink.path, 'export-child'));
    final traversalResult = await _runCli(_baseArgs(fixture, traversalOut));
    expect(traversalResult.exitCode, 2);
    expect(traversalResult.stderr, contains('outside --data'));
    expect(traversalOut.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('refuses overwriting symlink file targets even with --overwrite',
      () async {
    final fixture = await _buildFixture();
    final canary = File(p.join(fixture.root.path, 'canary.txt'))
      ..writeAsStringSync('do-not-touch\n');
    final out = Directory(p.join(fixture.root.path, 'out-symlink-file'))
      ..createSync(recursive: true);
    Link(p.join(out.path, 'root.txt')).createSync(canary.path);

    final result = await _runCli([..._baseArgs(fixture, out), '--overwrite']);

    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(canary.readAsStringSync(), 'do-not-touch\n');
    expect(result.stdout, contains('Failed: 1'));
    final manifest = File(p.join(out.path, 'manifest.txt')).readAsStringSync();
    expect(_section(manifest, 'failed:', null), contains('root.txt'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('help states the local only layout and limits', () async {
    final result = await _runCli(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Telegram network calls in this version'));
    expect(result.stdout, contains('gateway/'));
    expect(result.stdout, contains('metadata/'));
    expect(result.stdout, contains('--phrase-file <path>'));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
