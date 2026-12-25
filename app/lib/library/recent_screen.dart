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
import '../ui/clean_surfaces.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import '../ui/theme.dart';
import '../vault/vault_service.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'category_screen.dart';
import 'favorites_store.dart';
import 'library_file_actions.dart'
    show prepareShareDirectory, shareServiceProvider, uniqueTempFileName;
import 'selection_bar.dart';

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

String _vaultLocationForRows(
  String? folderId,
  Map<String, NodeRow> nodesById,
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
    backgroundColor: OrbitColors.settingsBackground,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(OrbitRadii.sheet),
      ),
      side: BorderSide(color: OrbitColors.settingsCardBorder),
    ),
    builder: (sheetContext) {
      Theme.of(sheetContext);
      final theme = Theme.of(sheetContext);
      final l10n = sheetContext.l10n;
      final folder = row.kind == NodeKind.folder.index;
      final meta = [
        if (!folder && size != null) formatBytes(size),
        relativeDate(row.updatedPhysical, l10n: l10n),
      ].join(' · ');

      Widget actionTile(
        NodeAction action,
        String label, {
        OrbitGlyph? glyph,
        IconData? icon,
        bool filled = false,
        Color? color,
      }) {
        final tint = color ?? OrbitColors.textPrimary;
        return ListTile(
          key: ValueKey('node-action-${action.name}'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: CleanMetrics.rowHorizontalPadding,
          ),
          leading: glyph != null
              ? OrbitIcon(glyph, size: 21, color: tint, filled: filled)
              : Icon(icon, size: 21, color: tint),
          title: Text(
            label,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontSize: 15.5,
              fontWeight: FontWeight.w500,
              color: tint,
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
              OrbitSpacing.page,
              OrbitSpacing.two,
              OrbitSpacing.page,
              OrbitSpacing.four,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CleanGroupCard(
                  dividers: false,
                  padding: const EdgeInsets.all(14),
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
                                  fontWeight: FontWeight.w600,
                                  color: OrbitColors.textPrimary,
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
                              Text(
                                meta,
                                style: orbitTabularStyle(
                                  theme.textTheme.bodySmall?.copyWith(
                                    color: OrbitColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: OrbitSpacing.three),
                CleanGroupCard(
                  dividers: false,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    if (!folder)
                      actionTile(
                        NodeAction.openWith,
                        l10n.actionOpenWith,
                        glyph: OrbitGlyph.openInNew,
                      ),
                    if (!folder)
                      actionTile(
                        NodeAction.share,
                        l10n.actionShare,
                        glyph: OrbitGlyph.share,
                      ),
                    actionTile(
                      NodeAction.rename,
                      l10n.actionRename,
                      glyph: OrbitGlyph.edit,
                    ),
                    actionTile(
                      NodeAction.details,
                      l10n.actionDetails,
                      glyph: OrbitGlyph.details,
                    ),
                    if (!folder)
                      actionTile(
                        NodeAction.saveCopy,
                        l10n.librarySaveCopy,
                        glyph: OrbitGlyph.download,
                      ),
                    actionTile(
                      NodeAction.favorite,
                      isFavorite
                          ? l10n.favoriteRemoveShort
                          : l10n.actionFavorite,
                      glyph: OrbitGlyph.heart,
                      filled: isFavorite,
                    ),
                    actionTile(
                      NodeAction.hide,
                      l10n.actionHide,
                      glyph: OrbitGlyph.visibilityOff,
                    ),
                    actionTile(
                      NodeAction.history,
                      l10n.actionHistory,
                      glyph: OrbitGlyph.history,
                    ),
                    const CleanDivider(),
                    actionTile(
                      NodeAction.delete,
                      l10n.actionDelete,
                      glyph: OrbitGlyph.trash,
                      color: OrbitColors.danger,
                    ),
                  ],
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

Future<bool> shareNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  ValueChanged<bool>? onBusy,
}) =>
    _shareRows(context, ref, rows, onBusy: onBusy);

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

Future<bool> _shareRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  bool openWith = false,
  ValueChanged<bool>? onBusy,
}) async {
  final l10n = context.l10n;
  final files = [
    for (final row in rows)
      if (row.kind == NodeKind.fileNode.index) row,
  ];
  final messenger = ScaffoldMessenger.of(context);
  if (files.isEmpty) {
    OrbitToast.showOn(messenger, l10n.shareFoldersUnsupported);
    return false;
  }
  if (files.length > 50) {
    OrbitToast.showOn(messenger, l10n.shareLimitExceeded);
    return false;
  }
  final confirmed = await _confirmShare(
    context,
    openWith: openWith,
    count: files.length,
  );
  if (!confirmed || !context.mounted) return false;
  final vault = ref.read(vaultServiceProvider);
  final share = ref.read(shareServiceProvider);
  final shareFiles = <ShareFile>[];
  final created = <File>[];
  final usedNames = <String>{};
  onBusy?.call(true);
  try {
    final directory = await prepareShareDirectory(ref, share);
    for (final row in files) {
      final file = await vault.decryptToTempFile(
        row.id,
        directory: directory,
        fileName: uniqueTempFileName(row.name, usedNames),
      );
      created.add(file);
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
      for (final file in created) {
        try {
          await vault.deleteTempFile(file);
        } on Object {
          // Best effort cleanup; next share and startup sweep clear leftovers.
        }
      }
      OrbitToast.showOn(
        messenger,
        openWith ? l10n.openFileNoApp : l10n.shareUnavailable,
      );
      return false;
    }
    return true;
  } on ShareException catch (error) {
    for (final file in created) {
      try {
        await vault.deleteTempFile(file);
      } on Object {
        // Best effort cleanup; next share and startup sweep clear leftovers.
      }
    }
    OrbitToast.showOn(messenger, error.message);
    return false;
  } on VaultServiceException catch (error) {
    for (final file in created) {
      try {
        await vault.deleteTempFile(file);
      } on Object {
        // Best effort cleanup; next share and startup sweep clear leftovers.
      }
    }
    OrbitToast.showOn(messenger, error.message);
    return false;
  } on Object {
    for (final file in created) {
      try {
        await vault.deleteTempFile(file);
      } on Object {
        // Best effort cleanup; next share and startup sweep clear leftovers.
      }
    }
    OrbitToast.showOn(messenger, l10n.sharePrepareFailed);
    return false;
  } finally {
    onBusy?.call(false);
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
        decoration: InputDecoration(
          labelText: l10n.libraryRenameNameLabel,
          filled: true,
          fillColor: OrbitColors.settingsWell,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(OrbitRadii.medium),
            borderSide: BorderSide(color: OrbitColors.settingsCardBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(OrbitRadii.medium),
            borderSide: BorderSide(color: OrbitColors.accent, width: 1.8),
          ),
        ),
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
    backgroundColor: OrbitColors.settingsBackground,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(OrbitRadii.sheet),
      ),
      side: BorderSide(color: OrbitColors.settingsCardBorder),
    ),
    builder: (sheetContext) {
      Theme.of(sheetContext);
      final theme = Theme.of(sheetContext);
      final l10n = sheetContext.l10n;
      final extension =
          p.extension(row.name).replaceFirst('.', '').toUpperCase();
      final type = folder
          ? l10n.commonFolder
          : (extension.isEmpty
              ? l10n.commonFile
              : l10n.detailsFileType(extension));
      final rows = <(OrbitGlyph, String, String)>[
        (
          folder ? OrbitGlyph.folder : OrbitGlyph.library,
          l10n.detailsType,
          type,
        ),
        (
          OrbitGlyph.details,
          l10n.detailsSize,
          folder || size == null ? '—' : formatBytes(size),
        ),
        (OrbitGlyph.folder, l10n.detailsLocation, location),
        (
          OrbitGlyph.recent,
          l10n.detailsModified,
          formatFullDate(row.updatedPhysical, l10n: l10n),
        ),
        (
          OrbitGlyph.lock,
          l10n.detailsStored,
          l10n.detailsEncryptedBeforeStorage,
        ),
      ];
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.page,
            OrbitSpacing.two,
            OrbitSpacing.page,
            OrbitSpacing.six,
          ),
          child: Column(
            key: const ValueKey('node-details-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.actionDetails,
                style: cleanTitleStyle(sheetContext),
              ),
              const SizedBox(height: OrbitSpacing.four),
              CleanGroupCard(
                dividers: false,
                padding: const EdgeInsets.all(14),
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
                        child: Text(
                          row.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: OrbitColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: OrbitSpacing.three),
              CleanGroupCard(
                children: [
                  for (final entry in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: CleanMetrics.rowHorizontalPadding,
                        vertical: 14,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OrbitIcon(
                            entry.$1,
                            size: 20,
                            color: OrbitColors.textSecondary,
                          ),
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
                              style: orbitTabularStyle(
                                theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: OrbitColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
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
    backgroundColor: OrbitColors.settingsBackground,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(OrbitRadii.sheet),
      ),
      side: BorderSide(color: OrbitColors.settingsCardBorder),
    ),
    builder: (sheetContext) {
      Theme.of(sheetContext);
      final l10n = sheetContext.l10n;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.page,
              OrbitSpacing.two,
              OrbitSpacing.page,
              OrbitSpacing.four,
            ),
            child: Column(
              key: const ValueKey('node-history-sheet'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.actionHistory,
                  style: cleanTitleStyle(sheetContext),
                ),
                const SizedBox(height: OrbitSpacing.one),
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                        color: OrbitColors.textSecondary,
                      ),
                ),
                const SizedBox(height: OrbitSpacing.three),
                Flexible(
                  child: FutureBuilder<List<OrbitOp>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return CleanGroupCard(
                          dividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            Text(
                              l10n.rewindLoadFailed,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: OrbitColors.textSecondary),
                            ),
                          ],
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: OrbitLoadingBlock());
                      }
                      final ops = snapshot.data!;
                      if (ops.isEmpty) {
                        return CleanGroupCard(
                          dividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            Text(
                              l10n.rewindEmptyTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: OrbitColors.textSecondary),
                            ),
                          ],
                        );
                      }
                      return Material(
                        color: OrbitColors.settingsCard,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(CleanMetrics.cardRadius),
                          side:
                              BorderSide(color: OrbitColors.settingsCardBorder),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: ops.length,
                          separatorBuilder: (_, __) =>
                              const CleanDivider(indent: 54),
                          itemBuilder: (context, index) {
                            final op = ops[index];
                            return ListTile(
                              key: ValueKey('history-op-$index'),
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: CleanMetrics.rowHorizontalPadding,
                                vertical: 2,
                              ),
                              leading: OrbitIcon(
                                _historyIcon(op.kind),
                                size: CleanMetrics.glyphSize,
                                color: OrbitColors.textSecondary,
                              ),
                              title: Text(
                                _historyLabel(op, l10n),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: OrbitColors.textPrimary,
                                    ),
                              ),
                              subtitle: Text(
                                formatFullDate(op.clock.physicalMillis),
                                style: orbitTabularStyle(
                                  Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: OrbitColors.textSecondary,
                                      ),
                                ),
                              ),
                            );
                          },
                        ),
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

OrbitGlyph _historyIcon(OpKind kind) => switch (kind) {
      OpKind.createFolder => OrbitGlyph.folder,
      OpKind.putVersion => OrbitGlyph.download,
      OpKind.rename => OrbitGlyph.edit,
      OpKind.move => OrbitGlyph.folder,
      OpKind.deleteTombstone => OrbitGlyph.trash,
      OpKind.restore => OrbitGlyph.restore,
      OpKind.purge => OrbitGlyph.trash,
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
  ValueChanged<bool>? onBusy,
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
  onBusy?.call(true);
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
  } finally {
    onBusy?.call(false);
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

Future<bool> toggleFavoriteNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  Future<void> Function()? onChanged,
}) async {
  if (rows.isEmpty) return false;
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
    return true;
  } on Object {
    OrbitToast.showOn(messenger, l10n.favoriteUpdateFailed);
    return false;
  }
}

Future<bool> hideNodeRows(
  BuildContext context,
  WidgetRef ref,
  List<NodeRow> rows, {
  Future<void> Function()? onChanged,
}) async {
  if (rows.isEmpty) return false;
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
    return true;
  } on Object {
    OrbitToast.showOn(messenger, l10n.libraryHideFailed);
    return false;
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
  Key? _selectionBusyKey;
  var _selectionActionInFlight = false;
  var _grid = true;
  var _isDragging = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _headerKeyFor(String label) =>
      _headerKeys.putIfAbsent(label, GlobalKey.new);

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
          heroTag: imageIndex != null ? 'recent-${row.id}' : null,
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
    setState(() {
      _selected.clear();
      _selectionBusyKey = null;
      _selectionActionInFlight = false;
    });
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
    final nodes = await db.ancestorNodesFor([row.parentId]);
    final location = _vaultLocationForRows(
      row.parentId,
      nodes,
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

  void _setSelectionBusy(Key key, bool busy) {
    if (!mounted) return;
    setState(() => _selectionBusyKey = busy ? key : null);
  }

  Future<void> _batchDelete() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('recent-batch-delete');
    try {
      final ok = await deleteNodeRows(
        context,
        ref,
        rows,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _batchShare() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('recent-batch-share');
    try {
      final ok = await shareNodeRows(
        context,
        ref,
        rows,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _batchFavorite() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('recent-batch-favorite');
    setState(() => _selectionBusyKey = key);
    try {
      final ok = await toggleFavoriteNodeRows(context, ref, rows);
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
      if (mounted) setState(() => _selectionBusyKey = null);
    }
  }

  Future<void> _batchHide() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('recent-batch-hide');
    setState(() => _selectionBusyKey = key);
    try {
      final ok = await hideNodeRows(context, ref, rows);
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
      if (mounted) setState(() => _selectionBusyKey = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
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
    const pinnedExtent = 60.0;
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
      child: ColoredBox(
        color: OrbitColors.settingsBackground,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          bottomNavigationBar: selecting
              ? OrbitScrollVisibility(
                  visible: !_isDragging,
                  child: _selectionBar(context),
                )
              : null,
          body: SafeArea(
            top: false,
            child: OrbitTimelineScroll(
              controller: _scrollController,
              sections: sections,
              topOffset: pinnedExtent + timelineDateHeaderExtent(context),
              labelFor: (date) =>
                  '${monthShort(l10n, date.month)} ${date.year}',
              child: OrbitScrollActivityTracker(
                onDraggingChanged: (dragging) {
                  if (_isDragging == dragging || !mounted) return;
                  if (_selected.isNotEmpty) {
                    setState(() => _isDragging = dragging);
                  } else {
                    _isDragging = dragging;
                  }
                },
                child: LayoutBuilder(
                  builder: (context, constraints) => CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 230,
                          child: Center(
                            child: Semantics(
                              header: true,
                              child: Text(
                                selecting
                                    ? l10n.selectionCount(_selected.length)
                                    : l10n.tabRecent,
                                key: selecting
                                    ? const ValueKey(
                                        'recent-selection-count',
                                      )
                                    : const ValueKey('recent-title'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: cleanTitleStyle(context)
                                    ?.copyWith(fontSize: 42),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (selecting) ...[
                        SliverAppBar(
                          pinned: true,
                          automaticallyImplyLeading: false,
                          toolbarHeight: 60,
                          titleSpacing: 0,
                          backgroundColor: OrbitColors.settingsBackground,
                          surfaceTintColor: Colors.transparent,
                          scrolledUnderElevation: 0,
                          leading: IconButton(
                            key: const ValueKey('selection-close'),
                            tooltip: l10n.actionCloseSelection,
                            icon: OrbitIcon(
                              OrbitGlyph.close,
                              size: 24,
                              color: OrbitColors.textPrimary,
                            ),
                            onPressed: _clearSelection,
                          ),
                          actions: [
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
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        SliverAppBar(
                          pinned: true,
                          automaticallyImplyLeading: false,
                          toolbarHeight: 60,
                          titleSpacing: 0,
                          backgroundColor: OrbitColors.settingsBackground,
                          surfaceTintColor: Colors.transparent,
                          scrolledUnderElevation: 0,
                          leading: IconButton(
                            key: const ValueKey('recent-back-home'),
                            tooltip: l10n.actionBack,
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              ref.read(selectedTabProvider.notifier).state = 0;
                            },
                            icon: OrbitIcon(
                              OrbitGlyph.chevronLeft,
                              size: 24,
                              color: OrbitColors.textPrimary,
                            ),
                          ),
                          actions: [
                            _trailingActions(
                              showViewToggle: rows.isNotEmpty,
                            ),
                          ],
                        ),
                      ],
                      ..._body(
                        context,
                        files,
                        rows,
                        groups,
                        sizes,
                        loadThumbnail,
                        selecting,
                        constraints.maxWidth,
                      ),
                      const SliverToBoxAdapter(
                        child: SizedBox(height: 112),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _trailingActions({required bool showViewToggle}) {
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showViewToggle)
          IconButton(
            key: const ValueKey('recent-view-toggle'),
            icon: OrbitIcon(
              _grid ? OrbitGlyph.list : OrbitGlyph.library,
              size: 22,
              color: OrbitColors.textPrimary,
            ),
            tooltip: _grid
                ? l10n.libraryShowListTooltip
                : l10n.libraryShowGridTooltip,
            onPressed: () => setState(() => _grid = !_grid),
          ),
        const _RecentTransfersButton(),
      ],
    );
  }

  Widget _selectionBar(BuildContext context) {
    final l10n = context.l10n;
    return FileSelectionBar(
      busyKey: _selectionBusyKey,
      actions: [
        SelectionAction(
          key: const ValueKey('recent-batch-delete'),
          icon: Icons.delete_outline_rounded,
          glyph: OrbitGlyph.trash,
          label: l10n.actionDelete,
          danger: true,
          onTap: _batchDelete,
        ),
        SelectionAction(
          key: const ValueKey('recent-batch-share'),
          icon: Icons.ios_share_rounded,
          glyph: OrbitGlyph.share,
          label: l10n.actionShare,
          onTap: _batchShare,
        ),
        SelectionAction(
          key: const ValueKey('recent-batch-favorite'),
          icon: Icons.star_border_rounded,
          glyph: OrbitGlyph.heart,
          label: l10n.actionFavorite,
          onTap: _batchFavorite,
        ),
        SelectionAction(
          key: const ValueKey('recent-batch-hide'),
          icon: Icons.visibility_off_outlined,
          glyph: OrbitGlyph.visibilityOff,
          label: l10n.actionHide,
          onTap: _batchHide,
        ),
      ],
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
    double width,
  ) {
    final l10n = context.l10n;
    if (files.hasError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.page,
                  vertical: OrbitSpacing.six,
                ),
                child: CleanGroupCard(
                  dividers: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 30,
                  ),
                  children: [
                    Center(
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: OrbitColors.settingsSubtleButton,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: OrbitColors.settingsCardBorder,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: OrbitIcon(
                          OrbitGlyph.alert,
                          size: CleanMetrics.glyphSize,
                          color: OrbitColors.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      l10n.recentLoadFailed,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: OrbitColors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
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
          child: CleanEmptyCard(
            glyph: OrbitGlyph.recent,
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
            width,
          )
        : _listSlivers(
            context,
            groups,
            sizes,
            loadThumbnail,
            gallery,
            galleryIndex,
            selecting,
          );
  }

  Widget _header(BuildContext context, RecentGroup group) {
    return buildTimelineDateHeader(
      headerKey: _headerKeyFor(group.title),
      label: group.title,
      textKey: ValueKey('recent-group-${group.title}'),
      allSelected: group.rows.every((row) => _selected.contains(row.id)),
      selecting: _selected.isNotEmpty,
      onToggle: () => _toggleSection(group.rows),
      extent: timelineDateHeaderExtent(context),
    );
  }

  Widget _gridSliver(
    BuildContext context,
    RecentGroup group,
    int columns,
    Map<String, int> sizes,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
    bool selecting,
  ) {
    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 1,
        crossAxisSpacing: 1,
        childAspectRatio: 1,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final row = group.rows[index];
          return CleanPhotoTile(
            key: ValueKey('recent-file-${row.id}'),
            nodeId: row.id,
            name: row.name,
            bytes: sizes[row.id],
            isVideo: matchesFileFilter(row.name, FileFilter.videos),
            loadThumbnail: loadThumbnail,
            heroTag: 'recent-${row.id}',
            selecting: selecting,
            selected: _selected.contains(row.id),
            onTap: () => _onRowTap(row, gallery, galleryIndex, selecting),
            onLongPress: () => _toggleSelected(row.id),
          );
        },
        childCount: group.rows.length,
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
    double width,
  ) {
    final columns = width >= 900
        ? 6
        : width >= 640
            ? 5
            : width >= 340
                ? 4
                : 3;
    return [
      for (final group in groups) ...[
        _header(context, group),
        _gridSliver(
          context,
          group,
          columns,
          sizes,
          loadThumbnail,
          gallery,
          galleryIndex,
          selecting,
        ),
      ],
    ];
  }

  List<Widget> _listSlivers(
    BuildContext context,
    List<RecentGroup> groups,
    Map<String, int> sizes,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
    bool selecting,
  ) {
    return [
      for (final group in groups) ...[
        _header(context, group),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.page,
            0,
            OrbitSpacing.page,
            OrbitSpacing.three,
          ),
          sliver: CleanSliverCard(
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (index.isOdd) {
                    return const CleanDivider(indent: 74);
                  }
                  final row = group.rows[index ~/ 2];
                  return _row(
                    context,
                    row,
                    sizes[row.id],
                    loadThumbnail,
                    gallery,
                    galleryIndex,
                    selecting,
                  );
                },
                childCount: group.rows.length * 2 - 1,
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
    int? size,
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
            borderRadius: OrbitRadii.small,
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
            child: TimelineSelectionCheck(
              key: ValueKey('recent-check-${row.id}'),
              selected: selected,
            ),
          ),
        ],
      );
    }
    final time = timelineTimeLabel(row.updatedPhysical, l10n);
    final meta =
        !folder && size != null ? '${formatBytes(size)} · $time' : time;
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        color: selected ? OrbitColors.accentSoft : Colors.transparent,
        child: InkWell(
          key: ValueKey('recent-file-${row.id}'),
          onTap: () => _onRowTap(row, gallery, galleryIndex, selecting),
          onLongPress: () => _toggleSelected(row.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: CleanMetrics.rowMinHeight + 2,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                CleanMetrics.rowHorizontalPadding - 2,
                10,
                OrbitSpacing.two,
                10,
              ),
              child: Row(
                children: [
                  tile,
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: OrbitColors.textPrimary,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: orbitTabularStyle(
                            theme.textTheme.bodySmall?.copyWith(
                              color: OrbitColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!selecting)
                    IconButton(
                      key: ValueKey('recent-menu-${row.id}'),
                      tooltip: l10n.libraryMoreActionsTooltip(row.name),
                      onPressed: () => _openMenu(row),
                      icon: OrbitIcon(
                        OrbitGlyph.more,
                        size: 19,
                        color: OrbitColors.textSecondary,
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

class _RecentTransfersButton extends ConsumerWidget {
  const _RecentTransfersButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final jobs = ref.watch(transferJobsProvider).valueOrNull;
    final active = jobs == null
        ? 0
        : jobs
            .where((row) =>
                row.state == JobState.active.index ||
                row.state == JobState.queued.index ||
                row.state == JobState.paused.index ||
                row.state == JobState.failed.index)
            .length;
    return Semantics(
      label: l10n.transfersTitle,
      button: true,
      child: IconButton(
        key: const ValueKey('open-transfers'),
        tooltip: l10n.transfersTitle,
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        padding: EdgeInsets.zero,
        onPressed: () {
          HapticFeedback.selectionClick();
          ref.read(transfersOpenProvider.notifier).state = true;
        },
        icon: Badge(
          isLabelVisible: active > 0,
          backgroundColor: OrbitColors.accent,
          textColor: OrbitColors.onAccent,
          label: Text('$active'),
          child: OrbitIcon(
            OrbitGlyph.swapVert,
            size: 22,
            color: OrbitColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
