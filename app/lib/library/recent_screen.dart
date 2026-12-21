import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../sharing/share_service.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/tokens.dart';
import '../ui/theme.dart';
import '../vault/vault_service.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'category_screen.dart';
import 'favorites_store.dart';
import 'library_view_store.dart';

/// Live hidden-node ids. Recent and Search filter rows through this stream so
/// hiding an item removes it from both lists right away.
final nodeHiddenIdsProvider = StreamProvider.autoDispose<Set<String>>(
  (ref) => ref.watch(databaseProvider).watchHiddenIds(),
);

class _RecentIdsKey {
  const _RecentIdsKey(this.ids);

  final List<String> ids;

  @override
  bool operator ==(Object other) =>
      other is _RecentIdsKey && _listEquals(ids, other.ids);

  @override
  int get hashCode => Object.hashAll(ids);
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final _recentSizesProvider =
    StreamProvider.autoDispose.family<Map<String, int>, _RecentIdsKey>(
  (ref, key) => ref.watch(databaseProvider).watchLatestSizesOf(key.ids),
);

/// Breadcrumb path to the folder [folderId], or `Vault` at the root.
String vaultLocationFor(
  String? folderId,
  Map<String, OrbitNode> nodesById,
  AppLocalizations l10n,
) {
  final parts = <String>[];
  var current = folderId;
  final seen = <String>{};
  while (current != null && seen.add(current)) {
    final node = nodesById[current];
    if (node == null) break;
    parts.insert(0, node.name);
    current = node.parentId;
  }
  return parts.isEmpty
      ? l10n.settingsVaultSection
      : l10n.commonVaultPath(parts.join(' / '));
}

enum NodeAction {
  openWith,
  share,
  rename,
  details,
  saveCopy,
  favorite,
  hide,
  history,
  delete,
}

/// Bottom sheet with item info and every single-item action.
Future<NodeAction?> showNodeActionSheet(
  BuildContext context, {
  required NodeRow row,
  required String location,
  required int? size,
  required bool isFavorite,
  required ThumbnailLoader? loadThumbnail,
}) {
  return showModalBottomSheet<NodeAction>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final l10n = sheetContext.l10n;
      final folder = row.kind == NodeKind.folder.index;
      final meta = [
        if (!folder && size != null) formatBytes(size),
        relativeDate(row.updatedPhysical, l10n: l10n),
      ].join(' · ');

      Widget actionTile(
        NodeAction action,
        IconData icon,
        String label, {
        Color? color,
      }) {
        return ListTile(
          key: ValueKey('node-action-${action.name}'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.two,
          ),
          leading:
              Icon(icon, size: 22, color: color ?? OrbitColors.textPrimary),
          title: Text(
            label,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          onTap: () => Navigator.of(sheetContext).pop(action),
        );
      }

      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.9,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.four,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (folder)
                      TypeTile(name: row.name, folder: true, size: 48)
                    else
                      FileTile(
                        nodeId: row.id,
                        name: row.name,
                        size: 48,
                        loadThumbnail: loadThumbnail,
                      ),
                    const SizedBox(width: OrbitSpacing.three),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: OrbitColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(meta, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: OrbitSpacing.two),
                Divider(height: 1, color: OrbitColors.hairline),
                if (!folder)
                  actionTile(
                    NodeAction.openWith,
                    Icons.open_in_new_rounded,
                    l10n.actionOpenWith,
                  ),
                if (!folder)
                  actionTile(
                    NodeAction.share,
                    Icons.ios_share_rounded,
                    l10n.actionShare,
                  ),
                actionTile(
                  NodeAction.rename,
                  Icons.edit_outlined,
                  l10n.actionRename,
                ),
                actionTile(
                  NodeAction.details,
                  Icons.info_outline_rounded,
                  l10n.actionDetails,
                ),
                if (!folder)
                  actionTile(
                    NodeAction.saveCopy,
                    Icons.download_outlined,
                    l10n.librarySaveCopy,
                  ),
                actionTile(
                  NodeAction.favorite,
                  isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                  isFavorite ? l10n.favoriteRemoveShort : l10n.actionFavorite,
                ),
                actionTile(
                  NodeAction.hide,
                  Icons.visibility_off_outlined,
                  l10n.actionHide,
                ),
                actionTile(
                  NodeAction.history,
                  Icons.history_rounded,
                  l10n.actionHistory,
                ),
                Divider(height: 1, color: OrbitColors.hairline),
                actionTile(
                  NodeAction.delete,
                  Icons.delete_outline_rounded,
                  l10n.actionDelete,
                  color: OrbitColors.danger,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Opens the action sheet for [row] and runs the chosen action.
Future<void> showNodeActions(
  BuildContext context,
  WidgetRef ref, {
  required NodeRow row,
  required String location,
  required int? size,
  required ThumbnailLoader? loadThumbnail,
  Future<void> Function()? onChanged,
}) async {
  final isFavorite = await ref.read(databaseProvider).isFavorite(row.id);
  if (!context.mounted) return;
  final action = await showNodeActionSheet(
    context,
    row: row,
    location: location,
    size: size,
    isFavorite: isFavorite,
    loadThumbnail: loadThumbnail,
  );
  if (action == null || !context.mounted) return;
  await runNodeAction(
    context,
    ref,
    row,
    action,
    location: location,
    size: size,
    loadThumbnail: loadThumbnail,
    onChanged: onChanged,
  );
}

Future<void> runNodeAction(
  BuildContext context,
  WidgetRef ref,
  NodeRow row,
  NodeAction action, {
  required String location,
  int? size,
  ThumbnailLoader? loadThumbnail,
  Future<void> Function()? onChanged,
}) async {
  switch (action) {
    case NodeAction.openWith:
      await _shareRows(context, ref, [row], openWith: true);
    case NodeAction.share:
      await _shareRows(context, ref, [row]);
    case NodeAction.rename:
      await _renameNode(context, ref, row, onChanged: onChanged);
    case NodeAction.details:
      _showDetails(
        context,
        row,
        location: location,
        size: size,
        loadThumbnail: loadThumbnail,
      );
    case NodeAction.saveCopy:
      await _saveCopy(context, ref, row);
    case NodeAction.favorite:
      await toggleFavoriteNodeRows(context, ref, [row], onChanged: onChanged);
    case NodeAction.hide:
      await hideNodeRows(context, ref, [row], onChanged: onChanged);
    case NodeAction.history:
      await _showHistory(context, ref, row);
    case NodeAction.delete:
      await deleteNodeRows(context, ref, [row], onChanged: onChanged);
  }
}

Future<void> shareNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows,
) =>
    _shareRows(context, ref, rows);

Future<bool> _confirmShare(
  BuildContext context, {
  required bool openWith,
  required int count,
}) async {
  final l10n = context.l10n;
  final actionLabel = openWith ? l10n.actionOpen : l10n.actionShare;
  final title = openWith
      ? l10n.openOutsideTitle
      : (count == 1
          ? l10n.shareOutsideTitle
          : l10n.shareCountOutsideTitle(count));
  return OrbitConfirmDialog.show(
    context,
    key: const ValueKey('plaintext-dialog'),
    confirmKey: const ValueKey('plaintext-confirm'),
    cancelKey: const ValueKey('plaintext-cancel'),
    title: title,
    body: l10n.recentShareConfirmBody,
    confirmLabel: actionLabel,
    destructive: true,
  );
}

Future<void> _shareRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  bool openWith = false,
}) async {
  final l10n = context.l10n;
  final files = [
    for (final row in rows)
      if (row.kind == NodeKind.fileNode.index) row,
  ];
  final messenger = ScaffoldMessenger.of(context);
  if (files.isEmpty) {
    OrbitToast.showOn(messenger, l10n.shareFoldersUnsupported);
    return;
  }
  if (files.length > 50) {
    OrbitToast.showOn(messenger, l10n.shareLimitExceeded);
    return;
  }
  final confirmed = await _confirmShare(
    context,
    openWith: openWith,
    count: files.length,
  );
  if (!confirmed || !context.mounted) return;
  final vault = ref.read(vaultServiceProvider);
  final directory = Directory(
    p.join(ref.read(appDirectoryProvider).path, shareTempDirectoryName),
  );
  final share = ShareService();
  final shareFiles = <ShareFile>[];
  try {
    for (final row in files) {
      final file = await vault.decryptToTempFile(
        row.id,
        directory: directory,
        fileName: row.name,
      );
      shareFiles.add(
        ShareFile(path: file.path, mimeType: mimeTypeForName(row.name)),
      );
    }
    final ok = openWith
        ? await share.openFile(shareFiles.first)
        : await share.shareFiles(
            shareFiles,
            title: files.length == 1
                ? files.first.name
                : l10n.shareOrbitFilesTitle,
          );
    if (!ok) {
      OrbitToast.showOn(
        messenger,
        openWith ? l10n.openFileNoApp : l10n.shareUnavailable,
      );
    }
  } on ShareException catch (error) {
    OrbitToast.showOn(messenger, error.message);
  } on VaultServiceException catch (error) {
    OrbitToast.showOn(messenger, error.message);
  } on Object {
    OrbitToast.showOn(messenger, l10n.sharePrepareFailed);
  }
}

Future<void> _renameNode(
  BuildContext context,
  WidgetRef ref,
  NodeRow row, {
  Future<void> Function()? onChanged,
}) async {
  final l10n = context.l10n;
  var edited = row.name;
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.actionRename),
      content: TextFormField(
        key: const ValueKey('rename-field'),
        initialValue: row.name,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(labelText: l10n.libraryRenameNameLabel),
        onChanged: (value) => edited = value,
        onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('rename-save'),
          onPressed: () => Navigator.of(dialogContext).pop(edited),
          child: Text(l10n.actionRename),
        ),
      ],
    ),
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(vaultServiceProvider).rename(row.id, name);
    OrbitToast.showOn(messenger, l10n.libraryRenamed);
    await onChanged?.call();
  } on VaultServiceException catch (error) {
    OrbitToast.showOn(messenger, error.message);
  } on Object {
    OrbitToast.showOn(messenger, l10n.libraryRenameFailed);
  }
}

void _showDetails(
  BuildContext context,
  NodeRow row, {
  required String location,
  int? size,
  ThumbnailLoader? loadThumbnail,
}) {
  final folder = row.kind == NodeKind.folder.index;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final l10n = sheetContext.l10n;
      final extension =
          p.extension(row.name).replaceFirst('.', '').toUpperCase();
      final type = folder
          ? l10n.commonFolder
          : (extension.isEmpty
              ? l10n.commonFile
              : l10n.detailsFileType(extension));
      final rows = <(IconData, String, String)>[
        (
          folder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
          l10n.detailsType,
          type,
        ),
        (
          Icons.saved_search_outlined,
          l10n.detailsSize,
          folder || size == null ? '—' : formatBytes(size),
        ),
        (Icons.folder_outlined, l10n.detailsLocation, location),
        (
          Icons.schedule_outlined,
          l10n.detailsModified,
          formatFullDate(row.updatedPhysical, l10n: l10n),
        ),
        (
          Icons.lock_outline,
          l10n.detailsStored,
          l10n.detailsEncryptedBeforeStorage,
        ),
      ];
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.six,
          ),
          child: Column(
            key: const ValueKey('node-details-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.actionDetails, style: theme.textTheme.titleLarge),
              const SizedBox(height: OrbitSpacing.four),
              Row(
                children: [
                  if (folder)
                    TypeTile(name: row.name, folder: true, size: 48)
                  else
                    FileTile(
                      nodeId: row.id,
                      name: row.name,
                      size: 48,
                      loadThumbnail: loadThumbnail,
                    ),
                  const SizedBox(width: OrbitSpacing.three),
                  Expanded(
                    child: Text(
                      row.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: OrbitSpacing.four),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.three,
                  vertical: OrbitSpacing.one,
                ),
                decoration: BoxDecoration(
                  color: OrbitColors.surface,
                  borderRadius: BorderRadius.circular(OrbitRadii.large),
                  border: Border.all(color: OrbitColors.hairline),
                ),
                child: Column(
                  children: [
                    for (final entry in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: OrbitSpacing.two + 2,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(entry.$1, size: 20, color: OrbitColors.accent),
                            const SizedBox(width: OrbitSpacing.three),
                            Text(
                              entry.$2,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: OrbitColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: OrbitSpacing.four),
                            Expanded(
                              child: Text(
                                entry.$3,
                                textAlign: TextAlign.end,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _saveCopy(
  BuildContext context,
  WidgetRef ref,
  NodeRow row,
) async {
  if (row.kind != NodeKind.fileNode.index) return;
  final l10n = context.l10n;
  String? target;
  try {
    target = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.librarySaveCopyDialogTitle,
    );
  } on Object {
    if (context.mounted) OrbitToast.show(context, l10n.folderPickerFailed);
    return;
  }
  if (target == null || target.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final safeName = p.basename(row.name);
    var destination = File(p.join(target, safeName));
    var suffix = 1;
    while (await destination.exists()) {
      final stem = p.basenameWithoutExtension(safeName);
      final ext = p.extension(safeName);
      destination = File(p.join(target, '$stem ($suffix)$ext'));
      suffix++;
    }
    await ref.read(vaultServiceProvider).exportNodeToFile(row.id, destination);
    OrbitToast.showOn(
      messenger,
      l10n.librarySaved(p.basename(destination.path)),
    );
  } on VaultServiceException catch (error) {
    OrbitToast.showOn(messenger, error.message);
  } on Object {
    OrbitToast.showOn(messenger, l10n.librarySaveFailed);
  }
}

Future<void> _showHistory(
  BuildContext context,
  WidgetRef ref,
  NodeRow row,
) async {
  final future = ref.read(vaultServiceProvider).nodeHistory(row.id);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.four,
            ),
            child: Column(
              key: const ValueKey('node-history-sheet'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.actionHistory,
                    style: Theme.of(sheetContext).textTheme.titleLarge),
                const SizedBox(height: OrbitSpacing.one),
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(sheetContext).textTheme.bodySmall,
                ),
                const SizedBox(height: OrbitSpacing.three),
                Flexible(
                  child: FutureBuilder<List<OrbitOp>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(OrbitSpacing.four),
                          child: Text(l10n.rewindLoadFailed),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: OrbitLoadingBlock());
                      }
                      final ops = snapshot.data!;
                      if (ops.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.all(OrbitSpacing.four),
                          child: Text(l10n.rewindEmptyTitle),
                        );
                      }
                      return ListView.builder(
                        shrinkWrap: true,
                        itemCount: ops.length,
                        itemBuilder: (context, index) {
                          final op = ops[index];
                          return ListTile(
                            key: ValueKey('history-op-$index'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              _historyIcon(op.kind),
                              color: OrbitColors.accent,
                            ),
                            title: Text(_historyLabel(op, l10n)),
                            subtitle: Text(
                              formatFullDate(op.clock.physicalMillis),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

IconData _historyIcon(OpKind kind) => switch (kind) {
      OpKind.createFolder => Icons.create_new_folder_outlined,
      OpKind.putVersion => Icons.upload_file_outlined,
      OpKind.rename => Icons.edit_outlined,
      OpKind.move => Icons.drive_file_move_outlined,
      OpKind.deleteTombstone => Icons.delete_outline_rounded,
      OpKind.restore => Icons.restore_rounded,
      OpKind.purge => Icons.delete_forever_outlined,
    };

String _historyLabel(OrbitOp op, AppLocalizations l10n) => switch (op.kind) {
      OpKind.createFolder => l10n.historyOpCreatedFolder,
      OpKind.putVersion => l10n.historyOpImportedFile,
      OpKind.rename => l10n.historyOpRenamedTo(op.name ?? ''),
      OpKind.move => l10n.historyOpMoved,
      OpKind.deleteTombstone => l10n.historyOpMovedToTrash,
      OpKind.restore => l10n.historyOpRestored,
      OpKind.purge => l10n.historyOpDeletedPermanently,
    };

Future<bool> deleteNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  Future<void> Function()? onChanged,
}) async {
  if (rows.isEmpty) return false;
  final l10n = context.l10n;
  final confirmed = await OrbitConfirmDialog.show(
    context,
    key: const ValueKey('delete-dialog'),
    confirmKey: const ValueKey('delete-confirm'),
    cancelKey: const ValueKey('delete-cancel'),
    title: l10n.deleteConfirmTitle,
    body: rows.length == 1
        ? l10n.deleteConfirmSingleBody(rows.single.name)
        : l10n.deleteConfirmManyBody(rows.length),
    confirmLabel: l10n.deleteConfirmAction,
    destructive: true,
  );
  if (!confirmed || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final service = ref.read(vaultServiceProvider);
  try {
    if (rows.length == 1) {
      await service.delete(rows.single.id);
    } else {
      await service.deleteMany([for (final row in rows) row.id]);
    }
    OrbitToast.showOn(
      messenger,
      l10n.movedToTrash,
      actionLabel: l10n.actionUndo,
      onAction: () => _restoreRows(service, rows, messenger, l10n, onChanged),
    );
    await onChanged?.call();
    return true;
  } on Object {
    OrbitToast.showOn(messenger, l10n.libraryDeleteFailed);
    return false;
  }
}

Future<void> _restoreRows(
  VaultService service,
  List<NodeRow> rows,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  Future<void> Function()? onChanged,
) async {
  try {
    if (rows.length == 1) {
      await service.restoreNode(rows.single.id);
      OrbitToast.showOn(messenger, l10n.libraryRestored(rows.single.name));
    } else {
      await service.restoreMany([for (final row in rows) row.id]);
      OrbitToast.showOn(messenger, l10n.restoredCountItems(rows.length));
    }
    await onChanged?.call();
  } on VaultServiceException catch (error) {
    OrbitToast.showOn(messenger, error.message);
  } on Object {
    OrbitToast.showOn(messenger, l10n.libraryRestoreFailed);
  }
}

Future<void> toggleFavoriteNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  Future<void> Function()? onChanged,
}) async {
  if (rows.isEmpty) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final store = FavoritesStore(ref.read(databaseProvider));
  try {
    final current = await store.favoriteIds();
    final remove = rows.every((row) => current.contains(row.id));
    for (final row in rows) {
      await store.setFavorite(row.id, !remove);
    }
    OrbitToast.showOn(
      messenger,
      remove ? l10n.favoriteRemoved : l10n.favoriteAdded,
    );
    await onChanged?.call();
  } on Object {
    OrbitToast.showOn(messenger, l10n.favoriteUpdateFailed);
  }
}

Future<void> hideNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  Future<void> Function()? onChanged,
}) async {
  if (rows.isEmpty) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final store = HiddenStore(ref.read(databaseProvider));
  try {
    for (final row in rows) {
      await store.hide(row.id);
    }
    OrbitToast.showOn(
      messenger,
      rows.length == 1
          ? l10n.hiddenFromLibrary
          : l10n.hiddenCountItems(rows.length),
    );
    await onChanged?.call();
  } on Object {
    OrbitToast.showOn(messenger, l10n.libraryHideFailed);
  }
}

class RecentGroup {
  const RecentGroup(this.title, this.rows);

  final String title;
  final List<NodeRow> rows;
}

/// Groups newest-first files by calendar day, newest day first.
List<RecentGroup> groupRecentFiles(
  List<NodeRow> rows, {
  AppLocalizations? l10n,
}) {
  final strings = l10n ?? fallbackLocalizations();
  final byDay = <DateTime, List<NodeRow>>{};
  final order = <DateTime>[];
  for (final row in rows) {
    final time = DateTime.fromMillisecondsSinceEpoch(row.updatedPhysical);
    final day = DateTime(time.year, time.month, time.day);
    if (!byDay.containsKey(day)) {
      byDay[day] = [];
      order.add(day);
    }
    byDay[day]!.add(row);
  }
  return [
    for (final day in order)
      RecentGroup(
        formatTimelineDate(day.millisecondsSinceEpoch, l10n: strings),
        byDay[day]!,
      ),
  ];
}

class RecentScreen extends ConsumerStatefulWidget {
  const RecentScreen({super.key, this.onBrowseLibrary});

  final VoidCallback? onBrowseLibrary;

  @override
  ConsumerState<RecentScreen> createState() => _RecentScreenState();
}

class _RecentScreenState extends ConsumerState<RecentScreen> {
  final _scrollController = ScrollController();
  final _headerKeys = <String, GlobalKey>{};
  final Set<String> _selected = <String>{};
  var _grid = true;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _headerKeyFor(String label) =>
      _headerKeys.putIfAbsent(label, GlobalKey.new);

  void _onTabSelect(FileFilter filter) {
    if (filter == FileFilter.all) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryScreen(filter: filter),
      ),
    );
  }

  void _toggleSection(List<NodeRow> rows) {
    HapticFeedback.selectionClick();
    setState(() {
      final ids = [for (final row in rows) row.id];
      if (ids.every(_selected.contains)) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  void _onRowTap(
    NodeRow row,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
    bool selecting,
  ) {
    if (selecting) {
      _toggleSelected(row.id);
      return;
    }
    HapticFeedback.selectionClick();
    final imageIndex = galleryIndex[row.id];
    Navigator.of(context).push(
      OrbitPageRoute<void>(
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: imageIndex != null ? gallery : null,
          initialIndex: imageIndex ?? 0,
        ),
      ),
    );
  }

  List<NodeRow> _visibleRows(
    AsyncValue<List<NodeRow>> files,
    Set<String> hidden,
  ) {
    final rows = files.valueOrNull;
    if (rows == null) return const <NodeRow>[];
    return [
      for (final row in rows)
        if (!hidden.contains(row.id)) row,
    ];
  }

  List<NodeRow> _selectedRows() {
    final files = ref.read(recentFilesProvider);
    final hidden =
        ref.read(nodeHiddenIdsProvider).valueOrNull ?? const <String>{};
    final rows = _visibleRows(files, hidden);
    return [
      for (final row in rows)
        if (_selected.contains(row.id)) row,
    ];
  }

  void _toggleSelected(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _clearSelection() {
    if (_selected.isEmpty) return;
    setState(_selected.clear);
  }

  bool _allSelected(List<NodeRow> rows) =>
      rows.isNotEmpty && rows.every((row) => _selected.contains(row.id));

  void _toggleSelectAll(List<NodeRow> rows) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_allSelected(rows)) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll([for (final row in rows) row.id]);
      }
    });
  }

  Future<void> _openMenu(NodeRow row) async {
    final l10n = context.l10n;
    final db = ref.read(databaseProvider);
    final nodes = await db.allNodes();
    final location = vaultLocationFor(
      row.parentId,
      {for (final node in nodes) node.id: node},
      l10n,
    );
    final size = row.kind == NodeKind.fileNode.index
        ? (await db.watchLatestSizesOf([row.id]).first)[row.id]
        : null;
    if (!mounted) return;
    await showNodeActions(
      context,
      ref,
      row: row,
      location: location,
      size: size,
      loadThumbnail: ref.read(vaultServiceProvider).thumbnailEntryFor,
    );
  }

  Future<void> _batchDelete() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await deleteNodeRows(context, ref, rows);
    if (ok && mounted) setState(_selected.clear);
  }

  Future<void> _batchShare() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    await shareNodeRows(context, ref, rows);
    if (mounted) setState(_selected.clear);
  }

  Future<void> _batchFavorite() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    setState(_selected.clear);
    await toggleFavoriteNodeRows(context, ref, rows);
  }

  Future<void> _batchHide() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    setState(_selected.clear);
    await hideNodeRows(context, ref, rows);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final files = ref.watch(recentFilesProvider);
    final hidden =
        ref.watch(nodeHiddenIdsProvider).valueOrNull ?? const <String>{};
    final rows = _visibleRows(files, hidden);
    final selecting = _selected.isNotEmpty;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final sizes = ref
            .watch(
              _recentSizesProvider(
                _RecentIdsKey(rows.map((row) => row.id).toList()),
              ),
            )
            .valueOrNull ??
        const <String, int>{};
    final groups = groupRecentFiles(rows, l10n: l10n);
    final tabsScale =
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 3.0).toDouble();
    final tabsHeight =
        (OrbitFilterTabs.baseHeight * tabsScale).clamp(48.0, 96.0).toDouble();
    final sections = [
      for (final group in groups)
        TimelineSection(
          _headerKeyFor(group.title),
          DateTime.fromMillisecondsSinceEpoch(group.rows.first.updatedPhysical),
        ),
    ];
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected.isNotEmpty) {
          _clearSelection();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        bottomNavigationBar: selecting ? _selectionBar(context) : null,
        body: SafeArea(
          top: false,
          child: OrbitTimelineScroll(
            controller: _scrollController,
            sections: sections,
            topOffset: 64 + tabsHeight,
            labelFor: (date) => '${monthShort(l10n, date.month)} ${date.year}',
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverAppBar(
                  pinned: true,
                  toolbarHeight: 64,
                  bottom: OrbitFilterTabs(
                    active: FileFilter.all,
                    onSelect: _onTabSelect,
                    height: tabsHeight,
                  ),
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  leading: selecting
                      ? IconButton(
                          key: const ValueKey('selection-close'),
                          tooltip: l10n.actionCloseSelection,
                          onPressed: _clearSelection,
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                  flexibleSpace: DecoratedBox(
                    decoration: BoxDecoration(
                      color: OrbitColors.background,
                      border: Border(
                        bottom: BorderSide(
                          color: OrbitColors.hairline.withOpacity(0.7),
                        ),
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                  titleSpacing: OrbitSpacing.four,
                  actions: selecting
                      ? [
                          TextButton(
                            key: const ValueKey('selection-select-all'),
                            onPressed: rows.isEmpty
                                ? null
                                : () => _toggleSelectAll(rows),
                            child: Text(
                              _allSelected(rows)
                                  ? l10n.actionClearAll
                                  : l10n.actionSelectAll,
                              style: TextStyle(
                                color: OrbitColors.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: OrbitSpacing.two),
                        ]
                      : [
                          if (rows.isNotEmpty) _recentViewToggle(),
                          const TransfersButton(),
                          const SizedBox(width: OrbitSpacing.four),
                        ],
                  title: selecting
                      ? Text(
                          l10n.selectionCount(_selected.length),
                          key: const ValueKey('recent-selection-count'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: OrbitColors.textPrimary,
                          ),
                        )
                      : Text(
                          l10n.tabRecent,
                          style: theme.textTheme.displaySmall,
                        ),
                ),
                ..._body(
                  context,
                  files,
                  rows,
                  groups,
                  sizes,
                  loadThumbnail,
                  selecting,
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: 96),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _recentViewToggle() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        shape: BoxShape.circle,
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: IconButton(
        key: const ValueKey('recent-view-toggle'),
        tooltip: _grid
            ? context.l10n.libraryShowListTooltip
            : context.l10n.libraryShowGridTooltip,
        onPressed: () => setState(() => _grid = !_grid),
        icon: Icon(
          _grid ? Icons.view_list_rounded : Icons.grid_view_rounded,
          size: 21,
        ),
      ),
    );
  }

  Widget _selectionBar(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      key: const ValueKey('selection-bar'),
      color: OrbitColors.surfaceRaised,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: OrbitColors.hairline.withOpacity(0.7)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.three,
              vertical: OrbitSpacing.two,
            ),
            child: Row(
              children: [
                TextButton.icon(
                  key: const ValueKey('recent-batch-delete'),
                  onPressed: _batchDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(l10n.actionDelete),
                ),
                TextButton.icon(
                  key: const ValueKey('recent-batch-share'),
                  onPressed: _batchShare,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(l10n.actionShare),
                ),
                TextButton.icon(
                  key: const ValueKey('recent-batch-favorite'),
                  onPressed: _batchFavorite,
                  icon: const Icon(Icons.star_border_rounded),
                  label: Text(l10n.actionFavorite),
                ),
                TextButton.icon(
                  key: const ValueKey('recent-batch-hide'),
                  onPressed: _batchHide,
                  icon: const Icon(Icons.visibility_off_outlined),
                  label: Text(l10n.actionHide),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    AsyncValue<List<NodeRow>> files,
    List<NodeRow> rows,
    List<RecentGroup> groups,
    Map<String, int> sizes,
    ThumbnailLoader loadThumbnail,
    bool selecting,
  ) {
    final l10n = context.l10n;
    if (files.hasError) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.six),
            child: Text(
              l10n.recentLoadFailed,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
      ];
    }
    if (files.valueOrNull == null) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: OrbitLoadingBlock()),
        ),
      ];
    }
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: OrbitEmptyState(
            icon: Icons.schedule_outlined,
            title: l10n.recentEmptyTitle,
            body: l10n.recentEmptyBody,
            primaryLabel: widget.onBrowseLibrary == null
                ? null
                : l10n.recentBrowseLibrary,
            onPrimary: widget.onBrowseLibrary,
          ),
        ),
      ];
    }
    final gallery = <GalleryEntry>[
      for (final row in rows)
        if (row.kind == NodeKind.fileNode.index &&
            matchesFileFilter(row.name, FileFilter.images))
          GalleryEntry(nodeId: row.id, name: row.name),
    ];
    final galleryIndex = <String, int>{
      for (var i = 0; i < gallery.length; i++) gallery[i].nodeId: i,
    };
    return _grid
        ? _gridSlivers(
            context,
            groups,
            sizes,
            loadThumbnail,
            gallery,
            galleryIndex,
            selecting,
          )
        : _listSlivers(
            context,
            groups,
            loadThumbnail,
            gallery,
            galleryIndex,
            selecting,
          );
  }

  Widget _header(RecentGroup group) {
    return SliverToBoxAdapter(
      child: OrbitDateHeader(
        key: _headerKeyFor(group.title),
        label: group.title,
        textKey: ValueKey('recent-group-${group.title}'),
        allSelected: group.rows.every((row) => _selected.contains(row.id)),
        onToggle: () => _toggleSection(group.rows),
      ),
    );
  }

  List<Widget> _gridSlivers(
    BuildContext context,
    List<RecentGroup> groups,
    Map<String, int> sizes,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
    bool selecting,
  ) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900
        ? 6
        : width >= 720
            ? 5
            : width >= 520
                ? 4
                : 3;
    final aspects = ref.watch(thumbnailAspectProvider);

    Widget tileFor(NodeRow row) {
      return OrbitPhotoTile(
        key: ValueKey('recent-file-${row.id}'),
        nodeId: row.id,
        name: row.name,
        bytes: sizes[row.id],
        isVideo: matchesFileFilter(row.name, FileFilter.videos),
        loadThumbnail: loadThumbnail,
        aspectRatio: aspects[row.id] ?? 1.0,
        onAspectRatio: (ratio) => rememberThumbnailAspect(ref, row.id, ratio),
        selecting: selecting,
        selected: _selected.contains(row.id),
        onTap: () => _onRowTap(row, gallery, galleryIndex, selecting),
        onLongPress: () => _toggleSelected(row.id),
      );
    }

    Widget rowFor(List<NodeRow> rows) {
      final children = <Widget>[];
      for (var i = 0; i < rows.length; i++) {
        if (i > 0) children.add(const SizedBox(width: 2));
        children.add(Expanded(child: tileFor(rows[i])));
      }
      for (var i = rows.length; i < columns; i++) {
        children.add(const SizedBox(width: 2));
        children.add(const Expanded(child: SizedBox.shrink()));
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );
    }

    return [
      for (final group in groups) ...[
        _header(group),
        SliverList.builder(
          itemCount: (group.rows.length + columns - 1) ~/ columns,
          itemBuilder: (context, rowIndex) {
            final start = rowIndex * columns;
            final end = start + columns > group.rows.length
                ? group.rows.length
                : start + columns;
            final isLastRow = end >= group.rows.length;
            return Padding(
              padding: EdgeInsets.only(bottom: isLastRow ? 0 : 2),
              child: rowFor(group.rows.sublist(start, end)),
            );
          },
        ),
      ],
    ];
  }

  List<Widget> _listSlivers(
    BuildContext context,
    List<RecentGroup> groups,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
    bool selecting,
  ) {
    return [
      for (final group in groups) ...[
        _header(group),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  for (var i = 0; i < group.rows.length; i++) ...[
                    if (i > 0) const OrbitRowDivider(indent: 68),
                    _row(
                      context,
                      group.rows[i],
                      loadThumbnail,
                      gallery,
                      galleryIndex,
                      selecting,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
    bool selecting,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    Widget tile = folder
        ? TypeTile(name: row.name, folder: true, size: 44)
        : ThumbnailImage(
            nodeId: row.id,
            name: row.name,
            size: 44,
            borderRadius: 4,
            loadThumbnail: loadThumbnail,
          );
    if (selecting) {
      tile = Stack(
        clipBehavior: Clip.none,
        children: [
          tile,
          Positioned(
            right: -5,
            bottom: -5,
            child: Container(
              key: ValueKey('recent-check-${row.id}'),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color:
                    selected ? OrbitColors.accent : OrbitColors.surfaceRaised,
                shape: BoxShape.circle,
                border: Border.all(
                  color:
                      selected ? OrbitColors.accent : OrbitColors.textSecondary,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: OrbitColors.onAccent,
                    )
                  : null,
            ),
          ),
        ],
      );
    }
    return Ink(
      color: selected ? OrbitColors.accentSoft : Colors.transparent,
      child: InkWell(
        key: ValueKey('recent-file-${row.id}'),
        onTap: () => _onRowTap(row, gallery, galleryIndex, selecting),
        onLongPress: () => _toggleSelected(row.id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.three,
              vertical: OrbitSpacing.two,
            ),
            child: Row(
              children: [
                tile,
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _timeLabel(row.updatedPhysical, l10n),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (!selecting)
                  IconButton(
                    key: ValueKey('recent-menu-${row.id}'),
                    tooltip: l10n.libraryMoreActionsTooltip(row.name),
                    onPressed: () => _openMenu(row),
                    icon: const Icon(Icons.more_vert, size: 20),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _timeLabel(int millis, AppLocalizations l10n) {
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    return sameDay ? formatClock(time) : relativeDate(millis, l10n: l10n);
  }
}
