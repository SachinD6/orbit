import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

class _Harness {
  const _Harness({
    required this.root,
    required this.appDirectory,
    required this.dataDirectory,
    required this.db,
    required this.gateway,
    required this.metadataGateway,
    required this.session,
    required this.clock,
    required this.service,
  });

  final Directory root;
  final Directory appDirectory;
  final Directory dataDirectory;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final LocalMetadataGateway metadataGateway;
  final VaultSession session;
  final HybridClock Function() clock;
  final VaultService service;
}

Future<_Harness> _harness() async {
  final root = Directory.systemTemp.createTempSync('orbit-vault-');
  addTearDown(() => root.deleteSync(recursive: true));
  final appDirectory = Directory(p.join(root.path, 'app-support'))
    ..createSync(recursive: true);
  final dataDirectory = Directory(p.join(root.path, 'demo'))
    ..createSync(recursive: true);
  final gateway = await LocalGateway.open(dataDirectory);
  final metadataGateway = LocalMetadataGateway(dataDirectory);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (index) => index + 1)),
  );
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'device-test',
    );
  }

  return _Harness(
    root: root,
    appDirectory: appDirectory,
    dataDirectory: dataDirectory,
    db: db,
    gateway: gateway,
    metadataGateway: metadataGateway,
    session: session,
    clock: clock,
    service: VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: metadataGateway,
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
    ),
  );
}

File _partFile(_Harness harness, String remoteFileId) => File(
      p.join(
        harness.dataDirectory.path,
        'gateway',
        'parts',
        '$remoteFileId.part',
      ),
    );

void main() {
  test('importFile stores ciphertext and reads back byte exact', () async {
    final harness = await _harness();
    final bytes = Uint8List.fromList(
      List<int>.generate(300 * 1024, (index) => (index * 31) % 256),
    );

    final nodeId = await harness.service.importFile(null, 'photo.jpg', bytes);

    final rows = await harness.service.childrenOf(null);
    expect(rows.single.id, nodeId);
    expect(rows.single.name, 'photo.jpg');
    expect(await harness.service.readFileBytes(nodeId), bytes);

    final partFiles = Directory(
      p.join(harness.dataDirectory.path, 'gateway', 'parts'),
    ).listSync().whereType<File>().toList();
    expect(partFiles, isNotEmpty);
    var storedBytes = 0;
    for (final file in partFiles) {
      final stored = file.readAsBytesSync();
      storedBytes += stored.length;
      expect(stored, isNot(equals(bytes)));
    }
    expect(storedBytes, greaterThan(bytes.length));

    final storedVersions = await harness.db.allVersionsWithParts();
    expect(storedVersions, hasLength(1));
    expect(storedVersions.single.version.nodeId, nodeId);
    expect(storedVersions.single.parts, isNotEmpty);
  });

  test('delete hides a subtree, trash lists its root, restore returns it',
      () async {
    final harness = await _harness();
    final photos = await harness.service.createFolder(null, 'Photos');
    final year = await harness.service.createFolder(photos, '2024');
    final note = await harness.service.importFile(
      year,
      'note.txt',
      utf8.encode('hello'),
    );

    await harness.service.delete(photos);
    expect(await harness.service.childrenOf(null), isEmpty);
    expect((await harness.service.trash()).map((node) => node.id), [photos]);

    await harness.service.delete(year);
    await harness.service.delete(note);
    expect((await harness.service.trash()).map((node) => node.id), [photos]);

    await harness.service.restoreNode(photos);
    expect(
      (await harness.service.childrenOf(null)).map((row) => row.id),
      [photos],
    );
    expect((await harness.service.trash()).map((node) => node.id), [year]);

    await harness.service.restoreNode(year);
    expect((await harness.service.trash()).map((node) => node.id), [note]);

    await harness.service.restoreNode(note);
    expect(await harness.service.trash(), isEmpty);
    expect(
      (await harness.service.childrenOf(year)).map((row) => row.id),
      [note],
    );
  });

  test('purge keeps parts referenced by another live version', () async {
    final harness = await _harness();
    final firstBytes = Uint8List.fromList(
      List<int>.generate(600 * 1024, (index) => index % 256),
    );
    final nodeA = await harness.service.importFile(null, 'a.bin', firstBytes);
    final nodeB = await harness.service.importFile(
      null,
      'b.bin',
      utf8.encode('other'),
    );
    final versions = await harness.db.allVersionsWithParts();
    final entryA =
        versions.singleWhere((entry) => entry.version.nodeId == nodeA);

    await harness.db.saveVersion(
      FileVersion(
        id: 'version-shared',
        nodeId: nodeB,
        size: entryA.version.size,
        blockSize: entryA.version.blockSize,
        partBlockCount: entryA.version.partBlockCount,
        totalBlocks: entryA.version.totalBlocks,
        wrappedFileKey: entryA.version.wrappedFileKey,
        dedupHash: entryA.version.dedupHash,
        createdClock: entryA.version.createdClock,
      ),
      entryA.parts,
    );

    await harness.service.delete(nodeA);
    await harness.service.purge(nodeA);
    for (final part in entryA.parts) {
      expect(_partFile(harness, part.remoteFileId).existsSync(), isTrue);
    }
    expect(
      (await harness.db.allNodes()).where((node) => node.id == nodeA),
      isEmpty,
    );

    await harness.service.delete(nodeB);
    await harness.service.purge(nodeB);
    for (final part in entryA.parts) {
      expect(_partFile(harness, part.remoteFileId).existsSync(), isFalse);
    }
    expect(await harness.service.childrenOf(null), isEmpty);
  });

  test('purge keeps parts referenced by a trashed sibling', () async {
    final harness = await _harness();
    final bytes = Uint8List.fromList(
      List<int>.generate(300 * 1024, (index) => index % 256),
    );
    final nodeA = await harness.service.importFile(null, 'a.bin', bytes);
    final nodeB = await harness.service.importFile(
      null,
      'b.bin',
      utf8.encode('other'),
    );
    final versions = await harness.db.allVersionsWithParts();
    final entryA =
        versions.singleWhere((entry) => entry.version.nodeId == nodeA);

    await harness.db.saveVersion(
      FileVersion(
        id: 'version-shared-trashed',
        nodeId: nodeB,
        size: entryA.version.size,
        blockSize: entryA.version.blockSize,
        partBlockCount: entryA.version.partBlockCount,
        totalBlocks: entryA.version.totalBlocks,
        wrappedFileKey: entryA.version.wrappedFileKey,
        dedupHash: entryA.version.dedupHash,
        createdClock: entryA.version.createdClock,
      ),
      entryA.parts,
    );

    await harness.service.delete(nodeA);
    await harness.service.delete(nodeB);
    await harness.service.purge(nodeA);
    for (final part in entryA.parts) {
      expect(_partFile(harness, part.remoteFileId).existsSync(), isTrue);
    }

    await harness.service.purge(nodeB);
    for (final part in entryA.parts) {
      expect(_partFile(harness, part.remoteFileId).existsSync(), isFalse);
    }
  });

  test('purge rejects a live node', () async {
    final harness = await _harness();
    final nodeId = await harness.service.importFile(
      null,
      'live.txt',
      utf8.encode('live'),
    );
    await expectLater(
      harness.service.purge(nodeId),
      throwsA(isA<VaultServiceException>()),
    );
  });

  test('export mirrors the live tree, refuses app data, deletes nothing',
      () async {
    final harness = await _harness();
    final photos = await harness.service.createFolder(null, 'Photos');
    final year = await harness.service.createFolder(photos, '2024');
    final notes = Uint8List.fromList(utf8.encode('holiday notes'));
    await harness.service.importFile(year, 'notes.txt', notes);
    await harness.service.importFile(null, 'root.txt', utf8.encode('root'));
    final secret = await harness.service.importFile(
      null,
      'secret.txt',
      utf8.encode('secret'),
    );
    await harness.service.delete(secret);

    final target = Directory(p.join(harness.root.path, 'export'))
      ..createSync(recursive: true);
    File(p.join(target.path, 'keep.txt')).writeAsStringSync('keep');

    final manifest = await harness.service.exportAll(target);
    expect(
      File(p.join(target.path, 'Photos', '2024', 'notes.txt'))
          .readAsBytesSync(),
      notes,
    );
    expect(File(p.join(target.path, 'root.txt')).readAsStringSync(), 'root');
    expect(File(p.join(target.path, 'secret.txt')).existsSync(), isFalse);
    expect(File(p.join(target.path, 'keep.txt')).readAsStringSync(), 'keep');
    expect(manifest.exported, contains(p.join('Photos', '2024', 'notes.txt')));
    expect(manifest.exported, contains('root.txt'));
    expect(manifest.failed, isEmpty);

    await expectLater(
      harness.service.exportAll(harness.appDirectory),
      throwsA(isA<VaultServiceException>()),
    );
    expect(harness.appDirectory.listSync(), isEmpty);

    await harness.service.delete(photos);
    final hiddenTarget = Directory(p.join(harness.root.path, 'export-hidden'));
    final hidden = await harness.service.exportAll(hiddenTarget);
    expect(hidden.exported, contains('root.txt'));
    expect(
      hidden.exported,
      isNot(contains(p.join('Photos', '2024', 'notes.txt'))),
    );
    expect(
      hidden.skipped,
      contains(p.join('Photos', '2024', 'notes.txt')),
    );
  });

  test('export refuses symlinks and missing paths inside app data', () async {
    final harness = await _harness();
    final link = Link(p.join(harness.root.path, 'into-app'))
      ..createSync(harness.appDirectory.path);
    addTearDown(() {
      if (link.existsSync()) link.deleteSync();
    });

    await expectLater(
      harness.service.exportAll(Directory(link.path)),
      throwsA(isA<VaultServiceException>()),
    );
    final nested = Directory(p.join(link.path, 'orbit', 'new-export'));
    await expectLater(
      harness.service.exportAll(nested),
      throwsA(isA<VaultServiceException>()),
    );
    expect(harness.appDirectory.listSync(), isEmpty);

    final outside = Directory(p.join(harness.root.path, 'new-outside'));
    final manifest = await harness.service.exportAll(outside);
    expect(outside.existsSync(), isTrue);
    expect(manifest.failed, isEmpty);
  });

  test('a second service over the same database sees the same children',
      () async {
    final harness = await _harness();
    final bytes = Uint8List.fromList(utf8.encode('shared bytes'));
    final folder = await harness.service.createFolder(null, 'Docs');
    final file = await harness.service.importFile(folder, 'note.txt', bytes);

    final reopenedGateway = await LocalGateway.open(harness.dataDirectory);
    final second = VaultService(
      db: harness.db,
      gateway: reopenedGateway,
      metadataGateway: LocalMetadataGateway(harness.dataDirectory),
      session: harness.session,
      clockFactory: harness.clock,
      appDirectory: harness.appDirectory,
    );

    expect((await second.childrenOf(null)).map((row) => row.id), [folder]);
    expect((await second.childrenOf(folder)).map((row) => row.id), [file]);
    expect(await second.readFileBytes(file), bytes);
  });

  test('metadata restore rebuilds a fresh database with readable bytes',
      () async {
    final harness = await _harness();
    final bytes = Uint8List.fromList(
      List<int>.generate(300 * 1024, (index) => (index * 13) % 256),
    );
    final photos = await harness.service.createFolder(null, 'Photos');
    final file = await harness.service.importFile(photos, 'camera.bin', bytes);
    final trashed = await harness.service.importFile(
      photos,
      'trashed.bin',
      utf8.encode('gone'),
    );
    await harness.service.delete(trashed);

    final restoredDb = OrbitDatabase.memory();
    addTearDown(restoredDb.close);
    final result = await VaultService.restore(
      restoredDb,
      harness.session,
      harness.gateway,
      harness.metadataGateway,
    );
    expect(result.nodes, greaterThan(0));

    final restored = VaultService(
      db: restoredDb,
      gateway: harness.gateway,
      metadataGateway: harness.metadataGateway,
      session: harness.session,
      clockFactory: harness.clock,
      appDirectory: harness.appDirectory,
    );
    expect((await restored.childrenOf(null)).map((row) => row.id), [photos]);
    expect(
      (await restored.childrenOf(photos)).map((row) => row.id),
      [file],
    );
    expect(await restored.readFileBytes(file), bytes);
  });
}
