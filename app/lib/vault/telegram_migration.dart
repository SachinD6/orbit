import 'dart:io';

import '../core_models/models.dart';
import '../db/database.dart';
import '../telegram_gateway/gateway.dart';
import 'local_metadata_gateway.dart';
import 'metadata_sync.dart';
import 'secret_store.dart';
import 'vault_environment.dart';
import 'vault_service.dart' show pendingUploadChatId;

typedef TelegramMigrationProgress = void Function(int done, int total);

class TelegramMigrationResult {
  const TelegramMigrationResult({
    required this.chatId,
    required this.partCount,
  });

  final String chatId;
  final int partCount;
}

/// Uploads the current local vault's encrypted parts and metadata to a new
/// private Telegram channel, then switches stored credentials to Telegram.
/// The local database and files stay untouched until that final switch.
Future<TelegramMigrationResult> migrateLocalVaultToTelegram({
  required VaultSession session,
  required OrbitDatabase db,
  required Directory vaultRoot,
  required TelegramGateway localGateway,
  required TelegramCredentialStore credentialStore,
  required TelegramAppCredentials credentials,
  required TelegramEnvironmentOpener environmentOpener,
  required Directory support,
  TelegramMigrationProgress? onProgress,
}) async {
  final bundle = await environmentOpener(
    support: support,
    session: session,
    root: vaultRoot,
    credentials: credentials,
    chatId: null,
  );
  try {
    final chatId = (await bundle.gateway.createVaultChannel()).trim();
    if (chatId.isEmpty) {
      throw const GatewayFailure('created channel has no chat id');
    }
    final metadata = bundle.buildMetadata(chatId);
    final nodes = await db.allNodes();
    final versions = await db.allVersionsWithParts();
    final bundles = await db.allBundles();
    final entries = await db.allBundleEntries();

    final pendingNodeIds = <String>{};
    final syncedNodeIds = <String>{};
    final syncedVersions = <VersionWithParts>[];
    for (final entry in versions) {
      if (entry.parts.any((part) => part.chatId == pendingUploadChatId)) {
        pendingNodeIds.add(entry.version.nodeId);
      } else {
        syncedNodeIds.add(entry.version.nodeId);
        syncedVersions.add(entry);
      }
    }
    pendingNodeIds.removeAll(syncedNodeIds);
    final syncedNodes = pendingNodeIds.isEmpty
        ? nodes
        : [
            for (final node in nodes)
              if (!(node.kind == NodeKind.fileNode &&
                  pendingNodeIds.contains(node.id)))
                node,
          ];

    final uniqueRemoteIds = <String>{};
    for (final version in syncedVersions) {
      for (final part in version.parts) {
        uniqueRemoteIds.add(part.remoteFileId);
      }
    }
    final total = uniqueRemoteIds.length;
    var done = 0;
    onProgress?.call(done, total);

    final uploaded = <String,
        ({
      String remoteFileId,
      int messageId,
      String remoteUniqueId,
    })>{};
    final remappedVersions = <VersionWithParts>[];
    for (final entry in syncedVersions) {
      final version = entry.version;
      final uploadId = uploadIdForVersionId(version.id);
      final partCount = entry.parts.length;
      final parts = <PartRef>[];
      for (final part in entry.parts) {
        var remote = uploaded[part.remoteFileId];
        if (remote == null) {
          final bytes = await localGateway.downloadRange(
            part.remoteFileId,
            0,
            part.size,
          );
          if (bytes.length != part.size) {
            throw GatewayFailure(
              'local part ${part.partNumber} was incomplete',
            );
          }
          final sent = await bundle.gateway.sendPart(
            uploadId,
            part.partNumber,
            partCount,
            bytes,
          );
          remote = (
            remoteFileId: sent.remoteFileId,
            messageId: sent.messageId,
            remoteUniqueId: sent.remoteUniqueId,
          );
          uploaded[part.remoteFileId] = remote;
          done++;
          onProgress?.call(done, total);
        }
        parts.add(
          PartRef(
            versionId: version.id,
            partNumber: part.partNumber,
            chatId: chatId,
            messageId: remote.messageId,
            remoteFileId: remote.remoteFileId,
            remoteUniqueId: remote.remoteUniqueId,
            offset: part.offset,
            size: part.size,
            blockCount: part.blockCount,
          ),
        );
      }
      remappedVersions.add(
        VersionWithParts(version: version, parts: parts),
      );
    }

    final localMetadata = LocalMetadataGateway(vaultRoot);
    final stored = await localMetadata.loadStoredMessages();
    for (final message in stored) {
      await metadata.postMessage(message.bytes);
    }
    final localSync = MetadataSync(
      gateway: localMetadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: session.vaultId,
    );
    final ops = await localSync.loadOps();
    final telegramSync = MetadataSync(
      gateway: metadata,
      metadataKey: session.metadataKey,
      snapshotKey: session.snapshotKey,
      vaultId: session.vaultId,
    );
    await telegramSync.saveSnapshot(
      VaultSnapshot(
        nodes: syncedNodes,
        versions: remappedVersions,
        opCount: ops.length,
        bundles: bundles,
        entries: entries,
        appliedOpIds: [for (final op in ops) op.id],
      ),
    );

    await credentialStore.clearParityChatId();
    await credentialStore.setPendingRestore();
    await credentialStore.saveCredentials(
      apiId: credentials.apiId,
      apiHash: credentials.apiHash,
      chatId: chatId,
      backend: vaultBackendTelegram,
    );
    return TelegramMigrationResult(chatId: chatId, partCount: total);
  } finally {
    try {
      await bundle.onClose?.call();
    } on Object {
      // The credential switch is already committed; cleanup must not fail it.
    }
  }
}

String uploadIdForVersionId(String versionId) {
  for (final prefix in const ['version-', 'bundle-']) {
    if (versionId.startsWith(prefix) && versionId.length > prefix.length) {
      return versionId.substring(prefix.length);
    }
  }
  return versionId;
}
