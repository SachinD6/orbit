import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';

import 'sqlcipher_host.dart';

int _sequence = 0;

HybridClock _clock() {
  _sequence++;
  return HybridClock(
    physicalMillis: 1700000000000 + _sequence,
    counter: _sequence,
    deviceId: 'db-test',
  );
}

OrbitNode _node(
  String id,
  String name, {
  String? parentId,
  NodeKind kind = NodeKind.folder,
}) {
  final clock = _clock();
  return OrbitNode(
    id: id,
    parentId: parentId,
    name: name,
    kind: kind,
    createdClock: clock,
    updatedClock: clock,
  );
}

void main() {
  ensureHostSqlCipherForTests();
  late OrbitDatabase db;

  setUp(() {
    db = OrbitDatabase.memory();
  });

  tearDown(() async {
    await db.close();
  });

  test('children are folders first, then case-insensitive names', () async {
    await db.saveNode(_node('root-z', 'zeta'));
    await db.saveNode(_node('root-a', 'Alpha'));
    await db.saveNode(_node('root-f', 'beta', kind: NodeKind.fileNode));
    await db.saveNode(_node('root-b', 'bravo', kind: NodeKind.fileNode));
    await db.saveNode(_node('hidden', 'gone', parentId: 'root-a'));

    final root = await db.childrenOf(null);
    expect(
      root.map((row) => row.name).toList(),
      ['Alpha', 'zeta', 'beta', 'bravo'],
    );

    final child = await db.childrenOf('root-a');
    expect(child.map((row) => row.name), ['gone']);
  });

  test('search by prefix is case insensitive and skips tombstones', () async {
    await db.saveNode(_node('photos', 'Photos'));
    await db.saveNode(_node('phone', 'phone.txt', kind: NodeKind.fileNode));
    await db.saveNode(_node('memo', 'Memo.txt', kind: NodeKind.fileNode));

    final lower = await db.searchByName('pho');
    expect(lower.map((row) => row.name), ['Photos', 'phone.txt']);

    final upper = await db.searchByName('PHO');
    expect(upper.map((row) => row.name), ['Photos', 'phone.txt']);

    final tombstoned = await db.searchByName('mem');
    expect(tombstoned, hasLength(1));
    final deleted = _node('memo', 'Memo.txt', kind: NodeKind.fileNode)
      ..deletedClock = _clock();
    await db.saveNode(deleted);
    expect(await db.searchByName('mem'), isEmpty);
  });

  test('search doubles quotes instead of changing the query grammar', () async {
    await db.saveNode(_node('quote', 'report"2024'));
    await db.saveNode(_node('apostrophe', "O'Brien"));

    expect(await db.searchByName('report"2'), hasLength(1));
    expect(await db.searchByName("O'Br"), hasLength(1));
  });

  test('FTS follows insert, update, and delete', () async {
    await db.saveNode(_node('camera', 'Camera.bin', kind: NodeKind.fileNode));
    expect(await db.searchByName('cam'), hasLength(1));

    final renamed = _node('camera', 'Video.mp4', kind: NodeKind.fileNode);
    await db.saveNode(renamed);
    expect(await db.searchByName('cam'), isEmpty);
    expect(await db.searchByName('vid'), hasLength(1));

    await db.deleteNode('camera');
    expect(await db.searchByName('vid'), isEmpty);
    expect(await db.childrenOf(null), isEmpty);
  });

  test('version and part refs round trip', () async {
    final version = FileVersion(
      id: 'version-1',
      nodeId: 'file-1',
      size: 100,
      blockSize: 16,
      partBlockCount: 2,
      totalBlocks: 7,
      wrappedFileKey: Uint8List.fromList(List.generate(56, (i) => i)),
      dedupHash: 'dedup',
      createdClock: _clock(),
    );
    final refs = [
      const PartRef(
        versionId: 'version-1',
        partNumber: 2,
        chatId: 'chat',
        messageId: 22,
        remoteFileId: 'remote-2',
        remoteUniqueId: 'unique-2',
        offset: 60,
        size: 56,
        blockCount: 1,
      ),
      const PartRef(
        versionId: 'version-1',
        partNumber: 1,
        chatId: 'chat',
        messageId: 11,
        remoteFileId: 'remote-1',
        remoteUniqueId: 'unique-1',
        offset: 0,
        size: 60,
        blockCount: 1,
      ),
    ];

    await db.saveVersion(version, refs);
    final stored = await db.versionWithParts('version-1');
    expect(stored, isNotNull);
    expect(stored!.version.id, version.id);
    expect(stored.version.wrappedFileKey, version.wrappedFileKey);
    expect(stored.parts.map((p) => p.partNumber), [1, 2]);
    expect(stored.parts.first.remoteFileId, 'remote-1');
  });

  test('a file database keeps its FTS index across close and reopen', () async {
    final dir = await Directory.systemTemp.createTemp('orbit-db-test');
    final file = File('${dir.path}/orbit.sqlite');
    final keyHex =
        databaseKeyFor(Uint8List.fromList(List.generate(32, (i) => i + 1)));
    try {
      final first = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      await first.saveNode(_node('photos', 'Photos'));
      expect(await first.searchByName('pho'), hasLength(1));
      await first.close();

      final reopened = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      final rows = await reopened.searchByName('pho');
      expect(rows.map((row) => row.name), ['Photos']);
      expect(
          (await reopened.childrenOf(null)).map((row) => row.name), ['Photos']);
      await reopened.close();
    } finally {
      await dir.delete(recursive: true);
    }
  }, skip: hostSqlCipherSkipReason);
}
