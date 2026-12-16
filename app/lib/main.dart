import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_shell.dart';
import 'core_crypto/block_crypto.dart' show cipherBlockOverhead;
import 'core_models/models.dart';
import 'db/database.dart';
import 'settings/backup_rules.dart';
import 'onboarding/onboarding_screen.dart';
import 'onboarding/telegram_signin_screen.dart';
import 'tdlib_spike/tdlib_ffi.dart';
import 'telegram_gateway/gateway.dart';
import 'telegram_gateway/metadata_gateway_tdlib.dart';
import 'telegram_gateway/tdlib_auth.dart';
import 'telegram_gateway/tdlib_gateway.dart';
import 'telegram_gateway/tdlib_transport.dart';
import 'transfers/foreground_service.dart';
import 'transfers/transfer_queue.dart';
import 'ui/components.dart';
import 'ui/theme.dart';
import 'ui/tokens.dart';
import 'ui/theme_store.dart';
import 'sharing/orbit_picker.dart';
import 'sharing/share_inbox.dart';
import 'vault/metadata_sync.dart';
import 'vault/secret_store.dart';
import 'vault/vault_environment.dart';
import 'vault/vault_service.dart';

final secretStoreProvider = Provider<SecretStore>(
  (ref) => SecureStorageSecretStore(),
);

final databaseProvider = Provider<OrbitDatabase>(
  (ref) => throw StateError('databaseProvider must be overridden'),
);

final vaultSessionProvider = StateProvider<VaultSession?>((ref) => null);

final themeModeStoreProvider = Provider<ThemeModeStore>(
  (ref) => ThemeModeStore(ref.watch(databaseProvider)),
);

final themeModeProvider = StreamProvider<ThemeMode>(
  (ref) => ref.watch(themeModeStoreProvider).watch(),
);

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

final backupRulesStoreProvider = Provider<BackupRulesStore>(
  (ref) => BackupRulesStore(ref.watch(databaseProvider)),
);

final backupRulesProvider = StreamProvider<BackupRules>(
  (ref) => ref.watch(backupRulesStoreProvider).watch(),
);

final backupScannerProvider = Provider<BackupScanner>(
  (ref) => BackupScanner(ref.watch(databaseProvider)),
);

final cameraBackupImporterProvider = Provider<CameraBackupImporter>((ref) {
  final scanner = ref.watch(backupScannerProvider);
  return CameraBackupImporter(
    scanner: scanner,
    enqueue: (file, name) => ref.read(transferQueueProvider).enqueueUpload(
          parentId: null,
          name: name,
          source: file,
        ),
  );
});

typedef ConnectivityCheck = Future<List<ConnectivityResult>> Function();
typedef BatteryStateCheck = Future<BatteryState> Function();

/// Block reason for [rules] from live platform facts, or null when allowed.
/// Plugin errors fail closed only for a rule the user enabled.
Future<String?> platformBackupBlockReason(
  BackupRules rules, {
  ConnectivityCheck? checkConnectivity,
  BatteryStateCheck? batteryState,
}) async {
  final check = checkConnectivity ?? () => Connectivity().checkConnectivity();
  final readBattery = batteryState ?? () => Battery().batteryState;
  var wifiAvailable = true;
  if (rules.wifiOnly) {
    try {
      wifiAvailable = (await check()).contains(ConnectivityResult.wifi);
    } on Object {
      wifiAvailable = false;
    }
  }
  var chargingAvailable = true;
  if (rules.chargingOnly) {
    try {
      final state = await readBattery();
      chargingAvailable =
          state == BatteryState.charging || state == BatteryState.full;
    } on Object {
      chargingAvailable = false;
    }
  }
  return backupBlockReason(
    rules,
    wifiAvailable: wifiAvailable,
    chargingAvailable: chargingAvailable,
  );
}

/// Holds the latest rules from the store and answers the queue gate.
class PlatformBackupGate {
  PlatformBackupGate(
    this._store, {
    ConnectivityCheck? checkConnectivity,
    BatteryStateCheck? batteryState,
  })  : _checkConnectivity = checkConnectivity,
        _batteryState = batteryState;

  final BackupRulesStore _store;
  final ConnectivityCheck? _checkConnectivity;
  final BatteryStateCheck? _batteryState;

  BackupRules _rules = const BackupRules();
  StreamSubscription<BackupRules>? _subscription;
  Future<void>? _startFuture;
  String? _waitReason;

  String? get waitReason => _waitReason;

  Future<void> start() {
    final existing = _startFuture;
    if (existing != null) return existing;
    final future = _start();
    _startFuture = future;
    return future;
  }

  Future<void> _start() async {
    try {
      _rules = await _store.load();
      _subscription = _store.watch().listen(
            (rules) => _rules = rules,
            onError: (Object _) {},
          );
    } on Object {
      return;
    }
  }

  Future<bool> canRun() async {
    await start();
    _waitReason = await platformBackupBlockReason(
      _rules,
      checkConnectivity: _checkConnectivity,
      batteryState: _batteryState,
    );
    return _waitReason == null;
  }

  void dispose() {
    unawaited(_subscription?.cancel());
    _subscription = null;
  }
}

final transferQueueProvider = Provider<TransferQueue>((ref) {
  final session = ref.watch(vaultSessionProvider);
  if (session == null) {
    throw StateError('transferQueueProvider requires a vault session');
  }
  final support = ref.watch(appDirectoryProvider);
  final stagingRoot = Directory(
    p.join(support.path, 'orbit', session.vaultId, 'staging'),
  );
  final gate = PlatformBackupGate(ref.watch(backupRulesStoreProvider));
  unawaited(gate.start());
  final picker = ref.watch(orbitPickerProvider);
  final queue = TransferQueue(
    db: ref.watch(databaseProvider),
    vault: ref.watch(vaultServiceProvider),
    gateway: ref.watch(telegramGatewayProvider),
    stagingRoot: stagingRoot,
    session: session,
    canRunWorker: gate.canRun,
    waitReason: () => gate.waitReason,
    uriStage: picker.stage,
    uriCancel: picker.cancelStage,
  );
  unawaited(queue.start());
  final foregroundService = TransferForegroundService();
  unawaited(foregroundService.start(queue));
  ref.onDispose(() async {
    await foregroundService.stop();
    await queue.dispose();
    gate.dispose();
  });
  return queue;
});

final transferJobsProvider = StreamProvider<List<JobRow>>(
  (ref) => ref.watch(transferQueueProvider).watchJobs(),
);

final selectedTabProvider = StateProvider<int>((ref) => 0);

final transfersOpenProvider = StateProvider<bool>((ref) => false);

final orbitPickerProvider = Provider<OrbitPicker>((ref) => OrbitPicker());

final shareInboxProvider = Provider<ShareInbox>((ref) {
  final inbox = ShareInbox();
  unawaited(inbox.start());
  ref.onDispose(() => unawaited(inbox.dispose()));
  return inbox;
});

final sharedFilesProvider = StreamProvider<SharedFile>(
  (ref) => ref.watch(shareInboxProvider).stream,
);

final _shareScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

Future<void> _enqueueSharedFile(WidgetRef ref, SharedFile file) async {
  final messenger = _shareScaffoldMessengerKey.currentState;
  final source = File(file.path);
  try {
    await ref.read(transferQueueProvider).enqueueUpload(
          parentId: null,
          name: file.name,
          source: source,
          stageInBackground: true,
          moveSource: true,
        );
  } on Object {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not add that file.')),
    );
    return;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: const Text('Added to Transfers'),
      action: SnackBarAction(
        label: 'View',
        onPressed: () => ref.read(transfersOpenProvider.notifier).state = true,
      ),
    ),
  );
}

/// Rebuilds an empty local database from the encrypted metadata store.
/// A restart, or a fresh install over the same app data, converges here.
final vaultReadyProvider = FutureProvider<void>((ref) async {
  final session = ref.watch(vaultSessionProvider);
  if (session == null) return;
  final db = ref.watch(databaseProvider);
  if (await db.hasAnyNodes()) return;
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

final recentFilesProvider = StreamProvider<List<NodeRow>>(
  (ref) => ref.watch(databaseProvider).watchRecentFiles(),
);

/// Points the library at [folderId], building breadcrumbs from live parents.
Future<void> revealFolder(WidgetRef ref, String folderId) async {
  final db = ref.read(databaseProvider);
  final seen = <String>{};
  final crumbs = <FolderCrumb>[];
  String? id = folderId;
  while (id != null && seen.add(id)) {
    final node = await db.orbitNodeById(id);
    if (node == null) break;
    crumbs.insert(0, FolderCrumb(id: node.id, name: node.name));
    id = node.parentId;
  }
  if (crumbs.isEmpty) return;
  ref.read(libraryPathProvider.notifier).state = crumbs;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    OrbitRoot(
      secretStore: SecureStorageSecretStore(),
      supportDirectoryLoader: getApplicationSupportDirectory,
      telegramCredentialStore: TelegramCredentialStore(),
    ),
  );
}

/// Shows the branded loading screen on the very first frame, then resolves
/// the support directory and key while the UI is already on screen. This
/// removes the blank window that awaited platform channels before runApp.
class OrbitRoot extends StatefulWidget {
  const OrbitRoot({
    super.key,
    required this.secretStore,
    required this.supportDirectoryLoader,
    this.telegramCredentialStore,
  });

  final SecretStore secretStore;
  final Future<Directory> Function() supportDirectoryLoader;
  final TelegramCredentialStore? telegramCredentialStore;

  @override
  State<OrbitRoot> createState() => _OrbitRootState();
}

class _OrbitRootState extends State<OrbitRoot> {
  Directory? _supportDirectory;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loadSupportDirectory();
  }

  Future<void> _loadSupportDirectory() async {
    if (_error != null) setState(() => _error = null);
    try {
      final directory = await widget.supportDirectoryLoader();
      if (!mounted) return;
      setState(() => _supportDirectory = directory);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final support = _supportDirectory;
    if (support != null) {
      return Bootstrap(
        secretStore: widget.secretStore,
        supportDirectory: support,
        telegramCredentialStore: widget.telegramCredentialStore,
      );
    }
    final dark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    return MaterialApp(
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: orbitTheme(dark: dark),
      themeMode: ThemeMode.light,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: orbitOverlayStyle(dark: dark),
        child: child ?? const SizedBox.shrink(),
      ),
      home: _error == null
          ? const _BootstrapLoadingScreen()
          : _SupportFailureScreen(onRetry: _loadSupportDirectory),
    );
  }
}

class _SupportFailureScreen extends StatelessWidget {
  const _SupportFailureScreen({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.folder_off_outlined,
                    size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  'Orbit could not open app storage',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                Text(
                  'Free up a little space or restart the app, then try again.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('support-retry'),
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OrbitApp extends ConsumerStatefulWidget {
  const OrbitApp({super.key});

  @override
  ConsumerState<OrbitApp> createState() => _OrbitAppState();
}

class _OrbitAppState extends ConsumerState<OrbitApp>
    with WidgetsBindingObserver {
  DateTime? _lastCameraScan;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_scanCameraFolder());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_scanCameraFolder());
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  Future<void> _scanCameraFolder() async {
    final now = DateTime.now();
    final last = _lastCameraScan;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _lastCameraScan = now;
    try {
      final path =
          (await ref.read(backupRulesStoreProvider).load()).cameraFolderPath;
      if (path == null || path.isEmpty) return;
      await ref.read(cameraBackupImporterProvider).importNew(path);
    } on Object {
      // Scan failures show nothing and never crash the app.
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(vaultSessionProvider);
    ref.listen<AsyncValue<SharedFile>>(sharedFilesProvider, (_, value) {
      final file = value.valueOrNull;
      if (file != null) unawaited(_enqueueSharedFile(ref, file));
    });
    final mode = ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.system;
    final platformDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    final dark =
        mode == ThemeMode.dark || (mode == ThemeMode.system && platformDark);
    return MaterialApp(
      scaffoldMessengerKey: _shareScaffoldMessengerKey,
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: orbitTheme(dark: dark),
      themeMode: ThemeMode.light,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: orbitOverlayStyle(dark: dark),
        child: child ?? const SizedBox.shrink(),
      ),
      home: session == null
          ? OnboardingScreen(
              secretStore: ref.watch(secretStoreProvider),
              onVaultCreated: (created) =>
                  ref.read(vaultSessionProvider.notifier).state = created,
            )
          : const AppShell(),
    );
  }
}

/// The key read performed before [Bootstrap] runs. Production reads it in
/// [main]; a missing read lets [Bootstrap] read the store itself.
class BootstrapStart {
  const BootstrapStart.withKey(this.masterKey) : error = null;

  const BootstrapStart.failed(this.error) : masterKey = null;

  final Uint8List? masterKey;
  final Object? error;
}

sealed class BootstrapState {
  const BootstrapState();
}

class BootstrapLoading extends BootstrapState {
  const BootstrapLoading();
}

class BootstrapNeedsVault extends BootstrapState {
  const BootstrapNeedsVault();
}

class BootstrapReady extends BootstrapState {
  const BootstrapReady(this.environment);

  final VaultEnvironment environment;
}

class BootstrapFailure extends BootstrapState {
  const BootstrapFailure(this.message);

  final String message;
}

typedef VaultEnvironmentOpener = Future<VaultEnvironment> Function(
  Directory support,
  VaultSession session,
);

/// Default [TelegramEnvironmentOpener]. Builds the production TDLib
/// transport, waits for the stored Telegram session to become ready, and
/// returns gateways sharing its router. [VaultEnvironment.open] finds an
/// existing vault channel by trial decryption when [chatId] is missing,
/// and provisions and persists a new one only when none decrypts. Live
/// Telegram behaviour is unproven until a real account signs in on a
/// device.
Future<TelegramGatewayBundle> buildTelegramEnvironment({
  required Directory support,
  required VaultSession session,
  required Directory root,
  required TelegramAppCredentials credentials,
  required String? chatId,
  TelegramCredentialStore? credentialStore,
}) async {
  final store = credentialStore ?? TelegramCredentialStore();
  final keyHex = await store.readOrCreateTdlibDatabaseKeyHex();
  final parameters = telegramTdlibParameters(
    apiId: credentials.apiId,
    apiHash: credentials.apiHash,
    supportDirectory: support,
    databaseEncryptionKeyBase64: hexToBase64(keyHex),
  );
  Directory(parameters.databaseDirectory).createSync(recursive: true);
  Directory(parameters.filesDirectory).createSync(recursive: true);
  final tempDirectory = Directory(p.join(root.path, 'telegram-tmp'))
    ..createSync(recursive: true);
  TdlibAuth? auth;
  UpdateRouter? router;
  StreamSubscription<Map<String, dynamic>>? subscription;
  try {
    final transport = TdJsonTransport(client: TdJsonClient());
    final openedAuth = TdlibAuth(transport: transport, parameters: parameters);
    auth = openedAuth;
    final openedRouter = UpdateRouter.fromTransport(transport);
    router = openedRouter;
    subscription = openedRouter.updates.listen(openedAuth.handleUpdate);
    await _awaitTelegramReady(openedAuth);
  } catch (_) {
    await subscription?.cancel();
    await router?.close();
    await auth?.dispose();
    throw const GatewayFailure('telegram vault could not be opened');
  }
  final openedAuth = auth;
  final openedRouter = router;
  Future<void> closeAll() async {
    await subscription?.cancel();
    await openedRouter.close();
    await openedAuth.dispose();
  }

  final gateway = TdlibGateway(
    router: openedRouter,
    vaultId: session.vaultId,
    metadataKey: session.metadataKey,
    tempDirectory: tempDirectory,
    blockInfoFor: _telegramBlockInfoFor,
    vaultChatId: chatId,
  );
  return TelegramGatewayBundle(
    gateway: gateway,
    buildMetadata: (resolvedChatId) => TdlibMetadataGateway(
      router: openedRouter,
      vaultChatId: resolvedChatId,
      tempDirectory: tempDirectory,
    ),
    onClose: closeAll,
  );
}

Future<void> _awaitTelegramReady(TdlibAuth auth) async {
  if (auth.isAuthenticated) return;
  final completer = Completer<void>();
  void fail() {
    if (!completer.isCompleted) {
      completer.completeError(
        const GatewayFailure('telegram session is not ready'),
      );
    }
  }

  final subscription = auth.stateChanges.listen((state) {
    if (state is AuthReady) {
      if (!completer.isCompleted) completer.complete();
    } else if (state is AuthWaitTdlibParameters) {
      try {
        auth.startTdlib();
      } on Object {
        fail();
      }
    } else if (state is AuthWaitPhoneNumber ||
        state is AuthWaitCode ||
        state is AuthWaitPassword ||
        state is AuthWaitRegistration ||
        state is AuthWaitOtherDeviceConfirmation ||
        state is AuthLoggingOut ||
        state is AuthClosing ||
        state is AuthClosed) {
      fail();
    }
  });
  if (auth.isAuthenticated && !completer.isCompleted) completer.complete();
  try {
    await completer.future.timeout(const Duration(seconds: 30));
  } finally {
    await subscription.cancel();
  }
}

({int blockSize, int blockCount}) _telegramBlockInfoFor({
  required int partNumber,
  required int partCount,
  required int partSize,
}) {
  const cipherBlockSize = importBlockSize + cipherBlockOverhead;
  final blockCount =
      partSize <= 0 ? 1 : (partSize + cipherBlockSize - 1) ~/ cipherBlockSize;
  return (blockSize: importBlockSize, blockCount: blockCount);
}

/// Opens at most one [VaultEnvironment], only after a session exists, and
/// builds the provider scope that the library reads only once it is ready.
class Bootstrap extends StatefulWidget {
  const Bootstrap({
    super.key,
    required this.secretStore,
    required this.supportDirectory,
    this.start,
    this.openEnvironment,
    this.telegramCredentialStore,
    this.openTelegramEnvironment,
    this.telegramAuthFactory,
    this.telegramTransportFactory,
  });

  final SecretStore secretStore;
  final Directory supportDirectory;
  final BootstrapStart? start;

  @visibleForTesting
  final VaultEnvironmentOpener? openEnvironment;

  final TelegramCredentialStore? telegramCredentialStore;

  @visibleForTesting
  final TelegramEnvironmentOpener? openTelegramEnvironment;

  @visibleForTesting
  final TelegramAuthFactory? telegramAuthFactory;

  @visibleForTesting
  final TelegramTransportFactory? telegramTransportFactory;

  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  BootstrapState _state = const BootstrapLoading();
  VaultSession? _session;
  VaultEnvironment? _environment;
  var _generation = 0;
  var _hasBuilt = false;

  @override
  void initState() {
    super.initState();
    final start = widget.start;
    if (start == null) {
      _readKey();
    } else {
      _applyStart(start);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hasBuilt = true;
  }

  @override
  void dispose() {
    _generation++;
    final environment = _environment;
    if (environment != null) environment.close();
    super.dispose();
  }

  Future<void> _readKey() async {
    _setState(const BootstrapLoading());
    try {
      final key = await widget.secretStore.readMasterKey();
      if (!mounted) return;
      await _applyStart(BootstrapStart.withKey(key));
    } on Object catch (error) {
      if (!mounted) return;
      _setState(BootstrapFailure(_failureMessage(error)));
    }
  }

  Future<void> _applyStart(BootstrapStart start) async {
    final generation = ++_generation;
    try {
      final startError = start.error;
      if (startError != null) {
        _session = null;
        _setState(BootstrapFailure(_failureMessage(startError)));
        return;
      }
      final key = start.masterKey;
      if (key == null) {
        _session = null;
        _setState(const BootstrapNeedsVault());
        return;
      }
      final session = VaultSession.fromMasterKey(key);
      _session = session;
      _setState(const BootstrapLoading());
      await _open(session, generation);
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      _setState(BootstrapFailure(_failureMessage(error)));
    }
  }

  Future<void> _open(VaultSession session, int generation) async {
    try {
      final opener = widget.openEnvironment;
      final environment = opener == null
          ? await VaultEnvironment.open(
              support: widget.supportDirectory,
              session: session,
              credentialStore:
                  widget.telegramCredentialStore ?? TelegramCredentialStore(),
              telegramEnvironmentOpener:
                  widget.openTelegramEnvironment ?? buildTelegramEnvironment,
            )
          : await opener(widget.supportDirectory, session);
      if (!mounted || generation != _generation) {
        await environment.close();
        return;
      }
      final previous = _environment;
      _environment = environment;
      _setState(BootstrapReady(environment));
      if (previous != null) await previous.close();
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      _setState(BootstrapFailure(_failureMessage(error)));
    }
  }

  Future<void> _retry() {
    final session = _session;
    if (session == null) return _readKey();
    final generation = ++_generation;
    _setState(const BootstrapLoading());
    return _open(session, generation);
  }

  Future<void> _handleVaultCreated(VaultSession session) {
    _session = session;
    final generation = ++_generation;
    _setState(const BootstrapLoading());
    return _open(session, generation);
  }

  Future<void> _startOver() async {
    final orbitRoot = p.normalize(
      p.join(widget.supportDirectory.absolute.path, 'orbit'),
    );
    final session = _session;
    try {
      if (session != null) {
        final targetPath = p.normalize(p.join(orbitRoot, session.vaultId));
        if (p.equals(targetPath, orbitRoot) ||
            !p.isWithin(orbitRoot, targetPath)) {
          _setState(
            const BootstrapFailure(
                'The local vault folder could not be found.'),
          );
          return;
        }
        final target = Directory(targetPath);
        if (target.existsSync()) target.deleteSync(recursive: true);
      }
      // With no known vault, never guess which directories to delete.
      // Removing the key is enough to reach onboarding again.
      await widget.secretStore.deleteMasterKey();
      final telegramStore = widget.telegramCredentialStore;
      if (telegramStore != null) await telegramStore.clear();
    } on Object {
      if (!mounted) return;
      _setState(
        const BootstrapFailure('The local vault could not be reset.'),
      );
      return;
    }
    final environment = _environment;
    _environment = null;
    _session = null;
    if (environment != null) await environment.close();
    _setState(const BootstrapNeedsVault());
  }

  void _setState(BootstrapState next) {
    if (!mounted || identical(_state, next)) return;
    if (!_hasBuilt) {
      _state = next;
      return;
    }
    setState(() => _state = next);
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state is BootstrapReady) {
      final environment = state.environment;
      return ProviderScope(
        overrides: [
          secretStoreProvider.overrideWithValue(widget.secretStore),
          databaseProvider.overrideWithValue(environment.db),
          vaultSessionProvider.overrideWith((ref) => environment.session),
          telegramGatewayProvider.overrideWithValue(environment.gateway),
          metadataGatewayProvider.overrideWithValue(environment.metadata),
          appDirectoryProvider.overrideWithValue(widget.supportDirectory),
        ],
        child: const OrbitApp(),
      );
    }
    final bootstrapDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    return MaterialApp(
      key: ValueKey(state),
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: orbitTheme(dark: bootstrapDark),
      themeMode: ThemeMode.light,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: orbitOverlayStyle(dark: bootstrapDark),
        child: child ?? const SizedBox.shrink(),
      ),
      home: switch (state) {
        BootstrapLoading() => const _BootstrapLoadingScreen(),
        BootstrapNeedsVault() => OnboardingScreen(
            secretStore: widget.secretStore,
            onVaultCreated: _handleVaultCreated,
            telegramCredentialStore: widget.telegramCredentialStore,
            telegramAuthFactory: widget.telegramAuthFactory,
            telegramTransportFactory: widget.telegramTransportFactory,
            supportDirectory: widget.supportDirectory,
          ),
        BootstrapFailure(:final message) => _BootstrapFailureScreen(
            message: message,
            onRetry: _retry,
            onStartOver: _startOver,
            startOverDetail: _session == null
                ? 'This removes the saved key on this device. Vault files '
                    'stay until you restore a phrase or clear app storage.'
                : 'This deletes this vault’s local data on this device and '
                    'the saved key. You can restore it later with your '
                    'recovery phrase.',
          ),
        BootstrapReady() => const SizedBox.shrink(),
      },
    );
  }
}

String _failureMessage(Object error) => switch (error) {
      SecretStoreError() => 'The saved vault key could not be read.',
      GatewayFailure() => 'The vault files could not be read. Try again.',
      TdlibAuthException() => 'Telegram is not ready. Try again.',
      _ => 'Something went wrong while opening the vault.',
    };

class _BootstrapLoadingScreen extends StatelessWidget {
  const _BootstrapLoadingScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: OrbitBackdrop(
        child: Center(
          child: Semantics(
            label: 'Opening your vault',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    gradient: OrbitColors.accentGradient,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: OrbitColors.accent.withOpacity(0.35),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.lock_rounded,
                    size: 34,
                    color: OrbitColors.onAccent,
                  ),
                ),
                const SizedBox(height: OrbitSpacing.six),
                Text(
                  'Orbit',
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontSize: 36,
                    letterSpacing: -1.3,
                  ),
                ),
                const SizedBox(height: OrbitSpacing.four),
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
                const SizedBox(height: OrbitSpacing.three),
                Text(
                  'Unlocking your vault',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BootstrapFailureScreen extends StatelessWidget {
  const _BootstrapFailureScreen({
    required this.message,
    required this.onRetry,
    required this.onStartOver,
    required this.startOverDetail,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onStartOver;
  final String startOverDetail;

  Future<void> _confirmStartOver(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Start over?'),
        content: Text(startOverDetail),
        actions: [
          SizedBox(
            height: 48,
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
          ),
          Semantics(
            container: true,
            button: true,
            label: 'Remove local access and start over',
            child: SizedBox(
              height: 48,
              child: FilledButton(
                key: const ValueKey('confirm-start-over'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Start over'),
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) onStartOver();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Orbit could not open your vault',
                    key: const ValueKey('bootstrap-failure-title'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 28),
                  Semantics(
                    container: true,
                    button: true,
                    label: 'Retry opening the vault',
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: const ValueKey('bootstrap-retry'),
                        onPressed: onRetry,
                        child: const Text('Retry'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    container: true,
                    button: true,
                    label: 'Start over and remove local access',
                    child: SizedBox(
                      height: 48,
                      child: TextButton(
                        key: const ValueKey('bootstrap-start-over'),
                        onPressed: () => _confirmStartOver(context),
                        child: const Text('Start over'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
