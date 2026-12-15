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

void main() {
  test('decryptToTempFile writes byte exact bytes and delete removes it',
      () async {
    final root = Directory.systemTemp.createTempSync('orbit-pdf-temp-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final gateway = await LocalGateway.open(root);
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
        deviceId: 'pdf-temp-test',
      );
    }

    final service = VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: LocalMetadataGateway(root),
      session: session,
      clockFactory: clock,
    );
    final bytes = Uint8List.fromList(
      List<int>.generate(4096, (index) => (index * 17) % 256),
    );
    final nodeId = await service.importFile(null, 'doc.pdf', bytes);

    final tempDir = Directory(p.join(root.path, 'tmp'))..createSync();
    final file = await service.decryptToTempFile(nodeId, directory: tempDir);

    expect(file.existsSync(), isTrue);
    expect(p.dirname(file.path), tempDir.path);
    expect(file.readAsBytesSync(), bytes);
    expect(p.extension(file.path), '.pdf');
    expect(p.basename(file.path), isNot('doc.pdf'));

    await service.deleteTempFile(file);
    expect(file.existsSync(), isFalse);

    // Deleting again is a quiet no-op.
    await service.deleteTempFile(file);
    expect(file.existsSync(), isFalse);
  });
}
