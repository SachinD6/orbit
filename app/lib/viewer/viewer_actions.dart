import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../sharing/share_service.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import 'image_details.dart';

/// Actions offered from the viewer overflow and details sheets.
enum ViewerAction {
  rename,
  details,
  saveCopy,
  share,
  openWith,
  history,
  delete
}

/// Metadata loaded from the database for the viewer details sheet.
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

/// Floating dark overflow card anchored under the viewer's top capsule.
class ViewerOverflowMenu extends StatelessWidget {
  const ViewerOverflowMenu({
    super.key,
    required this.dark,
  });

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final surface = dark ? OrbitViewerColors.menu : OrbitColors.surfaceRaised;
    final border = dark ? OrbitViewerColors.divider : OrbitColors.hairline;
    final text = dark ? OrbitViewerColors.text : OrbitColors.textPrimary;
    final danger = dark ? OrbitViewerColors.danger : OrbitColors.danger;
    return Material(
      key: const ValueKey('viewer-actions-sheet'),
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: 12,
      shadowColor: Colors.black.withOpacity(0.45),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: 220,
          maxWidth: 264,
          maxHeight: MediaQuery.sizeOf(context).height * 0.68,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-details'),
                  label: l10n.actionDetails,
                  color: text,
                  action: ViewerAction.details,
                ),
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-rename'),
                  label: l10n.actionRename,
                  color: text,
                  action: ViewerAction.rename,
                ),
                _DottedDivider(color: border),
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-save'),
                  label: l10n.librarySaveCopy,
                  color: text,
                  action: ViewerAction.saveCopy,
                ),
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-share'),
                  label: l10n.actionShare,
                  color: text,
                  action: ViewerAction.share,
                ),
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-open'),
                  label: l10n.actionOpenWith,
                  color: text,
                  action: ViewerAction.openWith,
                ),
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-history'),
                  label: l10n.actionHistory,
                  color: text,
                  action: ViewerAction.history,
                ),
                _DottedDivider(color: border),
                _MenuRow(
                  tileKey: const ValueKey('viewer-action-delete'),
                  label: l10n.actionDelete,
                  color: danger,
                  action: ViewerAction.delete,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.tileKey,
    required this.label,
    required this.color,
    required this.action,
  });

  final Key tileKey;
  final String label;
  final Color color;
  final ViewerAction action;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: () => Navigator.of(context).pop(action),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 13,
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
      ),
    );
  }
}

class _DottedDivider extends StatelessWidget {
  const _DottedDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: CustomPaint(
        size: const Size(double.infinity, 1),
        painter: _DottedLinePainter(color),
      ),
    );
  }
}

class _DottedLinePainter extends CustomPainter {
  const _DottedLinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    var x = 0.0;
    while (x <= size.width) {
      canvas.drawPoints(PointMode.points, [Offset(x, 0.5)], paint);
      x += 5;
    }
  }

  @override
  bool shouldRepaint(covariant _DottedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Details sheet with a preview, date headline, file facts, and rename.
class ViewerDetailsSheet extends StatelessWidget {
  const ViewerDetailsSheet({
    super.key,
    required this.name,
    required this.metadata,
    required this.isImage,
    this.dimensions,
    this.nodeId,
    this.loadThumbnail,
  });

  final String name;
  final Future<ViewerItemMetadata> metadata;
  final bool isImage;
  final Future<ImageDimensions?>? dimensions;
  final String? nodeId;
  final ThumbnailLoader? loadThumbnail;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: OrbitColors.textSecondary,
    );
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
        child: FutureBuilder<ViewerItemMetadata>(
          future: metadata,
          builder: (context, snapshot) {
            final data = snapshot.data;
            final extension = p.extension(name).replaceFirst('.', '');
            final format = extension.isEmpty
                ? mimeTypeForName(name)
                : '${extension.toUpperCase()} · ${mimeTypeForName(name)}';
            final size = data?.size;
            final created = data?.createdMillis;
            final modified = data?.updatedMillis;
            final headlineMillis = modified ?? created;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (nodeId != null && loadThumbnail != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LayoutBuilder(
                      builder: (context, constraints) => ThumbnailImage(
                        nodeId: nodeId!,
                        name: name,
                        width: constraints.maxWidth,
                        height: 128,
                        borderRadius: 20,
                        loadThumbnail: loadThumbnail,
                      ),
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.four),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          headlineMillis == null
                              ? l10n.actionDetails
                              : formatFullDate(headlineMillis, l10n: l10n),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('viewer-details-rename'),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: Text(l10n.actionRename),
                    ),
                  ],
                ),
                const SizedBox(height: OrbitSpacing.two),
                Text(
                  name,
                  key: const ValueKey('viewer-details-name'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  data?.location ?? l10n.tabLibrary,
                  key: const ValueKey('viewer-details-location'),
                  style: muted,
                ),
                const SizedBox(height: OrbitSpacing.four),
                const Divider(height: 1),
                const SizedBox(height: OrbitSpacing.four),
                Text(
                  format,
                  key: const ValueKey('viewer-details-format'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: OrbitSpacing.two),
                Wrap(
                  spacing: OrbitSpacing.two,
                  runSpacing: OrbitSpacing.one,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      size == null ? '—' : formatBytes(size),
                      key: const ValueKey('viewer-details-size'),
                      style: muted,
                    ),
                    if (size != null && isImage) Text('|', style: muted),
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
                          return Text(
                            value,
                            key: const ValueKey('viewer-details-dimensions'),
                            style: muted,
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: OrbitSpacing.four),
                _MetaLine(
                  valueKey: const ValueKey('viewer-details-created'),
                  label: l10n.detailsCreated,
                  value: created == null
                      ? '—'
                      : formatFullDate(created, l10n: l10n),
                ),
                const SizedBox(height: OrbitSpacing.three),
                _MetaLine(
                  valueKey: const ValueKey('viewer-details-modified'),
                  label: l10n.detailsModified,
                  value: modified == null
                      ? '—'
                      : formatFullDate(modified, l10n: l10n),
                ),
                const SizedBox(height: OrbitSpacing.four),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: OrbitSpacing.three,
                    vertical: OrbitSpacing.three,
                  ),
                  decoration: BoxDecoration(
                    color: OrbitColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: OrbitColors.hairline),
                  ),
                  child: Row(
                    children: [
                      OrbitIcon(
                        OrbitGlyph.lock,
                        size: 18,
                        color: OrbitColors.textSecondary,
                      ),
                      const SizedBox(width: OrbitSpacing.two),
                      Expanded(
                        child: Text(
                          l10n.detailsEncryptedBeforeStorage,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.valueKey,
    required this.label,
    required this.value,
  });

  final Key valueKey;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: OrbitColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            key: valueKey,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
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
                  return const OrbitLoadingBlock();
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
    final (glyph, label) = _historyLabel(op, l10n);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: OrbitColors.accentSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: OrbitIcon(glyph, size: 18, color: OrbitColors.accent),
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

  (OrbitGlyph, String) _historyLabel(OrbitOp op, AppLocalizations l10n) {
    switch (op.kind) {
      case OpKind.createFolder:
        return (OrbitGlyph.folder, l10n.historyOpFolderCreated);
      case OpKind.putVersion:
        return (
          OrbitGlyph.image,
          op.name == null
              ? l10n.historyOpFileAdded
              : l10n.historyOpAdded(op.name!),
        );
      case OpKind.rename:
        return (
          OrbitGlyph.edit,
          op.name == null
              ? l10n.historyOpRenamed
              : l10n.historyOpRenamedTo(op.name!),
        );
      case OpKind.move:
        return (OrbitGlyph.folder, l10n.historyOpMoved);
      case OpKind.deleteTombstone:
        return (OrbitGlyph.trash, l10n.historyOpMovedToTrash);
      case OpKind.restore:
        return (OrbitGlyph.restore, l10n.historyOpRestoredFromTrash);
      case OpKind.purge:
        return (OrbitGlyph.trash, l10n.historyOpDeletedPermanently);
    }
  }
}
