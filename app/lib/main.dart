import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core_models/models.dart';
import 'db/database.dart';
import 'onboarding/onboarding_screen.dart';
import 'vault/secret_store.dart';

final secretStoreProvider = Provider<SecretStore>(
  (ref) => SecureStorageSecretStore(),
);

final databaseProvider = Provider<OrbitDatabase>(
  (ref) => throw StateError('databaseProvider must be overridden'),
);

final vaultSessionProvider = StateProvider<VaultSession?>((ref) => null);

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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SecureStorageSecretStore();
  final masterKey = await store.readMasterKey();
  final support = await getApplicationSupportDirectory();
  final db = OrbitDatabase.at(File(p.join(support.path, 'orbit.sqlite')));
  final session =
      masterKey == null ? null : VaultSession.fromMasterKey(masterKey);
  runApp(
    ProviderScope(
      overrides: [
        secretStoreProvider.overrideWithValue(store),
        databaseProvider.overrideWithValue(db),
        vaultSessionProvider.overrideWith((ref) => session),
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
      seedColor: const Color(0xFF2DD4BF),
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

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(libraryPathProvider);
    final children = ref.watch(libraryChildrenProvider);
    final breadcrumb = ['Library', ...path.map((crumb) => crumb.name)].join(
      ' / ',
    );
    return Scaffold(
      appBar: AppBar(
        leading: path.isEmpty
            ? null
            : IconButton(
                tooltip: 'Back',
                onPressed: () => ref.read(libraryPathProvider.notifier).state =
                    path.sublist(0, path.length - 1),
                icon: const Icon(Icons.arrow_back),
              ),
        title: const Text('Orbit'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                breadcrumb,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Expanded(
              child: children.when(
                data: (rows) => rows.isEmpty
                    ? const Center(child: Text('This folder is empty.'))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final isFolder = row.kind == NodeKind.folder.index;
                          return ListTile(
                            leading: Icon(
                              isFolder
                                  ? Icons.folder_outlined
                                  : Icons.description_outlined,
                            ),
                            title: Text(row.name),
                            trailing: isFolder
                                ? const Icon(Icons.chevron_right)
                                : null,
                            onTap: isFolder
                                ? () => ref
                                        .read(libraryPathProvider.notifier)
                                        .state = [
                                      ...path,
                                      FolderCrumb(id: row.id, name: row.name),
                                    ]
                                : null,
                          );
                        },
                      ),
                loading: () => const SizedBox.shrink(),
                error: (error, stack) =>
                    const Center(child: Text('Could not load the library.')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
