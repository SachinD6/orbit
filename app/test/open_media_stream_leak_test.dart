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

int _socketFdCount() {
  final directory = Directory('/proc/self/fd');
  if (!directory.existsSync()) return -1;
  var count = 0;
  for (final entity in directory.listSync(followLinks: false)) {
    try {
      if (Link(entity.path).targetSync().startsWith('socket:[')) count++;
    } on FileSystemException {
      // An fd can close while scanning.
    }
  }
  return count;
}

void main() {
  test('failed openMediaStream setup stops its loopback server', () async {
    final root = Directory.systemTemp.createTempSync('orbit-media-leak-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final appDirectory = Directory(p.join(root.path, 'app'))
      ..createSync(recursive: true);
    final gateway = await LocalGateway.open(root);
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
        deviceId: 'media-leak-test',
      );
    }

    final service = VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: LocalMetadataGateway(root),
      session: session,
      clockFactory: clock,
      appDirectory: appDirectory,
    );
    final nodeId = await service.importFile(
      null,
      'clip.mp4',
      Uint8List.fromList([1, 2, 3, 4]),
    );
    final stored = (await db.allVersionsWithParts()).single;
    await db.saveVersion(
      FileVersion(
        id: stored.version.id,
        nodeId: stored.version.nodeId,
        size: stored.version.size,
        blockSize: stored.version.blockSize,
        partBlockCount: stored.version.partBlockCount,
        totalBlocks: stored.version.totalBlocks,
        wrappedFileKey: Uint8List.fromList([1, 2, 3]),
        dedupHash: stored.version.dedupHash,
        createdClock: stored.version.createdClock,
      ),
      stored.parts,
    );

    final before = _socketFdCount();
    if (before < 0) return;
    await expectLater(
      service.openMediaStream(nodeId),
      throwsA(isA<CryptoFailure>()),
    );
    expect(_socketFdCount(), before);
  });
}
