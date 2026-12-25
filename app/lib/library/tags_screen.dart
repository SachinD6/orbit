import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ocr/tagging.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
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
  final Set<String> _busy = <String>{};
  final Set<String> _confirming = <String>{};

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

  Future<void> _renameTag(TagCount tag) async {
    if (_busy.contains(tag.tag) || _confirming.contains('rename:${tag.tag}')) {
      return;
    }
    final l10n = context.l10n;
    final oldTag = tag.tag;
    var edited = oldTag;
    _confirming.add('rename:$oldTag');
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
    _confirming.remove('rename:$oldTag');
    if (renamed == null || !mounted) return;
    final normalized = normalizeTag(renamed);
    if (normalized.isEmpty) {
      OrbitToast.show(context, l10n.tagsNameEmpty);
      return;
    }
    setState(() => _busy.add(oldTag));
    try {
      final changed =
          await ref.read(databaseProvider).renameTag(oldTag, normalized);
      if (!mounted) return;
      OrbitToast.show(
        context,
        changed > 0 ? l10n.tagsRenamed : l10n.tagsNothingToRename,
      );
      _reloadTags();
    } on ArgumentError {
      if (mounted) OrbitToast.show(context, l10n.tagsNameEmpty);
    } on Object {
      if (mounted) OrbitToast.show(context, l10n.tagsRenameFailed);
    } finally {
      if (mounted) setState(() => _busy.remove(oldTag));
    }
  }

  Future<void> _deleteTag(TagCount tag) async {
    if (_busy.contains(tag.tag) || _confirming.contains('delete:${tag.tag}')) {
      return;
    }
    final l10n = context.l10n;
    _confirming.add('delete:${tag.tag}');
    final confirmed = await OrbitConfirmDialog.show(
      context,
      key: const ValueKey('tag-delete-dialog'),
      confirmKey: const ValueKey('tag-delete-confirm'),
      cancelKey: const ValueKey('tag-delete-cancel'),
      title: l10n.tagsDeleteConfirmTitle,
      body: l10n.tagsDeleteConfirmBody(l10n.filesCount(tag.count)),
      confirmLabel: l10n.actionDelete,
      destructive: true,
    );
    _confirming.remove('delete:${tag.tag}');
    if (!confirmed || !mounted) return;
    setState(() => _busy.add(tag.tag));
    try {
      await ref.read(databaseProvider).deleteTag(tag.tag);
      if (!mounted) return;
      OrbitToast.show(context, l10n.tagsDeleted);
      _reloadTags();
    } on Object {
      if (mounted) OrbitToast.show(context, l10n.tagsDeleteFailed);
    } finally {
      if (mounted) setState(() => _busy.remove(tag.tag));
    }
  }

  Future<List<_TaggedFile>> _loadTagFiles(
    String rawTag,
    AppLocalizations l10n,
  ) async {
    final db = ref.read(databaseProvider);
    final rows = await db.liveNodesByTag(rawTag);
    final byId = await db.ancestorNodesFor(rows.map((row) => row.parentId));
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
                  style: orbitTabularStyle(
                    Theme.of(sheetContext).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: OrbitSpacing.three),
                Flexible(
                  child: FutureBuilder<List<_TaggedFile>>(
                    future: future,
                    builder: (context, snapshot) {
                      final Widget sheetBody;
                      if (snapshot.hasError) {
                        sheetBody = Padding(
                          key: const ValueKey('tag-files-error'),
                          padding: const EdgeInsets.all(OrbitSpacing.four),
                          child: Text(l10n.tagsFilesLoadFailed),
                        );
                      } else if (!snapshot.hasData) {
                        sheetBody = const Center(
                          key: ValueKey('tag-files-loading'),
                          child: OrbitLoadingBlock(),
                        );
                      } else {
                        final files = snapshot.data!;
                        if (files.isEmpty) {
                          sheetBody = Padding(
                            key: const ValueKey('tag-files-empty'),
                            padding: const EdgeInsets.all(OrbitSpacing.four),
                            child: Text(l10n.tagsFilesEmpty),
                          );
                        } else {
                          final images = <GalleryEntry>[
                            for (final file in files)
                              if (file.row.kind == NodeKind.fileNode.index &&
                                  matchesFileFilter(
                                    file.row.name,
                                    FileFilter.images,
                                  ))
                                GalleryEntry(
                                  nodeId: file.row.id,
                                  name: file.row.name,
                                ),
                          ];
                          sheetBody = ListView.builder(
                            key: const ValueKey('tag-files-content'),
                            shrinkWrap: true,
                            itemCount: files.length,
                            itemBuilder: (context, index) {
                              final file = files[index];
                              final row = file.row;
                              final folder = row.kind == NodeKind.folder.index;
                              final imageIndex = images.indexWhere(
                                (entry) => entry.nodeId == row.id,
                              );
                              return Padding(
                                key: ValueKey('tag-file-${row.id}'),
                                padding: const EdgeInsets.only(
                                  bottom: OrbitSpacing.two,
                                ),
                                child: InkWell(
                                  borderRadius:
                                      BorderRadius.circular(OrbitRadii.medium),
                                  onTap: () {
                                    if (folder) {
                                      Navigator.of(sheetContext).pop();
                                      return;
                                    }
                                    Navigator.of(sheetContext).push(
                                      OrbitPageRoute<void>(
                                        fadeThrough: true,
                                        builder: (context) => ViewerScreen(
                                          nodeId: row.id,
                                          name: row.name,
                                          gallery:
                                              imageIndex >= 0 ? images : null,
                                          initialIndex:
                                              imageIndex >= 0 ? imageIndex : 0,
                                          heroTag: imageIndex >= 0
                                              ? 'tag-${row.id}'
                                              : null,
                                        ),
                                      ),
                                    );
                                  },
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(minHeight: 60),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: OrbitSpacing.one,
                                        vertical: OrbitSpacing.two - 2,
                                      ),
                                      child: Row(
                                        children: [
                                          if (folder)
                                            TypeTile(
                                              name: row.name,
                                              folder: true,
                                              size: 44,
                                            )
                                          else
                                            FileTile(
                                              nodeId: row.id,
                                              name: row.name,
                                              size: 44,
                                              loadThumbnail: loadThumbnail,
                                              heroTag: imageIndex >= 0
                                                  ? 'tag-${row.id}'
                                                  : null,
                                            ),
                                          const SizedBox(
                                              width: OrbitSpacing.three),
                                          Expanded(
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  row.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(sheetContext)
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  file.location,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(sheetContext)
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color: OrbitColors
                                                            .textSecondary,
                                                      ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  folder
                                                      ? l10n.commonFolder
                                                      : (file.size == null
                                                          ? '—'
                                                          : formatBytes(
                                                              file.size!)),
                                                  style: orbitTabularStyle(
                                                    Theme.of(sheetContext)
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        }
                      }
                      return OrbitContentSwitcher(child: sheetBody);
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
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.actionBack,
          icon: const OrbitIcon(OrbitGlyph.back),
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).maybePop();
          },
        ),
        title: Text(l10n.ocrTagsLabel),
      ),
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
                  prefixIcon: const OrbitIcon(OrbitGlyph.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('tags-search-clear'),
                          tooltip: l10n.searchClearTooltip,
                          onPressed: _clearSearch,
                          icon: const OrbitIcon(OrbitGlyph.close),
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
                              icon: const OrbitIcon(OrbitGlyph.rotate),
                              label: Text(l10n.actionRetry),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final tags = snapshot.data;
                  final Widget body;
                  if (tags == null) {
                    body = const Center(
                      key: ValueKey('tags-loading'),
                      child: OrbitLoadingBlock(),
                    );
                  } else if (tags.isEmpty) {
                    body = OrbitEmptyState(
                      key: const ValueKey('tags-empty'),
                      glyph: OrbitGlyph.tag,
                      title: l10n.tagsEmptyTitle,
                      body: l10n.tagsEmptyBody,
                    );
                  } else {
                    final filtered = [
                      for (final tag in tags)
                        if (_query.isEmpty || tag.tag.contains(_query)) tag,
                    ];
                    if (filtered.isEmpty) {
                      body = OrbitEmptyState(
                        key: const ValueKey('tags-no-matches'),
                        glyph: OrbitGlyph.searchOff,
                        title: l10n.tagsNoMatchesTitle,
                        body: l10n.tagsNoMatchesBody,
                      );
                    } else {
                      body = ListView.builder(
                        key: const ValueKey('tags-content'),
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
                    }
                  }
                  return OrbitContentSwitcher(child: body);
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
    final busy = _busy.contains(tag.tag);
    return OrbitCard(
      child: OrbitPressable(
        key: ValueKey('tag-row-${tag.tag}'),
        borderRadius: BorderRadius.circular(OrbitRadii.large),
        includeSemantics: false,
        scale: 1,
        onTap: () => _openTag(tag),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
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
                  glyph: OrbitGlyph.tag,
                  color: OrbitColors.accent,
                  size: 40,
                ),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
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
                        style: orbitTabularStyle(theme.textTheme.bodySmall),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('tag-rename-${tag.tag}'),
                  tooltip: l10n.tagsRenameTitle,
                  onPressed: busy ? null : () => _renameTag(tag),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const OrbitIcon(OrbitGlyph.edit, size: 20),
                ),
                IconButton(
                  key: ValueKey('tag-delete-${tag.tag}'),
                  tooltip: l10n.tagsDeleteTooltip,
                  onPressed: busy ? null : () => _deleteTag(tag),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : OrbitIcon(
                          OrbitGlyph.trash,
                          size: 20,
                          color: OrbitColors.danger,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
