import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';

import 'sqlcipher_host.dart';

final _masterKey =
    Uint8List.fromList(List.generate(32, (i) => (i * 7 + 3) % 256));
final _otherKey = Uint8List.fromList(List.generate(32, (i) => 255 - i));

HybridClock _clock(int n) => HybridClock(
      physicalMillis: 1700000000000 + n,
      counter: n,
      deviceId: 'encryption-test',
    );

OrbitNode _node(String id, String name) => OrbitNode(
      id: id,
      parentId: null,
      name: name,
      kind: NodeKind.fileNode,
      createdClock: _clock(1),
      updatedClock: _clock(2),
    );

Future<void> _closeQuietly(OrbitDatabase db) async {
  try {
    await db.close();
  } on Object {
    // A database opened with the wrong key can fail while closing too.
  }
}

void main() {
  ensureHostSqlCipherForTests();

  test('database key derivation is 64 lowercase hex chars from the label', () {
    final hex = databaseKeyFor(_masterKey);
    expect(hex, hasLength(64));
    expect(hex, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(databaseKeyFor(_masterKey), hex);
    expect(databaseKeyFor(_otherKey), isNot(hex));
    final masterHex =
        _masterKey.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    expect(hex, isNot(masterHex));
  });

  test('node names stay out of the raw file and wrong keys cannot read',
      () async {
    final dir = await Directory.systemTemp.createTemp('orbit-cipher-test');
    final file = File('${dir.path}/orbit.sqlite');
    final keyHex = databaseKeyFor(_masterKey);
    try {
      final db = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      await db.saveNode(_node('secret', 'secret-file-name'));
      await db.close();

      final raw = latin1.decode(await file.readAsBytes());
      expect(raw.contains('secret-file-name'), isFalse);
      expect(raw.startsWith('SQLite format 3'), isFalse);

      final reopened = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      expect(
        (await reopened.allNodes()).single.name,
        'secret-file-name',
      );
      expect(await reopened.searchByName('secret'), hasLength(1));
      await reopened.close();

      final wrong = OrbitDatabase.at(
        file,
        databaseKeyHex: databaseKeyFor(_otherKey),
      );
      await expectLater(wrong.allNodes(), throwsA(anything));
      await _closeQuietly(wrong);
    } finally {
      await dir.delete(recursive: true);
    }
  }, skip: hostSqlCipherSkipReason);

  test('a plaintext database migrates in place and loses its backup', () async {
    final dir = await Directory.systemTemp.createTemp('orbit-migrate-test');
    final file = File('${dir.path}/orbit.sqlite');
    final keyHex = databaseKeyFor(_masterKey);
    try {
      final plain = OrbitDatabase(NativeDatabase(file));
      await plain.saveNode(_node('secret', 'secret-file-name'));
      await plain.saveVersion(
        FileVersion(
          id: 'version-1',
          nodeId: 'secret',
          size: 42,
          blockSize: 16,
          partBlockCount: 1,
          totalBlocks: 3,
          wrappedFileKey: Uint8List.fromList(List.generate(56, (i) => i)),
          dedupHash: 'dedup',
          createdClock: _clock(3),
        ),
        const [
          PartRef(
            versionId: 'version-1',
            partNumber: 1,
            chatId: 'chat',
            messageId: 11,
            remoteFileId: 'remote-1',
            remoteUniqueId: 'unique-1',
            offset: 0,
            size: 42,
            blockCount: 3,
          ),
        ],
      );
      await plain.close();
      expect(
        latin1.decode(await file.readAsBytes()),
        contains('secret-file-name'),
      );

      final migrated = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      expect(
        (await migrated.allNodes()).single.name,
        'secret-file-name',
      );
      expect(await migrated.searchByName('secret'), hasLength(1));
      final version = await migrated.versionWithParts('version-1');
      expect(version, isNotNull);
      expect(version!.parts.single.remoteFileId, 'remote-1');
      await migrated.close();

      final raw = latin1.decode(await file.readAsBytes());
      expect(raw.contains('secret-file-name'), isFalse);
      expect(raw.startsWith('SQLite format 3'), isFalse);
      expect(File('${file.path}.migrating').existsSync(), isFalse);

      final reopened = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      expect(
        (await reopened.allNodes()).single.name,
        'secret-file-name',
      );
      await reopened.close();
    } finally {
      await dir.delete(recursive: true);
    }
  }, skip: hostSqlCipherSkipReason);

  test('failed replace preserves plaintext original and temp for retry',
      () async {
    final dir = await Directory.systemTemp.createTemp('orbit-migrate-fail');
    final file = File('${dir.path}/orbit.sqlite');
    final tempFile = File('${file.path}.migrating');
    final keyHex = databaseKeyFor(_masterKey);
    addTearDown(() {
      debugDatabaseMigrationReplace = null;
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    try {
      final plain = OrbitDatabase(NativeDatabase(file));
      await plain.saveNode(_node('secret', 'secret-file-name'));
      await plain.close();
      final original = await file.readAsBytes();

      debugDatabaseMigrationReplace = (temp, target) {
        expect(latin1.decode(target.readAsBytesSync()),
            contains('secret-file-name'));
        expect(temp.existsSync(), isTrue);
        throw const FileSystemException('injected rename failure');
      };
      expect(
        () => OrbitDatabase.at(file, databaseKeyHex: keyHex),
        throwsA(isA<DatabaseEncryptionError>()),
      );
      expect(await file.readAsBytes(), original);
      expect(latin1.decode(await file.readAsBytes()),
          contains('secret-file-name'));
      expect(tempFile.existsSync(), isTrue);

      debugDatabaseMigrationReplace = null;
      final recovered = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      expect(
        (await recovered.allNodes()).single.name,
        'secret-file-name',
      );
      await recovered.close();
      expect(tempFile.existsSync(), isFalse);
      expect(latin1.decode(await file.readAsBytes()),
          isNot(contains('secret-file-name')));
    } finally {
      debugDatabaseMigrationReplace = null;
    }
  }, skip: hostSqlCipherSkipReason);

  test('interrupted migration temp is discarded and retried on open', () async {
    final dir = await Directory.systemTemp.createTemp('orbit-migrate-crash');
    final file = File('${dir.path}/orbit.sqlite');
    final keyHex = databaseKeyFor(_masterKey);
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    try {
      final plain = OrbitDatabase(NativeDatabase(file));
      await plain.saveNode(_node('secret', 'secret-file-name'));
      await plain.close();
      final tempFile = File('${file.path}.migrating')
        ..writeAsStringSync('partial encrypted residue', flush: true);

      final migrated = OrbitDatabase.at(file, databaseKeyHex: keyHex);
      expect(
        (await migrated.allNodes()).single.name,
        'secret-file-name',
      );
      await migrated.close();
      expect(tempFile.existsSync(), isFalse);
      final raw = latin1.decode(await file.readAsBytes());
      expect(raw.contains('secret-file-name'), isFalse);
    } finally {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  }, skip: hostSqlCipherSkipReason);
}
