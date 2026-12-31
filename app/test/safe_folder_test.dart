import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/library/favorites_store.dart';
import 'package:orbit/library/hidden_items_screen.dart';
import 'package:orbit/library/safe_folder_store.dart';
import 'package:orbit/main.dart';
import 'package:orbit/security/app_lock_service.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';

import 'ui_harness.dart';

class _FakeSafeLockService implements AppLockService {
  _FakeSafeLockService({
    required this.secure,
    required this.authResult,
  });

  bool secure;
  bool authResult;
  int authCalls = 0;
  final List<bool> secureFlags = <bool>[];

  @override
  Future<bool> authenticate({
    required String title,
    String subtitle = '',
    String description = '',
  }) async {
    authCalls++;
    return authResult;
  }

  @override
  Future<bool> copySensitiveText(String text) async => true;

  @override
  Future<bool> isDeviceSecure() async => secure;

  @override
  Future<bool> setSecureFlag(bool enabled) async {
    secureFlags.add(enabled);
    return true;
  }
}

void main() {
  testWidgets('SafeFolderScreen prompts to set a screen lock when insecure',
      (tester) async {
    final lock = _FakeSafeLockService(secure: false, authResult: false);
    await startUi(
      tester,
      overrides: [appLockServiceProvider.overrideWithValue(lock)],
    );
    final row = find.byKey(const ValueKey('collection-safe-folder'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safe-folder-no-lock')), findsOneWidget);
    expect(lock.authCalls, 0);
    await stopUi(tester);
  });

  testWidgets('SafeFolderScreen hides items until authenticated and re-locks',
      (tester) async {
    final lock = _FakeSafeLockService(secure: true, authResult: false);
    final app = await startUi(
      tester,
      overrides: [appLockServiceProvider.overrideWithValue(lock)],
    );
    final secretId = await app.service.importFile(
      null,
      'passport.txt',
      utf8.encode('secret'),
    );
    await tester.pumpAndSettle();
    await SafeFolderStore(app.db).add(secretId);
    await tester.pumpAndSettle();
    expect(await SafeFolderStore(app.db).contains(secretId), isTrue);
    // Excluded from normal home/library view.
    expect(find.byKey(ValueKey('safe-folder-row-$secretId')), findsNothing);

    final row = find.byKey(const ValueKey('collection-safe-folder'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safe-folder-locked')), findsOneWidget);
    expect(find.text('passport.txt'), findsNothing);

    lock.authResult = true;
    await tester.tap(find.byKey(const ValueKey('safe-folder-unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safe-folder-content')), findsOneWidget);
    expect(
      find.byKey(ValueKey('safe-folder-row-$secretId')),
      findsOneWidget,
    );
    expect(
        find.byKey(const ValueKey('safe-folder-view-toggle')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('safe-folder-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('passport.txt'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('safe-folder-view-toggle')));
    await tester.pumpAndSettle();

    // Backgrounding re-locks; returning to the app shows the locked gate.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safe-folder-locked')), findsOneWidget);
    expect(
      find.byKey(ValueKey('safe-folder-row-$secretId')),
      findsNothing,
    );

    // Unlock again, select the tile, and remove it from Safe folder.
    await tester.tap(find.byKey(const ValueKey('safe-folder-unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection-remove')), findsNothing);
    final tile = find.byKey(ValueKey('safe-folder-row-$secretId'));
    await tester.longPress(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('select-check-$secretId')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('selection-remove')));
    await tester.pumpAndSettle();
    expect(await SafeFolderStore(app.db).contains(secretId), isFalse);
    expect(find.byKey(const ValueKey('safe-folder-empty')), findsOneWidget);

    await stopUi(tester);
  });

  test('SafeFolder ids are excluded from normal views and cleaned on purge',
      () async {
    final root = Directory.systemTemp.createTempSync('orbit-safe-test-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final key = generateMasterKey(random: Random(7));
    final session = VaultSession.fromMasterKey(key);
    final gateway = await LocalGateway.open(root);
    final metadata = LocalMetadataGateway(root);
    var tick = 1000;
    final service = VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: metadata,
      session: session,
      appDirectory: root,
      clockFactory: () => HybridClock(
        physicalMillis: tick++,
        counter: 0,
        deviceId: 'test',
      ),
    );
    final id = await service.importFile(
      null,
      'private.txt',
      utf8.encode('private'),
    );
    await SafeFolderStore(db).add(id);
    final excluded = await watchExcludedNodeIds(db).first;
    expect(excluded, contains(id));

    await service.delete(id);
    await service.purge(id);
    expect(await SafeFolderStore(db).contains(id), isFalse);
  });

  test('SafeFolder descendants are excluded and update when children are added',
      () async {
    final root = Directory.systemTemp.createTempSync('orbit-safe-desc-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    final key = generateMasterKey(random: Random(19));
    final session = VaultSession.fromMasterKey(key);
    final gateway = await LocalGateway.open(root);
    final metadata = LocalMetadataGateway(root);
    var tick = 2000;
    final service = VaultService(
      db: db,
      gateway: gateway,
      metadataGateway: metadata,
      session: session,
      appDirectory: root,
      clockFactory: () => HybridClock(
        physicalMillis: tick++,
        counter: 0,
        deviceId: 'test',
      ),
    );
    final folder = await service.createFolder(null, 'PrivateDocs');
    final existingChild = await service.importFile(
      folder,
      'tax.txt',
      utf8.encode('tax'),
    );
    await SafeFolderStore(db).add(folder);

    final excluded1 = await watchExcludedNodeIds(db).first;
    expect(excluded1, containsAll([folder, existingChild]));
    expect(
        await loadSafeFolderTreeIds(db), containsAll([folder, existingChild]));

    final newChild = await service.importFile(
      folder,
      'bank.txt',
      utf8.encode('bank'),
    );
    final excluded2 = await watchExcludedNodeIds(db)
        .firstWhere((ids) => ids.contains(newChild));
    expect(excluded2, containsAll([folder, existingChild, newChild]));
  });

  testWidgets('SafeFolder keeps nested folder browsing and open viewer locked',
      (tester) async {
    final lock = _FakeSafeLockService(secure: true, authResult: true);
    final app = await startUi(
      tester,
      overrides: [appLockServiceProvider.overrideWithValue(lock)],
    );
    final folder = await app.service.createFolder(null, 'SecretFolder');
    final child = await app.service.importFile(
      folder,
      'note.txt',
      utf8.encode('hidden note'),
    );
    await tester.pumpAndSettle();
    await SafeFolderStore(app.db).add(folder);
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('collection-safe-folder'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();

    // FLAG_SECURE stays enabled across resume even when app lock is off.
    lock.secureFlags.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(lock.secureFlags, contains(true));
    expect(lock.secureFlags.last, isTrue);

    // Open folder stays inside SafeFolderScreen (not LibraryScreen).
    await tester.tap(find.byKey(ValueKey('safe-folder-row-$folder')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safe-folder-screen')), findsOneWidget);
    expect(find.byKey(ValueKey('safe-folder-row-$child')), findsOneWidget);

    // Opening viewer with a modal sheet and backgrounding pops both routes and locks Safe Folder.
    await tester.tap(find.byKey(ValueKey('safe-folder-row-$child')));
    await tester.pumpAndSettle();
    final viewerContext = tester.element(find.byType(Scaffold).last);
    showModalBottomSheet<void>(
      context: viewerContext,
      builder: (_) => const SizedBox(
        key: ValueKey('safe-folder-test-sheet'),
        height: 120,
        child: Text('note.txt details'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('safe-folder-test-sheet')), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safe-folder-test-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('safe-folder-locked')), findsOneWidget);
    expect(find.byKey(ValueKey('safe-folder-row-$child')), findsNothing);

    await stopUi(tester);
  });

  test(
      'combineSafeFolderTreeStreams clears readiness on error until failed input recovers',
      () async {
    final safeController = StreamController<Set<String>>();
    final parentController = StreamController<Map<String, String?>>();
    addTearDown(() async {
      await safeController.close();
      await parentController.close();
    });

    final emitted = <Set<String>>[];
    final errors = <Object>[];
    final sub = combineSafeFolderTreeStreams(
      safeIdsStream: safeController.stream,
      parentByIdStream: parentController.stream,
    ).listen(emitted.add, onError: errors.add);
    addTearDown(sub.cancel);

    safeController.add({'folder-a'});
    parentController.add({'folder-a': null, 'child-a': 'folder-a'});
    await Future<void>.delayed(Duration.zero);
    expect(emitted, [
      {'folder-a', 'child-a'},
    ]);

    // Error on safeIds clears readiness; updates on parentById must not emit stale data.
    safeController.addError(StateError('safe read failed'));
    parentController.add({
      'folder-a': null,
      'child-a': 'folder-a',
      'child-b': 'folder-a',
    });
    await Future<void>.delayed(Duration.zero);
    expect(errors, hasLength(1));
    expect(emitted, hasLength(1));

    // Once safeIds recovers with fresh data, emissions resume with both fresh inputs.
    safeController.add({'folder-a'});
    await Future<void>.delayed(Duration.zero);
    expect(emitted.last, {'folder-a', 'child-a', 'child-b'});
  });

  testWidgets('Library selection bar offers Move to Safe folder',
      (tester) async {
    final app = await startUi(tester);
    final folderId = await app.service.createFolder(null, 'Source');
    final fileId = await app.service.importFile(
      folderId,
      'doc.txt',
      utf8.encode('move me'),
    );
    await tester.pumpAndSettle();

    final foldersRow = find.byKey(const ValueKey('collection-folders'));
    await tester.ensureVisible(foldersRow);
    await tester.pumpAndSettle();
    await tester.tap(foldersRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('row-$folderId')));
    await tester.pumpAndSettle();

    await tester.longPress(find.byKey(ValueKey('row-$fileId')));
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('selection-more'));
    expect(more, findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();
    final safeAction = find.byKey(const ValueKey('selection-safe-folder'));
    expect(safeAction, findsOneWidget);
    await tester.tap(safeAction);
    await tester.pumpAndSettle();
    expect(await SafeFolderStore(app.db).contains(fileId), isTrue);
    await stopUi(tester);
  });

  testWidgets('Archive excludes files moved to Safe folder', (tester) async {
    final app = await startUi(tester);
    final fileId = await app.service.importFile(
      null,
      'archived-secret.txt',
      utf8.encode('secret'),
    );
    await HiddenStore(app.db).hide(fileId);
    await SafeFolderStore(app.db).add(fileId);
    await tester.pumpAndSettle();

    final archiveRow = find.byKey(const ValueKey('library-more'));
    await tester.tap(archiveRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-menu-hidden')));
    await tester.pumpAndSettle();
    expect(find.byType(HiddenItemsScreen), findsOneWidget);
    expect(find.byKey(ValueKey('hidden-item-$fileId')), findsNothing);
    expect(find.byKey(const ValueKey('hidden-empty')), findsOneWidget);
    await stopUi(tester);
  });
}
