import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core_models/models.dart';
import 'db/database.dart';
import 'library/library_screen.dart';
import 'onboarding/onboarding_screen.dart';
import 'telegram_gateway/gateway.dart';
import 'telegram_gateway/local_gateway.dart';
import 'vault/local_metadata_gateway.dart';
import 'vault/metadata_sync.dart';
import 'vault/secret_store.dart';
import 'vault/vault_service.dart';

export 'library/library_screen.dart' show LibraryScreen;

final secretStoreProvider = Provider<SecretStore>(
  (ref) => SecureStorageSecretStore(),
);

final databaseProvider = Provider<OrbitDatabase>(
  (ref) => throw StateError('databaseProvider must be overridden'),
);

final vaultSessionProvider = StateProvider<VaultSession?>((ref) => null);

final telegramGatewayProvider = Provider<TelegramGateway>(
  (ref) => throw StateError('telegramGatewayProvider must be overridden'),
);

final metadataGatewayProvider = Provider<MetadataGateway>(
  (ref) => throw StateError('metadataGatewayProvider must be overridden'),
);

final appDirectoryProvider = Provider<Directory>(
  (ref) => throw StateError('appDirectoryProvider must be overridden'),
);

final deviceClockProvider = Provider<HybridClock Function()>((ref) {
  final deviceId = _randomHex(16);
  var lastMillis = 0;
  var counter = 0;
  return () {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now > lastMillis) {
      lastMillis = now;
      counter = 0;
    } else {
      counter++;
    }
    return HybridClock(
      physicalMillis: lastMillis,
      counter: counter,
      deviceId: deviceId,
    );
  };
});

final vaultServiceProvider = Provider<VaultService>((ref) {
  final session = ref.watch(vaultSessionProvider);
  if (session == null) {
    throw StateError('vaultServiceProvider requires a vault session');
  }
  return VaultService(
    db: ref.watch(databaseProvider),
    gateway: ref.watch(telegramGatewayProvider),
    metadataGateway: ref.watch(metadataGatewayProvider),
    session: session,
    clockFactory: ref.watch(deviceClockProvider),
    appDirectory: ref.watch(appDirectoryProvider),
  );
});

/// Rebuilds an empty local database from the encrypted metadata store.
/// A restart, or a fresh install over the same app data, converges here.
final vaultReadyProvider = FutureProvider<void>((ref) async {
  final session = ref.watch(vaultSessionProvider);
  if (session == null) return;
  final db = ref.watch(databaseProvider);
  if ((await db.allNodes()).isNotEmpty) return;
  await VaultService.restore(
    db,
    session,
    ref.watch(telegramGatewayProvider),
    ref.watch(metadataGatewayProvider),
  );
});

class FolderCrumb {
  const FolderCrumb({required this.id, required this.name});

  final String id;
  final String name;
}

final libraryPathProvider = StateProvider<List<FolderCrumb>>(
  (ref) => const [],
);

final libraryChildrenProvider = StreamProvider<List<NodeRow>>((ref) {
  final db = ref.watch(databaseProvider);
  final path = ref.watch(libraryPathProvider);
  return db.watchChildrenOf(path.isEmpty ? null : path.last.id);
});

/// Points the library at [folderId], building breadcrumbs from live parents.
Future<void> revealFolder(WidgetRef ref, String folderId) async {
  final nodes = await ref.read(databaseProvider).allNodes();
  final byId = {for (final node in nodes) node.id: node};
  final seen = <String>{};
  final crumbs = <FolderCrumb>[];
  String? id = folderId;
  while (id != null && seen.add(id)) {
    final node = byId[id];
    if (node == null) break;
    crumbs.insert(0, FolderCrumb(id: node.id, name: node.name));
    id = node.parentId;
  }
  if (crumbs.isEmpty) return;
  ref.read(libraryPathProvider.notifier).state = crumbs;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SecureStorageSecretStore();
  final masterKey = await store.readMasterKey();
  final support = await getApplicationSupportDirectory();
  final demoRoot = Directory(p.join(support.path, 'orbit-demo'));
  final gateway = await LocalGateway.open(demoRoot);
  final metadataGateway = LocalMetadataGateway(demoRoot);
  final db = OrbitDatabase.at(File(p.join(support.path, 'orbit.sqlite')));
  final session =
      masterKey == null ? null : VaultSession.fromMasterKey(masterKey);
  runApp(
    ProviderScope(
      overrides: [
        secretStoreProvider.overrideWithValue(store),
        databaseProvider.overrideWithValue(db),
        vaultSessionProvider.overrideWith((ref) => session),
        telegramGatewayProvider.overrideWithValue(gateway),
        metadataGatewayProvider.overrideWithValue(metadataGateway),
        appDirectoryProvider.overrideWithValue(support),
      ],
      child: const OrbitApp(),
    ),
  );
}

class OrbitApp extends ConsumerWidget {
  const OrbitApp({super.key});

  static final ThemeData _theme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF6C8CFF),
      brightness: Brightness.dark,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(vaultSessionProvider);
    return MaterialApp(
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: _theme,
      darkTheme: _theme,
      themeMode: ThemeMode.dark,
      home: session == null
          ? OnboardingScreen(
              secretStore: ref.watch(secretStoreProvider),
              onVaultCreated: (created) =>
                  ref.read(vaultSessionProvider.notifier).state = created,
            )
          : const LibraryScreen(),
    );
  }
}

String _randomHex(int byteCount) {
  final random = Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < byteCount; i++) {
    buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}
