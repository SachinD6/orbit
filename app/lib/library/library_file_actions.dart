import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../sharing/share_service.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../vault/vault_service.dart';
import 'archive_screen.dart';
import 'archive_service.dart';
import 'favorites_store.dart';
import 'node_history_screen.dart';

final shareServiceProvider = Provider<ShareService>((ref) => ShareService());

final archiveServiceProvider = Provider<ArchiveService>(
  (ref) => ArchiveService(
    db: ref.watch(databaseProvider),
    vault: ref.watch(vaultServiceProvider),
  ),
);

enum FileAction {
  rename,
  details,
  saveCopy,
  delete,
  openWith,
  share,
  favorite,
  hide,
  history,
  archive,
}

SnackBar failureSnack(String message, AppLocalizations l10n) => SnackBar(
      content: Text(message.isEmpty ? l10n.libraryDeleteFailed : message),
      action: SnackBarAction(label: l10n.actionOk, onPressed: () {}),
    );

void _showMessage(ScaffoldMessengerState messenger, String message) {
  if (!messenger.mounted) return;
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

Future<String> locationForParent(
  WidgetRef ref,
  String? parentId,
  AppLocalizations l10n,
) async {
  final db = ref.read(databaseProvider);
  final names = <String>[];
  final seen = <String>{};
  String? id = parentId;
  while (id != null && seen.add(id)) {
    final node = await db.orbitNodeById(id);
    if (node == null) break;
    names.insert(0, node.name);
    id = node.parentId;
  }
  return names.isEmpty
      ? l10n.tabLibrary
      : l10n.libraryLocationPath(names.join(' / '));
}

Future<void> openNodeActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required ScaffoldMessengerState messenger,
  required NodeRow row,
  int? size,
  int? itemCount,
  String? location,
  String? archiveParentId,
  ThumbnailLoader? loadThumbnail,
}) async {
  final l10n = context.l10n;
  final db = ref.read(databaseProvider);
  final favorite = await FavoritesStore(db).isFavorite(row.id);
  final resolvedLocation =
      location ?? await locationForParent(ref, row.parentId, l10n);
  if (!context.mounted) return;
  final action = await showModalBottomSheet<FileAction>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _FileActionSheet(
      row: row,
      favorite: favorite,
      size: size,
      itemCount: itemCount,
      location: resolvedLocation,
      loadThumbnail: loadThumbnail,
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case FileAction.rename:
      await renameNodeWithDialog(context, ref, messenger, row);
    case FileAction.details:
      showDetailsSheet(
        context,
        row: row,
        size: size,
        itemCount: itemCount,
        location: resolvedLocation,
      );
    case FileAction.saveCopy:
      await saveCopyNode(context, ref, messenger, row);
    case FileAction.delete:
      await deleteNodes(context, ref, messenger, [row]);
    case FileAction.openWith:
      await openWithNode(context, ref, messenger, row);
    case FileAction.share:
      await shareNodes(context, ref, messenger, [row]);
    case FileAction.favorite:
      await toggleFavoriteNode(ref, messenger, row.id, l10n);
    case FileAction.hide:
      await hideNodes(ref, messenger, [row], l10n);
    case FileAction.history:
      if (!context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => NodeHistoryScreen(nodeId: row.id, name: row.name),
        ),
      );
    case FileAction.archive:
      if (!context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ArchiveScreen(
            nodeId: row.id,
            name: row.name,
            parentId: archiveParentId,
          ),
        ),
      );
  }
}

class _FileActionSheet extends StatelessWidget {
  const _FileActionSheet({
    required this.row,
    required this.favorite,
    required this.location,
    this.size,
    this.itemCount,
    this.loadThumbnail,
  });

  final NodeRow row;
  final bool favorite;
  final int? size;
  final int? itemCount;
  final String location;
  final ThumbnailLoader? loadThumbnail;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final folder = row.kind == NodeKind.folder.index;
    final file = !folder;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final meta = folder
        ? (itemCount == null ? l10n.commonFolder : l10n.itemsCount(itemCount!))
        : [
            if (size != null) formatBytes(size!),
            relativeDate(row.updatedPhysical, l10n: l10n),
          ].join(' · ');
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          key: const ValueKey('file-action-sheet'),
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.four,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!folder && isThumbnailImageName(row.name))
                    ThumbnailImage(
                      nodeId: row.id,
                      name: row.name,
                      size: 52,
                      loadThumbnail: loadThumbnail,
                    )
                  else
                    TypeTile(name: row.name, folder: folder, size: 52),
                  const SizedBox(width: OrbitSpacing.three),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: OrbitColors.textSecondary),
                        ),
                        Text(
                          location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: OrbitColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: OrbitSpacing.four),
              if (file)
                _tile(
                  context,
                  key: ValueKey('action-open-with-${row.id}'),
                  icon: Icons.open_in_new_rounded,
                  label: l10n.actionOpenWith,
                  action: FileAction.openWith,
                ),
              if (file)
                _tile(
                  context,
                  key: ValueKey('action-share-${row.id}'),
                  icon: Icons.ios_share_rounded,
                  label: l10n.actionShare,
                  action: FileAction.share,
                ),
              _tile(
                context,
                key: ValueKey('action-favorite-${row.id}'),
                icon: favorite ? Icons.star_rounded : Icons.star_border_rounded,
                label: favorite ? l10n.favoriteRemove : l10n.favoriteAdd,
                action: FileAction.favorite,
              ),
              if (file)
                _tile(
                  context,
                  key: ValueKey('menu-save-copy-${row.id}'),
                  icon: Icons.download_outlined,
                  label: l10n.librarySaveCopy,
                  action: FileAction.saveCopy,
                ),
              _tile(
                context,
                key: ValueKey('menu-rename-${row.id}'),
                icon: Icons.edit_outlined,
                label: l10n.actionRename,
                action: FileAction.rename,
              ),
              _tile(
                context,
                key: ValueKey('menu-details-${row.id}'),
                icon: Icons.info_outline,
                label: l10n.actionDetails,
                action: FileAction.details,
              ),
              _tile(
                context,
                key: ValueKey('action-history-${row.id}'),
                icon: Icons.history,
                label: l10n.actionHistory,
                action: FileAction.history,
              ),
              if (file && isZipName(row.name))
                _tile(
                  context,
                  key: ValueKey('action-archive-${row.id}'),
                  icon: Icons.archive_outlined,
                  label: l10n.libraryBrowseArchive,
                  action: FileAction.archive,
                ),
              _tile(
                context,
                key: ValueKey('action-hide-${row.id}'),
                icon: Icons.visibility_off_outlined,
                label: l10n.libraryHideFromLibrary,
                action: FileAction.hide,
              ),
              _tile(
                context,
                key: ValueKey('menu-delete-${row.id}'),
                icon: Icons.delete_outline,
                label: l10n.actionDelete,
                action: FileAction.delete,
                danger: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required FileAction action,
    bool danger = false,
  }) {
    final color = danger ? OrbitColors.danger : null;
    return ListTile(
      key: key,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.two),
      leading: Icon(icon, size: 21, color: color),
      title: Text(label, style: TextStyle(color: color)),
      onTap: () => Navigator.of(context).pop(action),
    );
  }
}

Future<void> renameNodeWithDialog(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  NodeRow row, {
  VoidCallback? onRenamed,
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
  try {
    await ref.read(vaultServiceProvider).rename(row.id, name);
    _showMessage(messenger, l10n.libraryRenamed);
    onRenamed?.call();
  } on VaultServiceException catch (error) {
    if (messenger.mounted) {
      messenger.showSnackBar(failureSnack(error.message, l10n));
    }
  } on Object {
    _showMessage(messenger, l10n.libraryRenameFailed);
  }
}

class _BatchRenameValues {
  const _BatchRenameValues({
    required this.prefix,
    required this.suffix,
    required this.numbering,
    required this.start,
  });

  final String prefix;
  final String suffix;
  final bool numbering;
  final int start;
}

class _BatchRenameDialog extends StatefulWidget {
  const _BatchRenameDialog({required this.count});

  final int count;

  @override
  State<_BatchRenameDialog> createState() => _BatchRenameDialogState();
}

class _BatchRenameDialogState extends State<_BatchRenameDialog> {
  final _prefix = TextEditingController();
  final _suffix = TextEditingController();
  final _start = TextEditingController(text: '1');
  var _numbering = true;

  @override
  void dispose() {
    _prefix.dispose();
    _suffix.dispose();
    _start.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.batchRenameTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.batchSelected(widget.count)),
            const SizedBox(height: OrbitSpacing.three),
            TextFormField(
              key: const ValueKey('batch-rename-prefix'),
              controller: _prefix,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.batchPrefixLabel),
            ),
            const SizedBox(height: OrbitSpacing.two),
            TextFormField(
              key: const ValueKey('batch-rename-suffix'),
              controller: _suffix,
              decoration: InputDecoration(labelText: l10n.batchSuffixLabel),
            ),
            SwitchListTile(
              key: const ValueKey('batch-rename-numbering'),
              contentPadding: EdgeInsets.zero,
              value: _numbering,
              title: Text(l10n.batchAddNumbering),
              onChanged: (value) => setState(() => _numbering = value),
            ),
            if (_numbering)
              TextFormField(
                key: const ValueKey('batch-rename-start'),
                controller: _start,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: l10n.batchStartAtLabel),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('batch-rename-save'),
          onPressed: () => Navigator.of(context).pop(
            _BatchRenameValues(
              prefix: _prefix.text,
              suffix: _suffix.text,
              numbering: _numbering,
              start: int.tryParse(_start.text.trim()) ?? 1,
            ),
          ),
          child: Text(l10n.actionRename),
        ),
      ],
    );
  }
}

Future<bool> batchRenameNodes(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  List<NodeRow> rows,
) async {
  if (rows.isEmpty) return false;
  final l10n = context.l10n;
  final values = await showDialog<_BatchRenameValues>(
    context: context,
    builder: (_) => _BatchRenameDialog(count: rows.length),
  );
  if (values == null || !context.mounted) return false;
  final names = <String, String>{};
  var number = values.start;
  for (final row in rows) {
    final folder = row.kind == NodeKind.folder.index;
    final ext = folder ? '' : p.extension(row.name);
    final stem = folder ? row.name : p.basenameWithoutExtension(row.name);
    final body = values.numbering ? '$number' : stem;
    names[row.id] = '${values.prefix}$body${values.suffix}$ext';
    number++;
  }
  try {
    await ref.read(vaultServiceProvider).renameMany(names);
    _showMessage(
      messenger,
      rows.length == 1
          ? l10n.libraryRenamed
          : l10n.batchRenamedMany(rows.length),
    );
    return true;
  } on VaultServiceException catch (error) {
    if (messenger.mounted) {
      messenger.showSnackBar(failureSnack(error.message, l10n));
    }
  } on Object {
    _showMessage(messenger, l10n.batchRenameFailed);
  }
  return false;
}

void showDetailsSheet(
  BuildContext context, {
  required NodeRow row,
  required String location,
  int? size,
  int? itemCount,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _DetailsSheet(
      row: row,
      size: size,
      itemCount: itemCount,
      location: location,
    ),
  );
}

String _fileTypeLabel(String name, AppLocalizations l10n) {
  final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
  if (ext.isEmpty) return l10n.commonFile;
  return l10n.detailsFileType(ext.toUpperCase());
}

class _DetailsSheet extends StatelessWidget {
  const _DetailsSheet({
    required this.row,
    required this.size,
    required this.itemCount,
    required this.location,
  });

  final NodeRow row;
  final int? size;
  final int? itemCount;
  final String location;

  @override
  Widget build(BuildContext context) {
    final folder = row.kind == NodeKind.folder.index;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final rows = <(IconData, String, String)>[
      (
        folder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
        l10n.detailsType,
        folder ? l10n.commonFolder : _fileTypeLabel(row.name, l10n),
      ),
      (
        Icons.saved_search_outlined,
        l10n.detailsSize,
        folder
            ? (itemCount == null ? '—' : l10n.itemsCount(itemCount!))
            : (size == null ? '—' : formatBytes(size!)),
      ),
      (Icons.folder_outlined, l10n.detailsLocation, location),
      (
        Icons.add_circle_outline,
        l10n.detailsCreated,
        formatFullDate(row.createdPhysical, l10n: l10n),
      ),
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
        key: const ValueKey('details-sheet'),
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          0,
          OrbitSpacing.four,
          OrbitSpacing.six,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.actionDetails, style: theme.textTheme.titleLarge),
            const SizedBox(height: OrbitSpacing.four),
            Row(
              children: [
                TypeTile(name: row.name, folder: folder, size: 48),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Text(
                    row.name,
                    style: theme.textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
                borderRadius: BorderRadius.circular(20),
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
                          Icon(
                            entry.$1,
                            size: 20,
                            color: OrbitColors.accent,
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
  }
}

Future<bool> saveCopyNode(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  NodeRow row,
) async {
  final l10n = context.l10n;
  String? target;
  try {
    target = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.librarySaveCopyDialogTitle,
    );
  } on Object {
    _showMessage(messenger, l10n.folderPickerFailed);
    return false;
  }
  if (target == null || target.isEmpty) return false;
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
    await ref.read(vaultServiceProvider).exportNodeToFile(
          row.id,
          destination,
        );
    _showMessage(messenger, l10n.librarySaved(p.basename(destination.path)));
    return true;
  } on VaultServiceException catch (error) {
    if (messenger.mounted) {
      messenger.showSnackBar(failureSnack(error.message, l10n));
    }
  } on Object {
    _showMessage(messenger, l10n.librarySaveFailed);
  }
  return false;
}

Future<bool> deleteNodes(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  List<NodeRow> rows,
) async {
  final l10n = context.l10n;
  final service = ref.read(vaultServiceProvider);
  final ids = [for (final row in rows) row.id];
  try {
    final processed = await service.deleteMany(ids);
    if (processed.isEmpty) {
      _showMessage(messenger, l10n.libraryDeleteFailed);
      return false;
    }
    if (processed.length == 1) {
      final row = rows.firstWhere(
        (candidate) => candidate.id == processed.first,
        orElse: () => rows.first,
      );
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.movedToTrash),
          action: SnackBarAction(
            label: l10n.actionUndo,
            onPressed: () => _undoRestore(
              service,
              messenger,
              [row],
              l10n,
            ),
          ),
        ),
      );
    } else {
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.movedCountToTrash(processed.length)),
          action: SnackBarAction(
            label: l10n.actionUndo,
            onPressed: () => _undoRestore(
              service,
              messenger,
              [
                for (final row in rows)
                  if (processed.contains(row.id)) row,
              ],
              l10n,
            ),
          ),
        ),
      );
    }
    return true;
  } on Object {
    _showMessage(messenger, l10n.libraryDeleteFailed);
    return false;
  }
}

Future<void> _undoRestore(
  VaultService service,
  ScaffoldMessengerState messenger,
  List<NodeRow> rows,
  AppLocalizations l10n,
) async {
  try {
    final restored = await service.restoreMany([for (final r in rows) r.id]);
    if (!messenger.mounted) return;
    if (restored.length == 1) {
      final row = rows.firstWhere(
        (candidate) => candidate.id == restored.first,
        orElse: () => rows.first,
      );
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestored(row.name))),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.restoredCountItems(restored.length))),
      );
    }
  } on VaultServiceException catch (error) {
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  } on Object {
    _showMessage(messenger, l10n.libraryRestoreFailed);
  }
}

Future<bool> hideNodes(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  List<NodeRow> rows,
  AppLocalizations l10n,
) async {
  if (rows.isEmpty) return false;
  final store = HiddenStore(ref.read(databaseProvider));
  try {
    for (final row in rows) {
      await store.hide(row.id);
    }
    if (messenger.mounted) {
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            rows.length == 1
                ? l10n.hiddenFromLibrary
                : l10n.hiddenCountItems(rows.length),
          ),
          action: SnackBarAction(
            label: l10n.actionUndo,
            onPressed: () async {
              for (final row in rows) {
                await store.show(row.id);
              }
            },
          ),
        ),
      );
    }
    return true;
  } on Object {
    _showMessage(messenger, l10n.libraryHideFailed);
    return false;
  }
}

Future<bool> toggleFavoriteNode(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  String nodeId,
  AppLocalizations l10n,
) async {
  final store = FavoritesStore(ref.read(databaseProvider));
  try {
    final favorite = await store.toggleFavorite(nodeId);
    _showMessage(
      messenger,
      favorite ? l10n.favoriteAdded : l10n.favoriteRemoved,
    );
    return favorite;
  } on Object {
    _showMessage(messenger, l10n.favoriteUpdateFailed);
    return false;
  }
}

Future<void> setFavoriteNodes(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  Iterable<String> nodeIds,
  bool favorite,
  AppLocalizations l10n,
) async {
  final store = FavoritesStore(ref.read(databaseProvider));
  try {
    for (final id in nodeIds) {
      await store.setFavorite(id, favorite);
    }
    _showMessage(
      messenger,
      favorite ? l10n.favoriteAdded : l10n.favoriteRemoved,
    );
  } on Object {
    _showMessage(messenger, l10n.favoriteUpdateFailed);
  }
}

Future<bool> _confirmOutbound(
  BuildContext context, {
  required bool share,
  required int count,
}) async {
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('outbound-dialog'),
      title: Text(
        share
            ? (count == 1
                ? l10n.shareOutsideTitle
                : l10n.shareCountTitle(count))
            : l10n.openOutsideTitle,
      ),
      content: Text(l10n.outboundConfirmBody),
      actions: [
        TextButton(
          key: const ValueKey('outbound-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('outbound-confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(share ? l10n.actionShare : l10n.actionOpen),
        ),
      ],
    ),
  );
  return confirmed == true;
}

Future<Directory> _prepareShareDirectory(
  WidgetRef ref,
  ShareService share,
) async {
  try {
    await share.cleanupShared();
  } on Object {
    // Native cleanup is best effort; still clear the app-side temp folder.
  }
  final appDir = ref.read(appDirectoryProvider);
  final tempDir = Directory(p.join(appDir.path, shareTempDirectoryName));
  try {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  } on Object {
    // Fall through and try to recreate the directory.
  }
  await tempDir.create(recursive: true);
  return tempDir;
}

Future<void> _showOutboundError(
  ScaffoldMessengerState messenger,
  Object error,
  String fallback,
) async {
  String message = fallback;
  if (error is ShareException) {
    message = error.message;
  } else if (error is VaultServiceException) {
    message = error.message;
  }
  _showMessage(messenger, message.isEmpty ? fallback : message);
}

Future<bool> shareNodes(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  List<NodeRow> rows,
) async {
  final l10n = context.l10n;
  final files = [
    for (final row in rows)
      if (row.kind == NodeKind.fileNode.index) row,
  ];
  if (files.isEmpty) {
    _showMessage(messenger, l10n.shareSelectFiles);
    return false;
  }
  if (!await _confirmOutbound(
    context,
    share: true,
    count: files.length,
  )) {
    return false;
  }
  final share = ref.read(shareServiceProvider);
  final vault = ref.read(vaultServiceProvider);
  try {
    final tempDir = await _prepareShareDirectory(ref, share);
    final out = <ShareFile>[];
    for (final row in files) {
      final file = await vault.decryptToTempFile(
        row.id,
        directory: tempDir,
        fileName: row.name,
      );
      out.add(
        ShareFile(path: file.path, mimeType: mimeTypeForName(row.name)),
      );
    }
    final shared = await share.shareFiles(out);
    if (!shared) {
      _showMessage(messenger, l10n.shareUnavailable);
      return false;
    }
    return true;
  } on Object catch (error) {
    await _showOutboundError(
      messenger,
      error,
      l10n.shareFilesFailed,
    );
    return false;
  }
}

Future<bool> openWithNode(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  NodeRow row,
) async {
  if (row.kind != NodeKind.fileNode.index) return false;
  final l10n = context.l10n;
  if (!await _confirmOutbound(context, share: false, count: 1)) return false;
  final share = ref.read(shareServiceProvider);
  final vault = ref.read(vaultServiceProvider);
  try {
    final tempDir = await _prepareShareDirectory(ref, share);
    final file = await vault.decryptToTempFile(
      row.id,
      directory: tempDir,
      fileName: row.name,
    );
    final opened = await share.openFile(
      ShareFile(path: file.path, mimeType: mimeTypeForName(row.name)),
    );
    if (!opened) {
      _showMessage(messenger, l10n.openFileNoApp);
      return false;
    }
    return true;
  } on Object catch (error) {
    await _showOutboundError(
      messenger,
      error,
      l10n.openFileFailed,
    );
    return false;
  }
}

Future<bool> compressNodes(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  List<NodeRow> rows,
  AppLocalizations l10n, {
  required String? parentId,
}) async {
  if (rows.isEmpty) return false;
  if (messenger.mounted) {
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 30),
        content: Text(
          rows.length == 1
              ? l10n.compressProgressSingle
              : l10n.compressProgressMany(rows.length),
        ),
      ),
    );
  }
  try {
    final service = ref.read(archiveServiceProvider);
    final newId = await service.createZipFromNodes(
      [for (final row in rows) row.id],
      parentId: parentId,
    );
    final created = await ref.read(databaseProvider).nodeById(newId);
    _showMessage(
      messenger,
      l10n.compressCreated(created?.name ?? 'archive.zip'),
    );
    return true;
  } on FormatException catch (error) {
    _showMessage(messenger, error.message);
  } on VaultServiceException catch (error) {
    _showMessage(messenger, error.message);
  } on Object {
    _showMessage(messenger, l10n.compressFailed);
  }
  return false;
}
