import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../sharing/share_service.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import 'image_details.dart';

/// Actions offered from the viewer overflow sheet for every file type.
enum ViewerAction {
  rename,
  details,
  saveCopy,
  share,
  openWith,
  history,
  delete
}

/// Metadata loaded from the database for the viewer header and details sheet.
class ViewerItemMetadata {
  const ViewerItemMetadata({
    required this.location,
    this.size,
    this.createdMillis,
    this.updatedMillis,
  });

  final String location;
  final int? size;
  final int? createdMillis;
  final int? updatedMillis;
}

/// Reads size, dates and ancestor location for [nodeId]. Missing rows and
/// errors fall back to the root label so the viewer stays usable.
Future<ViewerItemMetadata> loadViewerItemMetadata(
  OrbitDatabase db,
  String nodeId, {
  required String rootLabel,
}) async {
  try {
    final node = await db.nodeById(nodeId);
    if (node == null) return ViewerItemMetadata(location: rootLabel);
    final version = await db.currentVersionWithParts(nodeId);
    final names = <String>[];
    final seen = <String>{nodeId};
    String? parentId = node.parentId;
    while (parentId != null && seen.add(parentId)) {
      final parent = await db.nodeById(parentId);
      if (parent == null) break;
      names.insert(0, parent.name);
      parentId = parent.parentId;
    }
    return ViewerItemMetadata(
      location: [rootLabel, ...names].join(' / '),
      size: version?.version.size,
      createdMillis: node.createdPhysical,
      updatedMillis: node.updatedPhysical,
    );
  } on Object {
    return ViewerItemMetadata(location: rootLabel);
  }
}

/// Overflow sheet with a file header and every viewer action.
class ViewerActionsSheet extends StatelessWidget {
  const ViewerActionsSheet({
    super.key,
    required this.name,
    required this.metadata,
    this.byteCount,
  });

  final String name;
  final Future<ViewerItemMetadata> metadata;
  final int? byteCount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('viewer-actions-sheet'),
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          OrbitSpacing.two,
          OrbitSpacing.four,
          OrbitSpacing.six,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: OrbitColors.hairline,
                  borderRadius: BorderRadius.circular(OrbitRadii.full),
                ),
              ),
            ),
            const SizedBox(height: OrbitSpacing.four),
            _ActionsHeader(
                name: name, metadata: metadata, byteCount: byteCount),
            const SizedBox(height: OrbitSpacing.four),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-rename'),
              icon: Icons.edit_outlined,
              label: l10n.actionRename,
              action: ViewerAction.rename,
            ),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-details'),
              icon: Icons.info_outline,
              label: l10n.actionDetails,
              action: ViewerAction.details,
            ),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-save'),
              icon: Icons.download_outlined,
              label: l10n.librarySaveCopy,
              action: ViewerAction.saveCopy,
            ),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-share'),
              icon: Icons.ios_share_outlined,
              label: l10n.actionShare,
              action: ViewerAction.share,
            ),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-open'),
              icon: Icons.open_in_new,
              label: l10n.actionOpenWith,
              action: ViewerAction.openWith,
            ),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-history'),
              icon: Icons.history,
              label: l10n.actionHistory,
              action: ViewerAction.history,
            ),
            const Divider(height: OrbitSpacing.four),
            _ActionTile(
              tileKey: const ValueKey('viewer-action-delete'),
              icon: Icons.delete_outline,
              label: l10n.actionDelete,
              action: ViewerAction.delete,
              color: OrbitColors.danger,
            ),
            const SizedBox(height: OrbitSpacing.two),
            Text(
              l10n.viewerActionsSyncNote,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionsHeader extends StatelessWidget {
  const _ActionsHeader({
    required this.name,
    required this.metadata,
    required this.byteCount,
  });

  final String name;
  final Future<ViewerItemMetadata> metadata;
  final int? byteCount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return FutureBuilder<ViewerItemMetadata>(
      future: metadata,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final size = data?.size ?? byteCount;
        final updated = data?.updatedMillis;
        final location = data?.location ?? l10n.tabLibrary;
        final summary = [
          if (size != null) formatBytes(size),
          if (updated != null) relativeDate(updated, l10n: l10n),
        ];
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TypeTile(name: name, size: 52),
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      name,
                      key: const ValueKey('viewer-actions-name'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      summary.join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        Icons.lock_outline,
                        size: 14,
                        color: OrbitColors.textSecondary,
                      ),
                      const SizedBox(width: OrbitSpacing.one),
                      Flexible(
                        child: Text(
                          l10n.libraryEncryptedOnPhone,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.tileKey,
    required this.icon,
    required this.label,
    required this.action,
    this.color,
  });

  final Key tileKey;
  final IconData icon;
  final String label;
  final ViewerAction action;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: tileKey,
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 24,
      leading: Icon(icon, size: 22, color: color ?? OrbitColors.accent),
      title: Text(
        label,
        style: TextStyle(color: color ?? OrbitColors.textPrimary),
      ),
      trailing: Icon(
        Icons.chevron_right,
        size: 20,
        color: color ?? OrbitColors.textSecondary,
      ),
      onTap: () => Navigator.of(context).pop(action),
    );
  }
}

/// Details sheet with type, format, dimensions, dates, location and storage.
class ViewerDetailsSheet extends StatelessWidget {
  const ViewerDetailsSheet({
    super.key,
    required this.name,
    required this.metadata,
    required this.isImage,
    this.dimensions,
  });

  final String name;
  final Future<ViewerItemMetadata> metadata;
  final bool isImage;
  final Future<ImageDimensions?>? dimensions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('viewer-details-sheet'),
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          OrbitSpacing.two,
          OrbitSpacing.four,
          OrbitSpacing.six,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: OrbitColors.hairline,
                  borderRadius: BorderRadius.circular(OrbitRadii.full),
                ),
              ),
            ),
            const SizedBox(height: OrbitSpacing.four),
            Text(l10n.actionDetails, style: theme.textTheme.titleLarge),
            const SizedBox(height: OrbitSpacing.four),
            Row(
              children: [
                TypeTile(name: name, size: 48),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: OrbitSpacing.four),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.one,
              ),
              decoration: BoxDecoration(
                color: OrbitColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: OrbitColors.hairline),
              ),
              child: FutureBuilder<ViewerItemMetadata>(
                future: metadata,
                builder: (context, snapshot) {
                  final data = snapshot.data;
                  final extension = p.extension(name).replaceFirst('.', '');
                  final type = extension.isEmpty
                      ? l10n.commonFile
                      : l10n.detailsFileType(extension.toUpperCase());
                  final format = extension.isEmpty
                      ? mimeTypeForName(name)
                      : '${extension.toUpperCase()} · ${mimeTypeForName(name)}';
                  final size = data?.size;
                  final created = data?.createdMillis;
                  final modified = data?.updatedMillis;
                  return Column(
                    children: [
                      _DetailRow(
                        icon: Icons.insert_drive_file_outlined,
                        label: l10n.detailsType,
                        value: type,
                      ),
                      _DetailRow(
                        valueKey: const ValueKey('viewer-details-format'),
                        icon: Icons.category_outlined,
                        label: l10n.viewerDetailsFormat,
                        value: format,
                      ),
                      if (isImage)
                        FutureBuilder<ImageDimensions?>(
                          future: dimensions,
                          builder: (context, dimsSnapshot) {
                            final dims = dimsSnapshot.data;
                            final value = dimsSnapshot.connectionState ==
                                    ConnectionState.done
                                ? (dims == null
                                    ? l10n.viewerDetailsUnavailable
                                    : '${dims.width} × ${dims.height} px')
                                : l10n.viewerDetailsReading;
                            return _DetailRow(
                              valueKey:
                                  const ValueKey('viewer-details-dimensions'),
                              icon: Icons.aspect_ratio_outlined,
                              label: l10n.viewerDetailsDimensions,
                              value: value,
                            );
                          },
                        ),
                      _DetailRow(
                        valueKey: const ValueKey('viewer-details-size'),
                        icon: Icons.saved_search_outlined,
                        label: l10n.detailsSize,
                        value: size == null ? '—' : formatBytes(size),
                      ),
                      _DetailRow(
                        valueKey: const ValueKey('viewer-details-created'),
                        icon: Icons.add_circle_outline,
                        label: l10n.detailsCreated,
                        value: created == null
                            ? '—'
                            : formatFullDate(created, l10n: l10n),
                      ),
                      _DetailRow(
                        valueKey: const ValueKey('viewer-details-modified'),
                        icon: Icons.schedule_outlined,
                        label: l10n.detailsModified,
                        value: modified == null
                            ? '—'
                            : formatFullDate(modified, l10n: l10n),
                      ),
                      _DetailRow(
                        valueKey: const ValueKey('viewer-details-location'),
                        icon: Icons.folder_outlined,
                        label: l10n.detailsLocation,
                        value: data?.location ?? l10n.tabLibrary,
                      ),
                      _DetailRow(
                        valueKey: const ValueKey('viewer-details-stored'),
                        icon: Icons.lock_outline,
                        label: l10n.detailsStored,
                        value: l10n.detailsEncryptedBeforeStorage,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueKey,
  });

  final IconData icon;
  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.two + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: OrbitColors.accent),
          const SizedBox(width: OrbitSpacing.three),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: OrbitColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  key: valueKey,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Timeline sheet over the encrypted metadata ops touching one node.
class ViewerHistorySheet extends StatelessWidget {
  const ViewerHistorySheet({
    super.key,
    required this.name,
    required this.history,
  });

  final String name;
  final Future<List<OrbitOp>> history;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('viewer-history-sheet'),
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          OrbitSpacing.two,
          OrbitSpacing.four,
          OrbitSpacing.six,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: OrbitColors.hairline,
                  borderRadius: BorderRadius.circular(OrbitRadii.full),
                ),
              ),
            ),
            const SizedBox(height: OrbitSpacing.four),
            Text(l10n.actionHistory, style: theme.textTheme.titleLarge),
            const SizedBox(height: OrbitSpacing.one),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: OrbitSpacing.four),
            FutureBuilder<List<OrbitOp>>(
              future: history,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    l10n.rewindLoadFailed,
                    style: theme.textTheme.bodyMedium,
                  );
                }
                final ops = snapshot.data;
                if (ops == null) {
                  return const Padding(
                    padding: EdgeInsets.all(OrbitSpacing.four),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (ops.isEmpty) {
                  return Text(
                    l10n.rewindEmptyTitle,
                    style: theme.textTheme.bodyMedium,
                  );
                }
                return Column(
                  children: [
                    for (var index = 0; index < ops.length; index++)
                      _HistoryRow(
                        op: ops[index],
                        last: index == ops.length - 1,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.op, required this.last});

  final OrbitOp op;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final (icon, label) = _historyLabel(op, l10n);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: OrbitColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 17, color: OrbitColors.accent),
            ),
            if (!last)
              Container(
                width: 2,
                height: 28,
                color: OrbitColors.hairline,
              ),
          ],
        ),
        const SizedBox(width: OrbitSpacing.three),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 5, bottom: OrbitSpacing.three),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatFullDate(op.clock.physicalMillis, l10n: l10n),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  (IconData, String) _historyLabel(OrbitOp op, AppLocalizations l10n) {
    switch (op.kind) {
      case OpKind.createFolder:
        return (Icons.create_new_folder_outlined, l10n.historyOpFolderCreated);
      case OpKind.putVersion:
        return (
          Icons.upload_file_outlined,
          op.name == null
              ? l10n.historyOpFileAdded
              : l10n.historyOpAdded(op.name!),
        );
      case OpKind.rename:
        return (
          Icons.edit_outlined,
          op.name == null
              ? l10n.historyOpRenamed
              : l10n.historyOpRenamedTo(op.name!),
        );
      case OpKind.move:
        return (Icons.drive_file_move_outline, l10n.historyOpMoved);
      case OpKind.deleteTombstone:
        return (Icons.delete_outline, l10n.historyOpMovedToTrash);
      case OpKind.restore:
        return (Icons.restore, l10n.historyOpRestoredFromTrash);
      case OpKind.purge:
        return (
          Icons.delete_forever_outlined,
          l10n.historyOpDeletedPermanently
        );
    }
  }
}
