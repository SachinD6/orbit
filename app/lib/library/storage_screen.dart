import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';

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
    return Scaffold(
      key: const ValueKey('storage-screen'),
      backgroundColor: OrbitColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.actionBack,
          icon: const OrbitIcon(OrbitGlyph.back),
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).maybePop();
          },
        ),
        title: Text(l10n.storageTitle),
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_StorageData>(
          future: _future,
          builder: (context, snapshot) {
            final Widget content;
            if (snapshot.hasError) {
              content = KeyedSubtree(
                key: const ValueKey('storage-error-view'),
                child: _errorBody(context),
              );
            } else {
              final data = snapshot.data;
              if (data == null) {
                content = const Center(
                  key: ValueKey('storage-loading-view'),
                  child: OrbitLoadingBlock(
                    key: ValueKey('storage-loading'),
                  ),
                );
              } else {
                final summary = data.summary;
                if (data.counts.files == 0 &&
                    data.counts.folders == 0 &&
                    summary.trashBytes == 0) {
                  content = OrbitEmptyState(
                    key: const ValueKey('storage-empty'),
                    glyph: OrbitGlyph.pieChart,
                    title: l10n.storageEmptyTitle,
                    body: l10n.storageEmptyBody,
                  );
                } else {
                  content = ListView(
                    key: const ValueKey('storage-content'),
                    padding: const EdgeInsets.fromLTRB(
                      OrbitSpacing.four,
                      OrbitSpacing.three,
                      OrbitSpacing.four,
                      OrbitSpacing.six,
                    ),
                    children: [
                      _overviewCard(context, data),
                      const SizedBox(height: OrbitSpacing.three),
                      _trashCard(context, summary),
                      const SizedBox(height: OrbitSpacing.three),
                      _categoryCard(context, summary),
                      const SizedBox(height: OrbitSpacing.three),
                      _folderCard(context, data),
                      const SizedBox(height: OrbitSpacing.three),
                      _largestCard(context, data),
                      const SizedBox(height: OrbitSpacing.three),
                      _duplicatesCard(context, data),
                    ],
                  );
                }
              }
            }
            return OrbitContentSwitcher(child: content);
          },
        ),
      ),
    );
  }

  Widget _errorBody(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(OrbitSpacing.six),
        child: Column(
          key: const ValueKey('storage-error'),
          mainAxisSize: MainAxisSize.min,
          children: [
            OrbitIcon(
              OrbitGlyph.alert,
              size: 44,
              color: OrbitColors.danger,
            ),
            const SizedBox(height: OrbitSpacing.three),
            Text(
              l10n.storageLoadFailed,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: OrbitSpacing.four),
            FilledButton.icon(
              key: const ValueKey('storage-retry'),
              onPressed: _reload,
              icon: const OrbitIcon(OrbitGlyph.rotate),
              label: Text(l10n.actionRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overviewCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final summary = data.summary;
    final segments = <OrbitStorageSegment>[
      OrbitStorageSegment(
        bytes: summary.categoryBytes['images'] ?? 0,
        color: filterTint(FileFilter.images),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['videos'] ?? 0,
        color: filterTint(FileFilter.videos),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['audio'] ?? 0,
        color: filterTint(FileFilter.audio),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['documents'] ?? 0,
        color: filterTint(FileFilter.documents),
      ),
      OrbitStorageSegment(
        bytes: summary.categoryBytes['other'] ?? 0,
        color: filterTint(FileFilter.other),
      ),
    ];
    return OrbitCard(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.four),
        child: Row(
          children: [
            OrbitStorageDial(
              totalBytes: summary.liveBytes,
              segments: segments,
              size: 108,
              totalKey: const ValueKey('storage-total'),
            ),
            const SizedBox(width: OrbitSpacing.four),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.storageStoredInVault,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: OrbitColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.two),
                  Text(
                    '${l10n.filesCount(data.counts.files)} · '
                    '${l10n.foldersCount(data.counts.folders)}',
                    style: orbitTabularStyle(
                      theme.textTheme.bodyMedium?.copyWith(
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
      ),
    );
  }

  Widget _trashCard(BuildContext context, StorageSummary summary) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return OrbitCard(
      key: const ValueKey('storage-trash'),
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.three),
        child: Row(
          children: [
            IconBadge(
              glyph: OrbitGlyph.trash,
              color: OrbitColors.danger,
              size: 42,
            ),
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.storageInTrash,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.storageInTrashSubtitle,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: OrbitSpacing.two),
            Text(
              formatBytes(summary.trashBytes),
              key: const ValueKey('storage-trash-size'),
              style: orbitTabularStyle(
                theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryCard(BuildContext context, StorageSummary summary) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final categories = [
      ('images', l10n.filterImages),
      ('videos', l10n.filterVideos),
      ('audio', l10n.filterAudio),
      ('documents', l10n.filterDocuments),
      ('other', l10n.filterOther),
    ];
    return OrbitCard(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.four),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.storageByCategory,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: OrbitSpacing.three),
            for (final category in categories)
              Padding(
                key: ValueKey('storage-category-${category.$1}'),
                padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
                child: _breakdownRow(
                  context,
                  label: category.$2,
                  bytes: summary.categoryBytes[category.$1] ?? 0,
                  total: summary.liveBytes,
                  color: _categoryColor(category.$1),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _categoryColor(String category) => switch (category) {
        'images' => filterTint(FileFilter.images),
        'videos' => filterTint(FileFilter.videos),
        'audio' => filterTint(FileFilter.audio),
        'documents' => filterTint(FileFilter.documents),
        _ => filterTint(FileFilter.other),
      };

  Widget _breakdownRow(
    BuildContext context, {
    required String label,
    required int bytes,
    required int total,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final ratio = total > 0 ? (bytes / total).clamp(0.0, 1.0).toDouble() : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: OrbitSpacing.two),
            Text(
              formatBytes(bytes),
              style: orbitTabularStyle(
                theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: OrbitSpacing.one),
        ClipRRect(
          borderRadius: BorderRadius.circular(OrbitRadii.full),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            backgroundColor: OrbitColors.surface,
            color: color,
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
    return OrbitCard(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.four),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.storageByFolder,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: OrbitSpacing.three),
            if (folders.isEmpty && !hasRoot)
              Text(l10n.storageNoLiveFolders, style: theme.textTheme.bodySmall),
            for (final folder in folders)
              Padding(
                key: ValueKey('storage-folder-${folder.id}'),
                padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
                child: _breakdownRow(
                  context,
                  label: folder.row.name,
                  bytes: folder.bytes,
                  total: summary.liveBytes,
                  color: OrbitColors.accent,
                ),
              ),
            if (hasRoot)
              Padding(
                key: const ValueKey('storage-folder-root'),
                padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
                child: _breakdownRow(
                  context,
                  label: l10n.storageVaultRoot,
                  bytes: summary.rootBytes,
                  total: summary.liveBytes,
                  color: OrbitColors.accentAlt,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _largestCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final entries = data.summary.largestFiles;
    return OrbitCard(
      key: const ValueKey('storage-largest'),
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.four),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.storageLargestFiles,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: OrbitSpacing.two),
            if (entries.isEmpty)
              Text(l10n.storageNoFiles, style: theme.textTheme.bodySmall)
            else
              for (final entry in entries)
                Padding(
                  key: ValueKey('storage-largest-${entry.id}'),
                  padding: const EdgeInsets.symmetric(
                    vertical: OrbitSpacing.two,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FileTile(
                        nodeId: entry.id,
                        name: entry.name,
                        size: 40,
                        loadThumbnail: loadThumbnail,
                      ),
                      const SizedBox(width: OrbitSpacing.three),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _storageLocationFor(
                                entry.row.parentId,
                                data.nodesById,
                                l10n,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: OrbitSpacing.three),
                      Text(
                        formatBytes(entry.size),
                        style: orbitTabularStyle(
                          theme.textTheme.bodySmall?.copyWith(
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
    );
  }

  Widget _duplicatesCard(BuildContext context, _StorageData data) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final groups = data.summary.duplicateGroups;
    return OrbitCard(
      key: const ValueKey('storage-duplicates'),
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.four),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.storageDuplicates,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: OrbitSpacing.two),
            if (groups.isEmpty)
              Text(l10n.storageNoDuplicates, style: theme.textTheme.bodySmall)
            else
              for (var i = 0; i < groups.length; i++) ...[
                if (i > 0) const Divider(height: OrbitSpacing.four),
                _duplicateGroup(context, groups[i], data.nodesById),
              ],
          ],
        ),
      ),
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
                  fontWeight: FontWeight.w600,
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
        const SizedBox(height: OrbitSpacing.two),
        for (final file in group.files)
          Padding(
            key: ValueKey('storage-duplicate-file-${file.id}'),
            padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FileTile(
                  nodeId: file.id,
                  name: file.name,
                  size: 40,
                  loadThumbnail: loadThumbnail,
                ),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        file.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _storageLocationFor(file.row.parentId, nodesById, l10n),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: OrbitSpacing.three),
                Text(
                  formatBytes(file.size),
                  style: orbitTabularStyle(
                    theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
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
