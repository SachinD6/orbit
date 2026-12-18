import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ocr/tagging.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';

class TagsScreen extends ConsumerStatefulWidget {
  const TagsScreen({super.key});

  @override
  ConsumerState<TagsScreen> createState() => _TagsScreenState();
}

class _TaggedFile {
  const _TaggedFile({
    required this.row,
    required this.location,
    this.size,
  });

  final NodeRow row;
  final String location;
  final int? size;
}

class _TagsScreenState extends ConsumerState<TagsScreen> {
  final _searchController = TextEditingController();
  late Stream<List<TagCount>> _tagsStream;
  var _query = '';

  @override
  void initState() {
    super.initState();
    _tagsStream = ref.read(databaseProvider).watchAllTags();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reloadTags() {
    setState(() {
      _tagsStream = ref.read(databaseProvider).watchAllTags();
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  String _locationFor(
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

  Future<void> _renameTag(TagCount tag) async {
    final l10n = context.l10n;
    final oldTag = tag.tag;
    var edited = oldTag;
    final renamed = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.tagsRenameTitle),
        content: TextFormField(
          key: const ValueKey('tag-rename-field'),
          initialValue: oldTag,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: l10n.tagsTagNameLabel),
          onChanged: (value) => edited = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('tag-rename-save'),
            onPressed: () => Navigator.of(dialogContext).pop(edited),
            child: Text(l10n.actionRename),
          ),
        ],
      ),
    );
    if (renamed == null || !mounted) return;
    final normalized = normalizeTag(renamed);
    if (normalized.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.tagsNameEmpty)),
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final changed =
          await ref.read(databaseProvider).renameTag(oldTag, normalized);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            changed > 0 ? l10n.tagsRenamed : l10n.tagsNothingToRename,
          ),
        ),
      );
      if (mounted) _reloadTags();
    } on ArgumentError {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.tagsNameEmpty)),
      );
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.tagsRenameFailed)),
      );
    }
  }

  Future<void> _deleteTag(TagCount tag) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.tagsDeleteConfirmTitle),
        content: Text(
          l10n.tagsDeleteConfirmBody(l10n.filesCount(tag.count)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('tag-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(databaseProvider).deleteTag(tag.tag);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.tagsDeleted)),
      );
      if (mounted) _reloadTags();
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.tagsDeleteFailed)),
      );
    }
  }

  Future<List<_TaggedFile>> _loadTagFiles(
    String rawTag,
    AppLocalizations l10n,
  ) async {
    final db = ref.read(databaseProvider);
    final tag = normalizeTag(rawTag);
    final nodes = await db.allNodes();
    final byId = {for (final node in nodes) node.id: node};
    final liveIds = [
      for (final node in nodes)
        if (!node.isDeleted) node.id,
    ];
    final matched = <String>{};
    for (var i = 0; i < liveIds.length; i += 400) {
      final end = i + 400 > liveIds.length ? liveIds.length : i + 400;
      final tagRows = await db.tagsForNodes(liveIds.sublist(i, end));
      for (final row in tagRows) {
        if (row.tag == tag) matched.add(row.nodeId);
      }
    }
    final rows = <NodeRow>[];
    for (final id in matched) {
      final row = await db.nodeById(id);
      if (row != null && row.deletedPhysical == null) rows.add(row);
    }
    rows.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    final fileIds = [
      for (final row in rows)
        if (row.kind == NodeKind.fileNode.index) row.id,
    ];
    final sizes = fileIds.isEmpty
        ? const <String, int>{}
        : await db.watchLatestSizesOf(fileIds).first;
    return [
      for (final row in rows)
        _TaggedFile(
          row: row,
          location: _locationFor(row.parentId, byId, l10n),
          size: sizes[row.id],
        ),
    ];
  }

  void _openTag(TagCount tag) {
    final l10n = context.l10n;
    final future = _loadTagFiles(tag.tag, l10n);
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: OrbitColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.four,
            ),
            child: Column(
              key: const ValueKey('tag-files-sheet'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.tagsFilesSheetTitle(tag.tag),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: OrbitSpacing.one),
                Text(
                  l10n.filesCount(tag.count),
                  style: Theme.of(sheetContext).textTheme.bodySmall,
                ),
                const SizedBox(height: OrbitSpacing.three),
                Flexible(
                  child: FutureBuilder<List<_TaggedFile>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(OrbitSpacing.four),
                          child: Text(l10n.tagsFilesLoadFailed),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(OrbitSpacing.four),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      final files = snapshot.data!;
                      if (files.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.all(OrbitSpacing.four),
                          child: Text(l10n.tagsFilesEmpty),
                        );
                      }
                      final images = <GalleryEntry>[
                        for (final file in files)
                          if (file.row.kind == NodeKind.fileNode.index &&
                              isThumbnailImageName(file.row.name))
                            GalleryEntry(
                              nodeId: file.row.id,
                              name: file.row.name,
                            ),
                      ];
                      return ListView.builder(
                        shrinkWrap: true,
                        itemCount: files.length,
                        itemBuilder: (context, index) {
                          final file = files[index];
                          final row = file.row;
                          final folder = row.kind == NodeKind.folder.index;
                          final isImage =
                              !folder && isThumbnailImageName(row.name);
                          final imageIndex = images.indexWhere(
                            (entry) => entry.nodeId == row.id,
                          );
                          return Padding(
                            key: ValueKey('tag-file-${row.id}'),
                            padding: const EdgeInsets.only(
                              bottom: OrbitSpacing.two,
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                if (folder) {
                                  Navigator.of(sheetContext).pop();
                                  return;
                                }
                                Navigator.of(sheetContext).push(
                                  OrbitPageRoute<void>(
                                    builder: (context) => ViewerScreen(
                                      nodeId: row.id,
                                      name: row.name,
                                      gallery: imageIndex >= 0 ? images : null,
                                      initialIndex:
                                          imageIndex >= 0 ? imageIndex : 0,
                                    ),
                                  ),
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: OrbitSpacing.one,
                                ),
                                child: Row(
                                  children: [
                                    if (isImage)
                                      ThumbnailImage(
                                        nodeId: row.id,
                                        name: row.name,
                                        size: 44,
                                        loadThumbnail: loadThumbnail,
                                      )
                                    else
                                      TypeTile(
                                        name: row.name,
                                        folder: folder,
                                        size: 44,
                                      ),
                                    const SizedBox(width: OrbitSpacing.three),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            row.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(sheetContext)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            file.location,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(sheetContext)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color:
                                                      OrbitColors.textSecondary,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            folder
                                                ? l10n.commonFolder
                                                : (file.size == null
                                                    ? '—'
                                                    : formatBytes(file.size!)),
                                            style: Theme.of(sheetContext)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Scaffold(
      key: const ValueKey('tags-screen'),
      backgroundColor: OrbitColors.background,
      appBar: AppBar(title: Text(l10n.ocrTagsLabel)),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.four,
                OrbitSpacing.two,
                OrbitSpacing.four,
                OrbitSpacing.two,
              ),
              child: TextField(
                key: const ValueKey('tags-search-field'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l10n.tagsSearchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('tags-search-clear'),
                          tooltip: l10n.searchClearTooltip,
                          onPressed: _clearSearch,
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<TagCount>>(
                stream: _tagsStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(OrbitSpacing.six),
                        child: Column(
                          key: const ValueKey('tags-error'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.tagsLoadFailed,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: OrbitSpacing.four),
                            FilledButton.icon(
                              key: const ValueKey('tags-retry'),
                              onPressed: _reloadTags,
                              icon: const Icon(Icons.refresh_rounded),
                              label: Text(l10n.actionRetry),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final tags = snapshot.data;
                  if (tags == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (tags.isEmpty) {
                    return OrbitEmptyState(
                      key: const ValueKey('tags-empty'),
                      icon: Icons.label_outline_rounded,
                      title: l10n.tagsEmptyTitle,
                      body: l10n.tagsEmptyBody,
                    );
                  }
                  final filtered = [
                    for (final tag in tags)
                      if (_query.isEmpty || tag.tag.contains(_query)) tag,
                  ];
                  if (filtered.isEmpty) {
                    return OrbitEmptyState(
                      key: const ValueKey('tags-no-matches'),
                      icon: Icons.search_off_rounded,
                      title: l10n.tagsNoMatchesTitle,
                      body: l10n.tagsNoMatchesBody,
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      OrbitSpacing.four,
                      OrbitSpacing.one,
                      OrbitSpacing.four,
                      OrbitSpacing.six,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final tag = filtered[index];
                      return Padding(
                        padding: const EdgeInsets.only(
                          bottom: OrbitSpacing.two,
                        ),
                        child: _tagRow(context, tag),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tagRow(BuildContext context, TagCount tag) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return OrbitCard(
      child: InkWell(
        key: ValueKey('tag-row-${tag.tag}'),
        onTap: () => _openTag(tag),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.three,
            OrbitSpacing.two,
            OrbitSpacing.one,
            OrbitSpacing.two,
          ),
          child: Row(
            children: [
              IconBadge(
                icon: Icons.label_outline_rounded,
                color: OrbitColors.accent,
                size: 40,
              ),
              const SizedBox(width: OrbitSpacing.three),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tag.tag,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.filesCount(tag.count),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('tag-rename-${tag.tag}'),
                tooltip: l10n.tagsRenameTitle,
                onPressed: () => _renameTag(tag),
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                key: ValueKey('tag-delete-${tag.tag}'),
                tooltip: l10n.tagsDeleteTooltip,
                onPressed: () => _deleteTag(tag),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: OrbitColors.danger,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
