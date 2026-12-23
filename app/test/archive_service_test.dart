import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/library/archive_service.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

class _Harness {
  const _Harness(
      {required this.db, required this.vault, required this.service});

  final OrbitDatabase db;
  final VaultService vault;
  final ArchiveService service;
}

Future<_Harness> _harness() async {
  final root = Directory.systemTemp.createTempSync('orbit-archive-');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final dataDirectory = Directory(p.join(root.path, 'data'))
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
      deviceId: 'archive-test',
    );
  }

  final vault = VaultService(
    db: db,
    gateway: gateway,
    metadataGateway: metadataGateway,
    session: session,
    clockFactory: clock,
    appDirectory: root,
  );
  return _Harness(
    db: db,
    vault: vault,
    service: ArchiveService(db: db, vault: vault),
  );
}

Uint8List _zipBytes(List<ArchiveFile> entries, {String? password}) {
  final archive = Archive();
  for (final entry in entries) {
    archive.add(entry);
  }
  return ZipEncoder(password: password).encodeBytes(archive);
}

Future<String> _importZip(
  _Harness harness,
  List<ArchiveFile> entries, {
  String name = 'bundle.zip',
  String? parentId,
  String? password,
}) =>
    harness.vault.importFile(
      parentId,
      name,
      _zipBytes(entries, password: password),
    );

Future<String?> _childId(
  VaultService vault,
  String? parentId,
  String name,
) async {
  final rows = await vault.childrenOf(parentId);
  for (final row in rows) {
    if (row.name == name) return row.id;
  }
  return null;
}

void main() {
  test('zip name helpers detect .zip ignoring case', () {
    expect(isZipName('photos.zip'), isTrue);
    expect(isZipName('ARCHIVE.ZIP'), isTrue);
    expect(isZipName('archive.tar.gz'), isFalse);
    expect(archiveExtensionFor('photos.zip'), '.zip');
    expect(archiveExtensionFor('photos.png'), isNull);
  });

  test('listEntries returns sorted safe metadata and skips traversal',
      () async {
    final harness = await _harness();
    final binary = Uint8List.fromList(List<int>.generate(300, (i) => i % 256));
    final zip = await _importZip(
      harness,
      [
        ArchiveFile.bytes('root.bin', binary),
        ArchiveFile.directory('docs/'),
        ArchiveFile.bytes('docs/readme.txt', utf8.encode('hello')),
        ArchiveFile.bytes('windows\\note.txt', utf8.encode('note')),
        ArchiveFile.bytes('../escape.txt', utf8.encode('bad')),
        ArchiveFile.bytes('/absolute.txt', utf8.encode('bad')),
        ArchiveFile.bytes('a/../../up.txt', utf8.encode('bad')),
      ],
      name: 'bundle.zip',
    );

    final entries = await harness.service.listEntries(zip, name: 'bundle.zip');
    expect(
      entries.map((entry) => entry.path).toList(),
      [
        'docs/',
        'docs/readme.txt',
        'root.bin',
        'windows/note.txt',
      ],
    );
    final docs = entries.first;
    expect(docs.isDirectory, isTrue);
    expect(docs.size, 0);
    final readme = entries[1];
    expect(readme.isDirectory, isFalse);
    expect(readme.size, 5);
    expect(readme.compressedSize, greaterThanOrEqualTo(0));
    final root = entries[2];
    expect(root.size, binary.length);
    expect(root.compressedSize, greaterThan(0));
    expect(entries[3].size, 4);
  });

  test('extractAll nests folders, preserves bytes, and avoids collisions',
      () async {
    final harness = await _harness();
    final data = Uint8List.fromList(
      List<int>.generate(2048, (index) => (index * 17) % 256),
    );
    final zip = await _importZip(
      harness,
      [
        ArchiveFile.directory('docs/'),
        ArchiveFile.bytes('docs/readme.txt', utf8.encode('hello archive')),
        ArchiveFile.bytes('docs/sub/data.bin', data),
        ArchiveFile.bytes('root.txt', utf8.encode('from zip')),
        ArchiveFile.bytes('windows\\note.txt', utf8.encode('windows note')),
        ArchiveFile.directory('empty/'),
      ],
      name: 'nested.zip',
    );

    final dest = await harness.vault.createFolder(null, 'Dest');
    final oldDocs = await harness.vault.createFolder(dest, 'docs');
    final oldRoot = await harness.vault.importFile(
      dest,
      'root.txt',
      utf8.encode('existing'),
    );
    final progress = <(int, int)>[];
    final result = await harness.service.extractAll(
      zip,
      parentId: dest,
      name: 'nested.zip',
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(result.extractedFiles, 4);
    expect(result.extractedFolders, 4);
    expect(result.skippedEntries, 0);
    expect(result.errors, isEmpty);
    expect(progress.first, (0, 6));
    expect(progress.last, (6, 6));

    final destChildren = await harness.vault.childrenOf(dest);
    expect(
      destChildren.map((row) => row.name).toSet(),
      {
        'docs',
        'docs (2)',
        'empty',
        'root.txt',
        'root (2).txt',
        'windows',
      },
    );
    expect(await _childId(harness.vault, dest, 'docs'), oldDocs);
    expect(await _childId(harness.vault, dest, 'root.txt'), oldRoot);

    final docs = await _childId(harness.vault, dest, 'docs (2)');
    expect(
      await harness.vault.readFileBytes(
        (await _childId(harness.vault, docs, 'readme.txt'))!,
      ),
      utf8.encode('hello archive'),
    );
    final sub = await _childId(harness.vault, docs, 'sub');
    expect(
      await harness.vault.readFileBytes(
        (await _childId(harness.vault, sub, 'data.bin'))!,
      ),
      data,
    );
    final rootCopy = await _childId(harness.vault, dest, 'root (2).txt');
    expect(
      await harness.vault.readFileBytes(rootCopy!),
      utf8.encode('from zip'),
    );
    final windows = await _childId(harness.vault, dest, 'windows');
    final note = await _childId(harness.vault, windows, 'note.txt');
    expect(
      await harness.vault.readFileBytes(note!),
      utf8.encode('windows note'),
    );
    final empty = await _childId(harness.vault, dest, 'empty');
    expect(await harness.vault.childrenOf(empty), isEmpty);
  });

  test('extractAll skips unsafe paths and records them', () async {
    final harness = await _harness();
    final zip = await _importZip(
      harness,
      [
        ArchiveFile.bytes('ok.txt', utf8.encode('fine')),
        ArchiveFile.bytes('../evil.txt', utf8.encode('bad')),
        ArchiveFile.bytes('/abs.txt', utf8.encode('bad')),
        ArchiveFile.bytes('safe/../../up.txt', utf8.encode('bad')),
      ],
      name: 'unsafe.zip',
    );
    final out = await harness.vault.createFolder(null, 'Out');
    final result = await harness.service.extractAll(zip, parentId: out);

    expect(result.extractedFiles, 1);
    expect(result.extractedFolders, 0);
    expect(result.skippedEntries, 3);
    expect(result.errors, hasLength(3));
    expect(result.errors.join('\n'), contains('../evil.txt'));
    final children = await harness.vault.childrenOf(out);
    expect(children.map((row) => row.name).toList(), ['ok.txt']);
    final rootChildren = await harness.vault.childrenOf(null);
    expect(
      rootChildren.map((row) => row.name).toSet(),
      {'Out', 'unsafe.zip'},
    );
  });

  test('caps reject oversized archives and skip oversized entries', () async {
    final harness = await _harness();
    final zip = await _importZip(
      harness,
      [
        ArchiveFile.bytes('big.txt', List<int>.filled(20, 65)),
        ArchiveFile.bytes('small.txt', List<int>.filled(3, 66)),
      ],
      name: 'caps.zip',
    );

    final tooSmall = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxArchiveBytes: 10,
    );
    await expectLater(
      tooSmall.listEntries(zip),
      throwsA(isA<FormatException>()),
    );
    final out = await harness.vault.createFolder(null, 'Out');
    await expectLater(
      tooSmall.extractAll(zip, parentId: out),
      throwsA(isA<FormatException>()),
    );

    final tooMany = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxEntries: 1,
    );
    await expectLater(
      tooMany.listEntries(zip),
      throwsA(isA<FormatException>()),
    );

    final tooExpand = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxTotalUncompressedBytes: 20,
    );
    await expectLater(
      tooExpand.listEntries(zip),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      tooExpand.extractAll(zip, parentId: out),
      throwsA(isA<FormatException>()),
    );

    final smallEntryCap = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxEntryBytes: 10,
    );
    await expectLater(
      smallEntryCap.listEntries(zip),
      throwsA(isA<FormatException>()),
    );
    final result = await smallEntryCap.extractAll(zip, parentId: out);
    expect(result.extractedFiles, 1);
    expect(result.skippedEntries, 1);
    expect(result.errors.single, contains('big.txt'));
    final children = await harness.vault.childrenOf(out);
    expect(children.map((row) => row.name).toList(), ['small.txt']);
  });

  test('createZip expands folders and roundtrips through extraction', () async {
    final harness = await _harness();
    final photos = await harness.vault.createFolder(null, 'Photos');
    final year = await harness.vault.createFolder(photos, '2024');
    final empty = await harness.vault.createFolder(photos, 'Empty');
    final a = await harness.vault.importFile(
      photos,
      'a.txt',
      utf8.encode('alpha'),
    );
    final binary = Uint8List.fromList(
      List<int>.generate(512, (index) => (index * 29) % 256),
    );
    await harness.vault.importFile(year, 'b.bin', binary);
    final notes = await harness.vault.importFile(
      null,
      'notes.txt',
      utf8.encode('root notes'),
    );
    expect(empty, isNotEmpty);
    expect(a, isNotEmpty);

    final zipId = await harness.service.createZip(
      parentId: null,
      inputs: [
        ArchiveInput(nodeId: photos, name: 'Photos'),
        ArchiveInput(nodeId: notes, name: 'notes.txt'),
      ],
      zipName: 'backup.zip',
    );
    final zipRow = await harness.db.nodeById(zipId);
    expect(zipRow?.name, 'backup.zip');
    expect(isZipName(zipRow!.name), isTrue);

    final entries = await harness.service.listEntries(zipId);
    expect(
      entries.map((entry) => entry.path).toSet(),
      {
        'Photos/',
        'Photos/2024/',
        'Photos/2024/b.bin',
        'Photos/Empty/',
        'Photos/a.txt',
        'notes.txt',
      },
    );
    expect(
      entries.where((entry) => entry.isDirectory).length,
      3,
    );

    final restored = await harness.vault.createFolder(null, 'Restored');
    final result = await harness.service.extractAll(
      zipId,
      parentId: restored,
    );
    expect(result.extractedFiles, 3);
    expect(result.extractedFolders, 3);
    expect(result.skippedEntries, 0);

    final restoredPhotos = await _childId(harness.vault, restored, 'Photos');
    final restoredA = await _childId(harness.vault, restoredPhotos, 'a.txt');
    expect(
      await harness.vault.readFileBytes(restoredA!),
      utf8.encode('alpha'),
    );
    final restoredYear = await _childId(harness.vault, restoredPhotos, '2024');
    final restoredB = await _childId(harness.vault, restoredYear, 'b.bin');
    expect(await harness.vault.readFileBytes(restoredB!), binary);
    final restoredEmpty =
        await _childId(harness.vault, restoredPhotos, 'Empty');
    expect(restoredEmpty, isNotNull);
    final restoredNotes = await _childId(harness.vault, restored, 'notes.txt');
    expect(
      await harness.vault.readFileBytes(restoredNotes!),
      utf8.encode('root notes'),
    );

    final second = await harness.service.createZip(
      parentId: null,
      inputs: [ArchiveInput(nodeId: notes, name: 'notes.txt')],
      zipName: 'backup.zip',
    );
    expect((await harness.db.nodeById(second))?.name, 'backup (2).zip');
    expect(second, isNot(zipId));
  });

  test('createZip handles duplicate entry names and over-cap inputs', () async {
    final harness = await _harness();
    final first = await harness.vault.importFile(
      null,
      'one.txt',
      utf8.encode('first'),
    );
    final second = await harness.vault.importFile(
      null,
      'two.txt',
      utf8.encode('second'),
    );
    final zipId = await harness.service.createZip(
      parentId: null,
      inputs: [
        ArchiveInput(nodeId: first, name: 'dup.txt'),
        ArchiveInput(nodeId: second, name: 'dup.txt'),
      ],
      zipName: 'dups',
    );
    expect((await harness.db.nodeById(zipId))?.name, 'dups.zip');
    final entries = await harness.service.listEntries(zipId);
    expect(entries.map((entry) => entry.path).toList(), [
      'dup (2).txt',
      'dup.txt',
    ]);

    final limited = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxArchiveBytes: 4,
    );
    await expectLater(
      limited.createZip(
        parentId: null,
        inputs: [ArchiveInput(nodeId: first, name: 'one.txt')],
        zipName: 'big.zip',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('larger'),
        ),
      ),
    );
    await expectLater(
      limited.createZip(parentId: null, inputs: const []),
      throwsA(isA<FormatException>()),
    );

    final nodesZip = await harness.service.createZipFromNodes(
      [first, second],
      parentId: null,
      zipName: 'nodes.zip',
    );
    final nodeEntries = await harness.service.listEntries(nodesZip);
    expect(nodeEntries.map((entry) => entry.path).toSet(), {
      'one.txt',
      'two.txt',
    });
  });

  test('invalid and encrypted zips are rejected with clear errors', () async {
    final harness = await _harness();
    final bad = await harness.vault.importFile(
      null,
      'broken.zip',
      utf8.encode('not a zip at all'),
    );
    await expectLater(
      harness.service.listEntries(bad),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      harness.service.extractAll(bad, parentId: null),
      throwsA(isA<FormatException>()),
    );

    final encrypted = await _importZip(
      harness,
      [ArchiveFile.bytes('secret.txt', utf8.encode('secret'))],
      name: 'locked.zip',
      password: 'secret',
    );
    await expectLater(
      harness.service.listEntries(encrypted),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Encrypted'),
        ),
      ),
    );
    await expectLater(
      harness.service.extractAll(encrypted, parentId: null),
      throwsA(isA<FormatException>()),
    );
  });

  test('spoofed header zip bomb is stopped by bounded decompression stream',
      () async {
    final harness = await _harness();
    final raw = _zipBytes([
      ArchiveFile.bytes('bomb.bin', Uint8List(4096)),
    ]);
    final spoofed = _spoofZipUncompressedSize(raw, 10);
    final zip = await harness.vault.importFile(null, 'bomb.zip', spoofed);
    final out = await harness.vault.createFolder(null, 'Out');
    final capped = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxEntryBytes: 128,
      maxTotalUncompressedBytes: 1024,
    );

    final result = await capped.extractAll(zip, parentId: out);
    expect(result.extractedFiles, 0);
    expect(result.skippedEntries, 1);
    expect(result.errors.single, contains('larger than'));
    expect(await harness.vault.childrenOf(out), isEmpty);
  });

  test('cumulative decompressed byte cap aborts extraction across entries',
      () async {
    final harness = await _harness();
    final raw = _zipBytes([
      ArchiveFile.bytes('a.bin', Uint8List(600)),
      ArchiveFile.bytes('b.bin', Uint8List(600)),
    ]);
    final zip = await harness.vault.importFile(null, 'multi-bomb.zip', raw);
    final out = await harness.vault.createFolder(null, 'Out');
    final capped = ArchiveService(
      db: harness.db,
      vault: harness.vault,
      maxEntryBytes: 1000,
      maxTotalUncompressedBytes: 1000,
    );

    await expectLater(
      capped.extractAll(zip, parentId: out),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('expands to more than'),
        ),
      ),
    );
  });
}

Uint8List _spoofZipUncompressedSize(Uint8List source, int fakeSize) {
  final copy = Uint8List.fromList(source);
  final data = ByteData.sublistView(copy);
  for (var i = 0; i <= copy.length - 30; i++) {
    // Local file header signature: PK\x03\x04
    if (copy[i] == 0x50 &&
        copy[i + 1] == 0x4b &&
        copy[i + 2] == 0x03 &&
        copy[i + 3] == 0x04) {
      data.setUint32(i + 22, fakeSize, Endian.little);
    }
    // Central directory header signature: PK\x01\x02
    if (copy[i] == 0x50 &&
        copy[i + 1] == 0x4b &&
        copy[i + 2] == 0x01 &&
        copy[i + 3] == 0x02) {
      data.setUint32(i + 24, fakeSize, Endian.little);
    }
  }
  return copy;
}
