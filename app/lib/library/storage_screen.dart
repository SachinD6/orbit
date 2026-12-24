import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/clean_surfaces.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'category_screen.dart';

class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});

  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageData {
  const _StorageData({
    required this.summary,
    required this.counts,
    required this.nodesById,
  });

  final StorageSummary summary;
  final LibrarySummary counts;
  final Map<String, OrbitNode> nodesById;
}

String _storageLocationFor(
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

class _StorageScreenState extends ConsumerState<StorageScreen> {
  late Future<_StorageData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_StorageData> _load() async {
    final vault = ref.read(vaultServiceProvider);
    final db = ref.read(databaseProvider);
    final summary = await vault.storageSummary();
    final counts = await db.librarySummary();
    final nodes = await db.allNodes();
    return _StorageData(
      summary: summary,
      counts: counts,
      nodesById: {for (final node in nodes) node.id: node},
    );
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    return CleanPageScaffold(
      key: const ValueKey('storage-screen'),
      title: l10n.storageTitle,
      body: FutureBuilder<_StorageData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) return _errorBody(context);
          final data = snapshot.data;
          if (data == null) {
            return const Center(
              child: OrbitLoadingBlock(
                key: ValueKey('storage-loading'),
              ),
            );
          }
          final summary = data.summary;
          if (data.counts.files == 0 &&
              data.counts.folders == 0 &&
              summary.trashBytes == 0) {
            return CleanEmptyCard(
              key: const ValueKey('storage-empty'),
              glyph: OrbitGlyph.pieChart,
              title: l10n.storageEmptyTitle,
              body: l10n.storageEmptyBody,
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final inset = cleanContentInset(constraints.maxWidth);
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  OrbitSpacing.page + inset,
                  4,
                  OrbitSpacing.page + inset,
                  36,
                ),
                children: [
                  _overviewCard(context, data),
                  const SizedBox(height: 14),
                  _trashCard(context, summary),
                  const SizedBox(height: 22),
                  CleanSectionLabel(l10n.storageByCategory),
                  _categoryCard(context, summary),
                  const SizedBox(height: 22),
                  CleanSectionLabel(l10n.storageByFolder),
                  _folderCard(context, data),
                  const SizedBox(height: 22),
                  CleanSectionLabel(l10n.storageLargestFiles),
                  _largestCard(context, data),
                  const SizedBox(height: 22),
                  CleanSectionLabel(l10n.storageDuplicates),
                  _duplicatesCard(context, data),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _errorBody(BuildContext context) {
    final l10n = context.l10n;
    return CleanEmptyCard(
      key: const ValueKey('storage-error'),
      glyph: OrbitGlyph.alert,
      iconColor: OrbitColors.danger,
      title: l10n.storageLoadFailed,
      body: l10n.storageEmptyBody,
      primaryKey: const ValueKey('storage-retry'),
      primaryLabel: l10n.actionRetry,
      onPrimary: _reload,
    );
  }

  Widget _overviewCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final summary = data.summary;
    final segments = <OrbitStorageSegment>[
      OrbitStorageSegment(
        bytes: summary.categoryBytes['images'] ?? 0,
        color: OrbitColors.accent,
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['videos'] ?? 0,
        color: OrbitColors.accent.withOpacity(0.76),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['audio'] ?? 0,
        color: OrbitColors.accent.withOpacity(0.56),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['documents'] ?? 0,
        color: OrbitColors.accent.withOpacity(0.38),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['other'] ?? 0,
        color: OrbitColors.textSecondary.withOpacity(0.45),
      ),
    ];
    return CleanGroupCard(
      dividers: false,
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            OrbitStorageDial(
              totalBytes: summary.liveBytes,
              segments: segments,
              size: 104,
              totalKey: const ValueKey('storage-total'),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.storageStoredInVault,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                      color: OrbitColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${l10n.filesCount(data.counts.files)} · '
                    '${l10n.foldersCount(data.counts.folders)}',
                    style: orbitTabularStyle(
                      theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        color: OrbitColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _trashCard(BuildContext context, StorageSummary summary) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return CleanGroupCard(
      key: const ValueKey('storage-trash'),
      children: [
        CleanRow(
          glyph: OrbitGlyph.trash,
          title: l10n.storageInTrash,
          subtitle: l10n.storageInTrashSubtitle,
          showChevron: false,
          trailing: Text(
            formatBytes(summary.trashBytes),
            key: const ValueKey('storage-trash-size'),
            style: orbitTabularStyle(
              theme.textTheme.bodyMedium?.copyWith(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: OrbitColors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _categoryCard(BuildContext context, StorageSummary summary) {
    final l10n = context.l10n;
    final categories = [
      ('images', l10n.filterImages),
      ('videos', l10n.filterVideos),
      ('audio', l10n.filterAudio),
      ('documents', l10n.filterDocuments),
      ('other', l10n.filterOther),
    ];
    return CleanGroupCard(
      dividers: false,
      padding: const EdgeInsets.symmetric(
        horizontal: CleanMetrics.rowHorizontalPadding,
        vertical: 16,
      ),
      children: [
        for (var i = 0; i < categories.length; i++)
          Padding(
            key: ValueKey('storage-category-${categories[i].$1}'),
            padding: EdgeInsets.only(
              bottom: i == categories.length - 1 ? 0 : 14,
            ),
            child: _breakdownRow(
              context,
              label: categories[i].$2,
              bytes: summary.categoryBytes[categories[i].$1] ?? 0,
              total: summary.liveBytes,
            ),
          ),
      ],
    );
  }

  Widget _breakdownRow(
    BuildContext context, {
    required String label,
    required int bytes,
    required int total,
  }) {
    final theme = Theme.of(context);
    final ratio = total > 0 ? (bytes / total).clamp(0.0, 1.0).toDouble() : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: OrbitColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: OrbitSpacing.two),
            Text(
              formatBytes(bytes),
              style: orbitTabularStyle(
                theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  color: OrbitColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(OrbitRadii.full),
          child: SizedBox(
            height: 3.5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: OrbitColors.settingsDivider),
                if (ratio > 0)
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: ratio,
                    child: ColoredBox(color: OrbitColors.accent),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _folderCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final summary = data.summary;
    final folders = summary.topLevelFolders;
    final hasRoot = summary.rootBytes > 0;
    final items = <Widget>[
      for (final folder in folders)
        KeyedSubtree(
          key: ValueKey('storage-folder-${folder.id}'),
          child: _breakdownRow(
            context,
            label: folder.row.name,
            bytes: folder.bytes,
            total: summary.liveBytes,
          ),
        ),
      if (hasRoot)
        KeyedSubtree(
          key: const ValueKey('storage-folder-root'),
          child: _breakdownRow(
            context,
            label: l10n.storageVaultRoot,
            bytes: summary.rootBytes,
            total: summary.liveBytes,
          ),
        ),
    ];
    return CleanGroupCard(
      dividers: false,
      padding: const EdgeInsets.symmetric(
        horizontal: CleanMetrics.rowHorizontalPadding,
        vertical: 16,
      ),
      children: [
        if (items.isEmpty)
          Text(
            l10n.storageNoLiveFolders,
            style: theme.textTheme.bodySmall?.copyWith(
              color: OrbitColors.textSecondary,
            ),
          )
        else
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 14),
              child: items[i],
            ),
      ],
    );
  }

  Widget _largestCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final entries = data.summary.largestFiles;
    if (entries.isEmpty) {
      return CleanGroupCard(
        key: const ValueKey('storage-largest'),
        dividers: false,
        padding: const EdgeInsets.symmetric(
          horizontal: CleanMetrics.rowHorizontalPadding,
          vertical: 16,
        ),
        children: [
          Text(
            l10n.storageNoFiles,
            style: theme.textTheme.bodySmall?.copyWith(
              color: OrbitColors.textSecondary,
            ),
          ),
        ],
      );
    }
    return CleanGroupCard(
      key: const ValueKey('storage-largest'),
      dividers: false,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const CleanDivider(indent: 72),
          Padding(
            key: ValueKey('storage-largest-${entries[i].id}'),
            padding: const EdgeInsets.symmetric(
              horizontal: CleanMetrics.rowHorizontalPadding,
              vertical: 12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                FileTile(
                  nodeId: entries[i].id,
                  name: entries[i].name,
                  size: 40,
                  loadThumbnail: loadThumbnail,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entries[i].name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: OrbitColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _storageLocationFor(
                          entries[i].row.parentId,
                          data.nodesById,
                          l10n,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: OrbitColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: OrbitSpacing.three),
                Text(
                  formatBytes(entries[i].size),
                  style: orbitTabularStyle(
                    theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                      color: OrbitColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _duplicatesCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final groups = data.summary.duplicateGroups;
    if (groups.isEmpty) {
      return CleanGroupCard(
        key: const ValueKey('storage-duplicates'),
        dividers: false,
        padding: const EdgeInsets.symmetric(
          horizontal: CleanMetrics.rowHorizontalPadding,
          vertical: 16,
        ),
        children: [
          Text(
            l10n.storageNoDuplicates,
            style: theme.textTheme.bodySmall?.copyWith(
              color: OrbitColors.textSecondary,
            ),
          ),
        ],
      );
    }
    return CleanGroupCard(
      key: const ValueKey('storage-duplicates'),
      children: [
        for (final group in groups)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: CleanMetrics.rowHorizontalPadding,
              vertical: 14,
            ),
            child: _duplicateGroup(context, group, data.nodesById),
          ),
      ],
    );
  }

  Widget _duplicateGroup(
    BuildContext context,
    DuplicateGroup group,
    Map<String, OrbitNode> nodesById,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    return Column(
      key: ValueKey('storage-duplicate-${group.dedupHash}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: OrbitSpacing.two,
          runSpacing: OrbitSpacing.one,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l10n.storageCopiesEach(group.count, formatBytes(group.size)),
              style: orbitTabularStyle(
                theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: OrbitColors.textPrimary,
                ),
              ),
            ),
            Text(
              l10n.storageReclaim(formatBytes(group.wastedBytes)),
              style: orbitTabularStyle(
                theme.textTheme.bodySmall?.copyWith(
                  color: OrbitColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < group.files.length; i++)
          Padding(
            key: ValueKey('storage-duplicate-file-${group.files[i].id}'),
            padding: EdgeInsets.only(
              bottom: i == group.files.length - 1 ? 0 : 10,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                FileTile(
                  nodeId: group.files[i].id,
                  name: group.files[i].name,
                  size: 40,
                  loadThumbnail: loadThumbnail,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.files[i].name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: OrbitColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _storageLocationFor(
                          group.files[i].row.parentId,
                          nodesById,
                          l10n,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: OrbitColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: OrbitSpacing.three),
                Text(
                  formatBytes(group.files[i].size),
                  style: orbitTabularStyle(
                    theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                      color: OrbitColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
