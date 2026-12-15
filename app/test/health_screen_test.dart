import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/health/health_screen.dart';
import 'package:orbit/main.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/ui/theme.dart';
import 'package:orbit/vault/secret_store.dart';

HybridClock _clock() => const HybridClock(
      physicalMillis: 1800000000000,
      counter: 1,
      deviceId: 'health-ui',
    );

Future<(OrbitDatabase, VaultSession, FakeGateway, UploadResult)> _seed() async {
  final db = OrbitDatabase.memory();
  final session = VaultSession.fromMasterKey(
    List<int>.generate(32, (index) => 100 - index),
  );
  final gateway = FakeGateway();
  final plain = Uint8List.fromList([
    for (var i = 0; i < 1000; i++) i % 256,
  ]);
  final upload = await uploadFile(
    plaintext: plain,
    fileKey: Uint8List.fromList(List<int>.generate(32, (index) => index + 1)),
    wrappingKey: session.filewrapKey,
    dedupSecret: session.dedupKey,
    blockSize: 128,
    partBlockCount: 2,
    uploadId: 'up-health-ui',
    nodeId: 'node-health-ui',
    gateway: gateway,
    clockFactory: _clock,
  );
  await db.saveNode(
    OrbitNode(
      id: 'node-health-ui',
      parentId: null,
      name: 'health.bin',
      kind: NodeKind.fileNode,
      createdClock: _clock(),
      updatedClock: _clock(),
    ),
  );
  await db.saveVersion(upload.version, upload.parts);
  return (db, session, gateway, upload);
}

class _MissingGateway implements TelegramGateway {
  _MissingGateway(this.inner, this.missingId);

  final TelegramGateway inner;
  final String missingId;

  @override
  Future<int> captionLengthMax() => inner.captionLengthMax();

  @override
  Future<String> createVaultChannel() => inner.createVaultChannel();

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) {
    if (remoteFileId == missingId) {
      throw const GatewayFailure('part removed');
    }
    return inner.downloadRange(remoteFileId, offset, limit);
  }

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      inner.listPartRefs(uploadId);

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      inner.sendPart(uploadId, partNumber, partCount, bytes);
}

Future<void> _pump(
  WidgetTester tester, {
  required OrbitDatabase db,
  required VaultSession session,
  required TelegramGateway gateway,
}) async {
  tester.view.physicalSize = const Size(600, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        telegramGatewayProvider.overrideWithValue(gateway),
        vaultSessionProvider.overrideWith((ref) => session),
      ],
      child: MaterialApp(theme: orbitTheme(), home: const HealthScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('healthy vault shows a full ring and verified counts',
      (tester) async {
    final (db, session, gateway, _) = await _seed();
    addTearDown(db.close);

    await _pump(tester, db: db, session: session, gateway: gateway);

    expect(find.text('100%'), findsOneWidget);
    expect(find.text('All checked parts are intact.'), findsOneWidget);
    expect(find.text('Parts checked'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Scan again'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('health-scan')));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('a missing part shows the honest unrepaired state',
      (tester) async {
    final (db, session, gateway, upload) = await _seed();
    addTearDown(db.close);
    final missing = _MissingGateway(gateway, upload.parts.first.remoteFileId);

    await _pump(tester, db: db, session: session, gateway: missing);

    expect(find.text('75%'), findsOneWidget);
    expect(find.text('1 part needs attention.'), findsOneWidget);
    expect(find.text('health.bin'), findsOneWidget);
    expect(find.text('Missing'), findsOneWidget);
    expect(find.textContaining('Orbit stores parity'), findsOneWidget);
    expect(find.byKey(const ValueKey('health-repair')), findsOneWidget);

    // The seed has no parity rows, so repair must fail honestly.
    await tester.ensureVisible(find.byKey(const ValueKey('health-repair')));
    await tester.tap(find.byKey(const ValueKey('health-repair')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No parts could be repaired'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
  });

  testWidgets('an empty vault reports nothing to check', (tester) async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final session = VaultSession.fromMasterKey(
      List<int>.generate(32, (index) => index + 1),
    );

    await _pump(
      tester,
      db: db,
      session: session,
      gateway: FakeGateway(),
    );

    expect(find.text('—'), findsOneWidget);
    expect(find.text('Nothing to check yet.'), findsOneWidget);
    expect(find.text('Import a file, then scan again.'), findsOneWidget);
  });
}
