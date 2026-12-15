import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/database.dart';
import '../telegram_gateway/gateway.dart';
import '../telegram_gateway/local_gateway.dart';
import '../telegram_gateway/tdlib_gateway.dart';
import 'local_metadata_gateway.dart';
import 'metadata_sync.dart';
import 'secret_store.dart';

/// Gateways opened for a telegram-backed vault. [buildMetadata] runs once
/// the chat id is known, after provisioning when needed, so both gateways
/// share the transport the opener built. [onClose] releases that transport.
class TelegramGatewayBundle {
  const TelegramGatewayBundle({
    required this.gateway,
    required this.buildMetadata,
    this.onClose,
  });

  final TelegramGateway gateway;
  final MetadataGateway Function(String chatId) buildMetadata;
  final Future<void> Function()? onClose;
}

/// Opens the telegram gateways for [VaultEnvironment.open]. Tests inject
/// fakes. [chatId] is the stored vault channel, or null before provisioning.
typedef TelegramEnvironmentOpener = Future<TelegramGatewayBundle> Function({
  required Directory support,
  required VaultSession session,
  required Directory root,
  required TelegramAppCredentials credentials,
  required String? chatId,
});

/// Everything scoped to one vault on this install.
///
/// The phrase derives the vault id, so two phrases never share a database or
/// a local gateway directory. Opening happens only after a session exists,
/// including a session created by onboarding in the same process.
class VaultEnvironment {
  VaultEnvironment._({
    required this.session,
    required this.root,
    required this.db,
    required this.gateway,
    required this.metadata,
    Future<void> Function()? onClose,
  }) : _onClose = onClose;

  final VaultSession session;
  final Directory root;
  final OrbitDatabase db;
  final TelegramGateway gateway;
  final MetadataGateway metadata;
  final Future<void> Function()? _onClose;

  /// Opens the local environment by default. When [credentialStore] records
  /// the telegram backend with saved credentials and a
  /// [telegramEnvironmentOpener] is supplied, the telegram gateways open
  /// instead. With no stored chat id, existing vault channels are tried by
  /// decrypting their metadata and the first match is persisted before
  /// metadata opens. When none decrypts, a new channel is provisioned and
  /// persisted the same way. Any failure closes the database and
  /// propagates, so the caller shows its failure screen with a retry.
  static Future<VaultEnvironment> open({
    required Directory support,
    required VaultSession session,
    TelegramCredentialStore? credentialStore,
    TelegramEnvironmentOpener? telegramEnvironmentOpener,
  }) async {
    final root = Directory(
      p.join(support.path, 'orbit', session.vaultId),
    );
    await root.create(recursive: true);
    final db = OrbitDatabase.at(
      File(p.join(root.path, 'orbit.sqlite')),
      databaseKeyHex: databaseKeyFor(session.masterKey),
    );
    TelegramGatewayBundle? bundle;
    try {
      final TelegramGateway gateway;
      final MetadataGateway metadata;
      final credentials = await _telegramCredentials(
        credentialStore,
        telegramEnvironmentOpener,
      );
      if (credentials != null) {
        final store = credentialStore!;
        final storedChatId = await store.readChatId();
        bundle = await telegramEnvironmentOpener!(
          support: support,
          session: session,
          root: root,
          credentials: credentials,
          chatId: storedChatId,
        );
        gateway = bundle.gateway;
        var chatId = storedChatId;
        if (chatId == null || chatId.isEmpty) {
          final discovered = await _discoveredVaultChatId(bundle, session);
          if (discovered != null) {
            chatId = discovered;
            await store.saveChatId(chatId);
            if (gateway is TdlibGateway) gateway.setVaultChatId(chatId);
          } else {
            chatId = await gateway.createVaultChannel();
            await store.saveChatId(chatId);
          }
        }
        metadata = bundle.buildMetadata(chatId);
      } else {
        gateway = await LocalGateway.open(root);
        metadata = LocalMetadataGateway(root);
      }
      return VaultEnvironment._(
        session: session,
        root: root,
        db: db,
        gateway: gateway,
        metadata: metadata,
        onClose: bundle?.onClose,
      );
    } on Object {
      try {
        await bundle?.onClose?.call();
      } on Object {
        // The database close below is the asset that must not leak.
      }
      await db.close();
      rethrow;
    }
  }

  /// First existing vault channel whose metadata decrypts for [session],
  /// or null when no candidate does. Trial loads are read only and touch
  /// metadata documents alone, so a failed trial changes nothing.
  static Future<String?> _discoveredVaultChatId(
    TelegramGatewayBundle bundle,
    VaultSession session,
  ) async {
    final gateway = bundle.gateway;
    if (gateway is! TdlibGateway) return null;
    final candidates = await gateway.listVaultChannelCandidates();
    for (final candidate in candidates) {
      final metadata = bundle.buildMetadata(candidate);
      if (await _candidateDecrypts(metadata, session)) return candidate;
    }
    return null;
  }

  static Future<bool> _candidateDecrypts(
    MetadataGateway metadata,
    VaultSession session,
  ) async {
    final sync = MetadataSync(
      gateway: metadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: session.vaultId,
    );
    try {
      // An empty channel decrypts vacuously, so it never counts as this
      // vault. Only authentication failures move on to the next
      // candidate; any other failure propagates so a retry can still
      // find the vault instead of provisioning over it.
      final ops = await sync.loadOps();
      if (ops.isNotEmpty) return true;
      return await sync.loadLatestSnapshot() != null;
    } on MetadataFormatError {
      return false;
    }
  }

  static Future<TelegramAppCredentials?> _telegramCredentials(
    TelegramCredentialStore? credentialStore,
    TelegramEnvironmentOpener? telegramEnvironmentOpener,
  ) async {
    if (credentialStore == null || telegramEnvironmentOpener == null) {
      return null;
    }
    if (await credentialStore.readBackend() != vaultBackendTelegram) {
      return null;
    }
    return credentialStore.readCredentials();
  }

  Future<void> close() async {
    try {
      await _onClose?.call();
    } on Object {
      // Closing the database still has to happen.
    } finally {
      await db.close();
    }
  }
}
