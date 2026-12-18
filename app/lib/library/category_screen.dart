import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/liquid_glass.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';

final _categoryFilesProvider =
    StreamProvider.autoDispose.family<List<CategoryFileEntry>, FileFilter>(
  (ref, filter) => ref.watch(databaseProvider).watchCategoryFiles(filter),
);

class CategoryDateGroup {
  CategoryDateGroup(this.label, this.entries);

  final String label;
  final List<CategoryFileEntry> entries;
}

String categoryDateHeading(
  int millis, {
  DateTime? now,
  AppLocalizations? l10n,
}) {
  final strings = l10n ?? fallbackLocalizations();
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(date.year, date.month, date.day);
  final days = today.difference(day).inDays;
  if (days <= 0) return strings.categoryToday;
  if (days == 1) return strings.categoryYesterday;
  return '${monthShort(strings, date.month)} ${date.day}, ${date.year}';
}

List<CategoryDateGroup> groupCategoryEntriesByDate(
  List<CategoryFileEntry> entries, {
  DateTime? now,
  AppLocalizations? l10n,
}) {
  final groups = <CategoryDateGroup>[];
  String? label;
  for (final entry in entries) {
    final next = categoryDateHeading(
      entry.row.updatedPhysical,
      now: now,
      l10n: l10n,
    );
    if (next != label) {
      label = next;
      groups.add(CategoryDateGroup(next, [entry]));
    } else {
      groups.last.entries.add(entry);
    }
  }
  return groups;
}

/// Dedicated page for one file category across the whole vault, newest first.
class CategoryScreen extends ConsumerStatefulWidget {
  const CategoryScreen({super.key, required this.filter});

  final FileFilter filter;

  @override
  ConsumerState<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends ConsumerState<CategoryScreen> {
  late var _grid = widget.filter == FileFilter.images;

  bool get _supportsGrid => widget.filter == FileFilter.images;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final files = ref.watch(_categoryFilesProvider(widget.filter));
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final entries = files.hasError ? null : files.valueOrNull;
    String? countLabel;
    if (entries != null) {
      final filesLabel = l10n.filesCount(entries.length);
      final totalSize = _totalSize(entries);
      countLabel = totalSize == null
          ? filesLabel
          : '$filesLabel · ${formatBytes(totalSize)}';
    }
    final scale =
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 3.0).toDouble();
    final toolbarHeight = 70 + (scale - 1) * 34;
    return OrbitBackdrop(
      child: Scaffold(
        key: const ValueKey('category-page'),
        backgroundColor: Colors.transparent,
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                toolbarHeight: toolbarHeight,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                flexibleSpace: GlassSurface(
                  borderRadius: BorderRadius.zero,
                  blur: 16,
                  tint: OrbitColors.glassTint,
                  opacity: OrbitColors.isDark ? 0.80 : 0.82,
                  border: Border(
                    bottom: BorderSide(
                      color: OrbitColors.hairline.withOpacity(0.7),
                    ),
                  ),
                  child: const SizedBox.expand(),
                ),
                leading: IconButton(
                  tooltip: l10n.actionBack,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: OrbitColors.textPrimary,
                  ),
                ),
                titleSpacing: 0,
                title: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        localizedFilterLabel(widget.filter, l10n),
                        key: const ValueKey('category-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          height: 1.15,
                          color: OrbitColors.textPrimary,
                        ),
                      ),
                    ),
                    if (countLabel != null)
                      Text(
                        countLabel,
                        key: const ValueKey('category-count'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: OrbitColors.textSecondary,
                            ),
                      ),
                  ],
                ),
                actions: [
                  if (_supportsGrid && entries != null && entries.isNotEmpty)
                    _viewToggle(),
                  const SizedBox(width: OrbitSpacing.two),
                ],
              ),
              ..._body(context, files, entries, loadThumbnail),
              const SliverToBoxAdapter(
                  child: SizedBox(height: OrbitSpacing.six)),
            ],
          ),
        ),
      ),
    );
  }

  int? _totalSize(List<CategoryFileEntry> entries) {
    var total = 0;
    var hasSize = false;
    for (final entry in entries) {
      final size = entry.size;
      if (size != null) {
        total += size;
        hasSize = true;
      }
    }
    return hasSize ? total : null;
  }

  Widget _viewToggle() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        shape: BoxShape.circle,
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: IconButton(
        key: const ValueKey('category-view-toggle'),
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

  List<Widget> _body(
    BuildContext context,
    AsyncValue<List<CategoryFileEntry>> files,
    List<CategoryFileEntry>? entries,
    ThumbnailLoader loadThumbnail,
  ) {
    final l10n = context.l10n;
    if (files.hasError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: OrbitEmptyState(
            icon: Icons.error_outline_rounded,
            title: l10n.categoryLoadFailedTitle,
            body: l10n.categoryLoadFailedBody,
            primaryLabel: l10n.actionTryAgain,
            onPrimary: () =>
                ref.invalidate(_categoryFilesProvider(widget.filter)),
            secondaryLabel: l10n.categoryBackToLibrary,
            onSecondary: () => Navigator.of(context).maybePop(),
          ),
        ),
      ];
    }
    if (entries == null) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: OrbitSpacing.six),
            child: Center(
              child: SizedBox(
                key: ValueKey('category-loading'),
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        ),
      ];
    }
    if (entries.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: OrbitEmptyState(
            key: const ValueKey('category-empty'),
            icon: filterIcon(widget.filter),
            title: _emptyTitle(l10n),
            body: l10n.categoryEmptyBody,
            primaryLabel: l10n.categoryBackToLibrary,
            onPrimary: () => Navigator.of(context).maybePop(),
          ),
        ),
      ];
    }
    return switch (widget.filter) {
      FileFilter.images => _imageSlivers(context, entries, loadThumbnail),
      FileFilter.videos => _videoSlivers(context, entries),
      FileFilter.audio => _listSlivers(
          context,
          entries,
          loadThumbnail,
          playGlyph: true,
        ),
      FileFilter.documents ||
      FileFilter.other ||
      FileFilter.all =>
        _listSlivers(context, entries, loadThumbnail),
    };
  }

  String _emptyTitle(AppLocalizations l10n) => switch (widget.filter) {
        FileFilter.images => l10n.categoryEmptyImages,
        FileFilter.videos => l10n.categoryEmptyVideos,
        FileFilter.audio => l10n.categoryEmptyAudio,
        FileFilter.documents => l10n.categoryEmptyDocuments,
        FileFilter.other => l10n.categoryEmptyOther,
        FileFilter.all => l10n.categoryEmptyAll,
      };

  Widget _sectionHeader(BuildContext context, String label) {
    return SliverToBoxAdapter(
      child: Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.two,
          ),
          child: Text(
            label,
            key: ValueKey('category-date-$label'),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: OrbitColors.textSecondary,
                ),
          ),
        ),
      ),
    );
  }

  List<Widget> _imageSlivers(
    BuildContext context,
    List<CategoryFileEntry> entries,
    ThumbnailLoader loadThumbnail,
  ) {
    if (!_grid) {
      return _listSlivers(
        context,
        entries,
        loadThumbnail,
        thumbnails: true,
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900
        ? 6
        : width >= 720
            ? 5
            : width >= 520
                ? 4
                : 3;
    const outer = OrbitSpacing.three;
    const gap = 3.0;
    final cell =
        ((width - outer * 2 - gap * (columns - 1)) / columns).floorToDouble();
    return [
      for (final group in groupCategoryEntriesByDate(
        entries,
        l10n: context.l10n,
      )) ...[
        _sectionHeader(context, group.label),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            outer,
            0,
            outer,
            OrbitSpacing.three,
          ),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              childAspectRatio: 1,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final entry = group.entries[index];
                return _PhotoTile(
                  key: ValueKey('category-item-${entry.row.id}'),
                  entry: entry,
                  size: cell,
                  loadThumbnail: loadThumbnail,
                  onTap: () => _openEntry(entries, entry),
                );
              },
              childCount: group.entries.length,
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _videoSlivers(
    BuildContext context,
    List<CategoryFileEntry> entries,
  ) {
    return [
      for (final group in groupCategoryEntriesByDate(
        entries,
        l10n: context.l10n,
      )) ...[
        _sectionHeader(context, group.label),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) =>
                  _videoRow(context, entries, group.entries[index]),
              childCount: group.entries.length,
            ),
          ),
        ),
      ],
    ];
  }

  Widget _videoRow(
    BuildContext context,
    List<CategoryFileEntry> entries,
    CategoryFileEntry entry,
  ) {
    final row = entry.row;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
      child: Material(
        key: ValueKey('category-item-${row.id}'),
        color: OrbitColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openEntry(entries, entry),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: OrbitColors.hairline),
            ),
            padding: const EdgeInsets.all(OrbitSpacing.three),
            child: Row(
              children: [
                const _VideoTile(),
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
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _meta(entry),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 13.5,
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
  }

  List<Widget> _listSlivers(
    BuildContext context,
    List<CategoryFileEntry> entries,
    ThumbnailLoader loadThumbnail, {
    bool thumbnails = false,
    bool playGlyph = false,
  }) {
    return [
      for (final group in groupCategoryEntriesByDate(
        entries,
        l10n: context.l10n,
      )) ...[
        _sectionHeader(context, group.label),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _listRow(
                context,
                entries,
                group.entries[index],
                loadThumbnail,
                showThumbnail: thumbnails,
                playGlyph: playGlyph,
              ),
              childCount: group.entries.length,
            ),
          ),
        ),
      ],
    ];
  }

  Widget _listRow(
    BuildContext context,
    List<CategoryFileEntry> entries,
    CategoryFileEntry entry,
    ThumbnailLoader loadThumbnail, {
    required bool showThumbnail,
    required bool playGlyph,
  }) {
    final row = entry.row;
    final radius = BorderRadius.circular(16);
    return Padding(
      key: ValueKey('category-item-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.three,
        0,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openEntry(entries, entry),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.two + 2,
              ),
              child: Row(
                children: [
                  if (showThumbnail)
                    ThumbnailImage(
                      nodeId: row.id,
                      name: row.name,
                      size: 52,
                      loadThumbnail: loadThumbnail,
                    )
                  else
                    TypeTile(name: row.name, size: 52),
                  const SizedBox(width: OrbitSpacing.three + 2),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _meta(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 13.5,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  if (playGlyph) ...[
                    const SizedBox(width: OrbitSpacing.two),
                    ExcludeSemantics(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: OrbitColors.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 20,
                          color: OrbitColors.accent,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _meta(CategoryFileEntry entry) {
    final date = relativeDate(
      entry.row.updatedPhysical,
      l10n: context.l10n,
    );
    final size = entry.size;
    return size == null ? date : '${formatBytes(size)} · $date';
  }

  void _openEntry(List<CategoryFileEntry> entries, CategoryFileEntry entry) {
    final row = entry.row;
    HapticFeedback.selectionClick();
    List<GalleryEntry>? gallery;
    var initialIndex = 0;
    if (widget.filter == FileFilter.images) {
      final images = [
        for (final entry in entries)
          if (isThumbnailImageName(entry.row.name))
            GalleryEntry(nodeId: entry.row.id, name: entry.row.name),
      ];
      final tapped = images.indexWhere((entry) => entry.nodeId == row.id);
      if (tapped >= 0) {
        gallery = images;
        initialIndex = tapped;
      }
    }
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: gallery,
          initialIndex: initialIndex,
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    super.key,
    required this.entry,
    required this.size,
    required this.loadThumbnail,
    required this.onTap,
  });

  final CategoryFileEntry entry;
  final double size;
  final ThumbnailLoader loadThumbnail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10);
    return OrbitPressable(
      borderRadius: radius,
      scale: 0.94,
      haptic: false,
      semanticLabel: entry.row.name,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: size,
          height: size,
          child: ExcludeSemantics(
            child: ThumbnailImage(
              nodeId: entry.row.id,
              name: entry.row.name,
              size: size,
              loadThumbnail: loadThumbnail,
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 120,
        height: 76,
        decoration: BoxDecoration(
          color: const Color(0xFF17191D),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: OrbitColors.hairline.withOpacity(0.6)),
        ),
        alignment: Alignment.center,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.45),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.play_arrow_rounded,
            color: Colors.white,
            size: 24,
          ),
        ),
      ),
    );
  }
}
