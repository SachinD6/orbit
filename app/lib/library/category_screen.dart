import 'dart:async';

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
import 'library_file_actions.dart';
import 'library_view_store.dart';
import 'move_copy_picker.dart';
import 'selection_bar.dart';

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
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late var _grid = widget.filter == FileFilter.images;
  StreamSubscription<Set<String>>? _hiddenSub;
  StreamSubscription<Set<String>>? _favoriteSub;
  Set<String> _hiddenIds = const {};
  Set<String> _favoriteIds = const {};
  final Set<String> _selected = {};
  var _selecting = false;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  bool get _supportsGrid => widget.filter == FileFilter.images;

  @override
  void initState() {
    super.initState();
    final db = ref.read(databaseProvider);
    _hiddenSub = db.watchHiddenIds().listen((ids) {
      if (!mounted) return;
      setState(() {
        _hiddenIds = ids;
        _selected.removeWhere(ids.contains);
      });
    });
    _favoriteSub = db.watchFavoriteIds().listen((ids) {
      if (mounted) setState(() => _favoriteIds = ids);
    });
  }

  @override
  void dispose() {
    _hiddenSub?.cancel();
    _favoriteSub?.cancel();
    super.dispose();
  }

  void _enterSelection(NodeRow row) {
    HapticFeedback.mediumImpact();
    setState(() {
      _selecting = true;
      _selected.add(row.id);
    });
  }

  void _endSelection() {
    if (!mounted) return;
    if (_selecting || _selected.isNotEmpty) {
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    }
  }

  void _toggleSelected(NodeRow row) {
    setState(() {
      if (!_selected.add(row.id)) _selected.remove(row.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final files = ref.watch(_categoryFilesProvider(widget.filter));
    final settings = ref.watch(libraryViewProvider);
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final rawEntries = files.hasError ? null : files.valueOrNull;
    final entries = rawEntries == null
        ? null
        : sortCategoryEntries(
            [
              for (final entry in rawEntries)
                if (!_hiddenIds.contains(entry.row.id)) entry,
            ],
            settings,
          );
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
    final visible = entries ?? const <CategoryFileEntry>[];
    final allSelected = visible.isNotEmpty &&
        visible.every((entry) => _selected.contains(entry.row.id));
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_selecting) return;
        _endSelection();
      },
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: OrbitBackdrop(
          child: Scaffold(
            key: const ValueKey('category-page'),
            backgroundColor: Colors.transparent,
            bottomNavigationBar: _selecting
                ? FileSelectionBar(actions: _selectionActions(context))
                : null,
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
                    leading: _selecting
                        ? IconButton(
                            key: const ValueKey('selection-close'),
                            tooltip: l10n.actionCloseSelection,
                            onPressed: _endSelection,
                            icon: const Icon(Icons.close_rounded),
                          )
                        : IconButton(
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
                            _selecting
                                ? l10n.selectionCount(_selected.length)
                                : localizedFilterLabel(widget.filter, l10n),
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
                        if (countLabel != null && !_selecting)
                          Text(
                            countLabel,
                            key: const ValueKey('category-count'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: OrbitColors.textSecondary,
                                    ),
                          ),
                      ],
                    ),
                    actions: [
                      if (_selecting) ...[
                        TextButton(
                          key: const ValueKey('selection-select-all'),
                          onPressed: _toggleSelectAll,
                          child: Text(
                            allSelected
                                ? l10n.actionClearAll
                                : l10n.actionSelectAll,
                            style: TextStyle(
                              color: OrbitColors.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: OrbitSpacing.two),
                      ] else ...[
                        if (_supportsGrid &&
                            entries != null &&
                            entries.isNotEmpty)
                          _viewToggle(),
                        const SizedBox(width: OrbitSpacing.two),
                      ],
                    ],
                  ),
                  ..._body(
                    context,
                    files,
                    entries,
                    loadThumbnail,
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: OrbitSpacing.six),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _toggleSelectAll() {
    final files = ref.read(_categoryFilesProvider(widget.filter)).valueOrNull;
    if (files == null) return;
    final settings = ref.read(libraryViewProvider);
    final visible = sortCategoryEntries(
      [
        for (final entry in files)
          if (!_hiddenIds.contains(entry.row.id)) entry,
      ],
      settings,
    );
    final allSelected = visible.isNotEmpty &&
        visible.every((entry) => _selected.contains(entry.row.id));
    setState(() {
      if (allSelected) {
        _selected.clear();
      } else {
        _selected.addAll([for (final entry in visible) entry.row.id]);
      }
    });
  }

  List<CategoryFileEntry> _selectedEntries() {
    final files = ref.read(_categoryFilesProvider(widget.filter)).valueOrNull;
    if (files == null) return const [];
    return [
      for (final entry in files)
        if (_selected.contains(entry.row.id) &&
            !_hiddenIds.contains(entry.row.id))
          entry,
    ];
  }

  List<SelectionAction> _selectionActions(BuildContext context) {
    final l10n = context.l10n;
    final entries = _selectedEntries();
    final rows = [for (final entry in entries) entry.row];
    final allFavorite =
        rows.isNotEmpty && rows.every((row) => _favoriteIds.contains(row.id));
    return [
      SelectionAction(
        key: const ValueKey('selection-move'),
        icon: Icons.drive_file_move_outlined,
        label: l10n.actionMove,
        onTap: () => _moveSelection(entries, moving: true),
      ),
      SelectionAction(
        key: const ValueKey('selection-copy'),
        icon: Icons.copy_outlined,
        label: l10n.actionCopy,
        onTap: () => _moveSelection(entries, moving: false),
      ),
      SelectionAction(
        key: const ValueKey('selection-rename'),
        icon: Icons.edit_outlined,
        label: l10n.actionRename,
        onTap: () => _renameSelection(entries),
      ),
      SelectionAction(
        key: const ValueKey('selection-share'),
        icon: Icons.ios_share_rounded,
        label: l10n.actionShare,
        onTap: () => _shareSelection(entries),
      ),
      SelectionAction(
        key: const ValueKey('selection-favorite'),
        icon: allFavorite ? Icons.star_rounded : Icons.star_border_rounded,
        label: l10n.actionFavorite,
        onTap: () => _favoriteSelection(rows, allFavorite),
      ),
      SelectionAction(
        key: const ValueKey('selection-hide'),
        icon: Icons.visibility_off_outlined,
        label: l10n.actionHide,
        onTap: () => _hideSelection(rows),
      ),
      SelectionAction(
        key: const ValueKey('selection-compress'),
        icon: Icons.archive_outlined,
        label: l10n.actionCompress,
        onTap: () => _compressSelection(rows),
      ),
      SelectionAction(
        key: const ValueKey('selection-delete'),
        icon: Icons.delete_outline,
        label: l10n.actionDelete,
        danger: true,
        onTap: () => _deleteSelection(rows),
      ),
    ];
  }

  Future<void> _moveSelection(
    List<CategoryFileEntry> entries, {
    required bool moving,
  }) async {
    if (entries.isEmpty) return;
    final outcome = await Navigator.of(context).push<MoveCopyOutcome>(
      MaterialPageRoute(
        builder: (_) => MoveCopyPicker(
          nodeIds: [for (final entry in entries) entry.row.id],
          moving: moving,
        ),
      ),
    );
    if (!mounted || outcome == null) return;
    _messenger.removeCurrentSnackBar();
    _messenger.showSnackBar(SnackBar(content: Text(outcome.message)));
    if (outcome.success) _endSelection();
  }

  Future<void> _renameSelection(List<CategoryFileEntry> entries) async {
    if (entries.isEmpty) return;
    final rows = [for (final entry in entries) entry.row];
    if (rows.length == 1) {
      await renameNodeWithDialog(
        context,
        ref,
        _messenger,
        rows.single,
        onRenamed: () {
          if (mounted) _endSelection();
        },
      );
      return;
    }
    final ok = await batchRenameNodes(context, ref, _messenger, rows);
    if (ok && mounted) _endSelection();
  }

  Future<void> _shareSelection(List<CategoryFileEntry> entries) async {
    if (entries.isEmpty) return;
    final ok = await shareNodes(
      context,
      ref,
      _messenger,
      [for (final entry in entries) entry.row],
    );
    if (ok && mounted) _endSelection();
  }

  Future<void> _favoriteSelection(
    List<NodeRow> rows,
    bool allFavorite,
  ) async {
    if (rows.isEmpty) return;
    await setFavoriteNodes(
      ref,
      _messenger,
      [for (final row in rows) row.id],
      !allFavorite,
      context.l10n,
    );
    if (mounted) _endSelection();
  }

  Future<void> _hideSelection(List<NodeRow> rows) async {
    if (rows.isEmpty) return;
    final ok = await hideNodes(ref, _messenger, rows, context.l10n);
    if (ok && mounted) _endSelection();
  }

  Future<void> _compressSelection(List<NodeRow> rows) async {
    if (rows.isEmpty) return;
    final ok = await compressNodes(
      ref,
      _messenger,
      rows,
      context.l10n,
      parentId: null,
    );
    if (ok && mounted) _endSelection();
  }

  Future<void> _deleteSelection(List<NodeRow> rows) async {
    if (rows.isEmpty) return;
    final ok = await deleteNodes(context, ref, _messenger, rows);
    if (ok && mounted) _endSelection();
  }

  Future<void> _openActions(CategoryFileEntry entry) async {
    final row = entry.row;
    await openNodeActionSheet(
      context: context,
      ref: ref,
      messenger: _messenger,
      row: row,
      size: entry.size,
      archiveParentId: row.parentId,
      loadThumbnail: ref.read(vaultServiceProvider).thumbnailEntryFor,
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
                  onTap: () => _onEntryTap(entry),
                  onLongPress: () => _enterSelection(entry.row),
                  onMenu: () => _openActions(entry),
                  selecting: _selecting,
                  selected: _selected.contains(entry.row.id),
                );
              },
              childCount: group.entries.length,
            ),
          ),
        ),
      ],
    ];
  }

  void _onEntryTap(CategoryFileEntry entry) {
    if (_selecting) {
      _toggleSelected(entry.row);
      return;
    }
    final files =
        ref.read(_categoryFilesProvider(widget.filter)).valueOrNull ?? const [];
    final settings = ref.read(libraryViewProvider);
    final entries = sortCategoryEntries(
      [
        for (final item in files)
          if (!_hiddenIds.contains(item.row.id)) item,
      ],
      settings,
    );
    _openEntry(entries, entry);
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
    final selected = _selected.contains(row.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
      child: Material(
        key: ValueKey('category-item-${row.id}'),
        color: selected ? OrbitColors.accentSoft : OrbitColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _onEntryTap(entry),
          onLongPress: () => _enterSelection(row),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? OrbitColors.accent : OrbitColors.hairline,
              ),
            ),
            padding: const EdgeInsets.all(OrbitSpacing.three),
            child: Row(
              children: [
                if (_selecting) ...[
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    key: ValueKey('select-check-${row.id}'),
                    size: 22,
                    color: selected
                        ? OrbitColors.accent
                        : OrbitColors.textSecondary,
                  ),
                  const SizedBox(width: OrbitSpacing.two),
                ],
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
                if (!_selecting) _rowMenuButton(entry),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowMenuButton(CategoryFileEntry entry) {
    return IconButton(
      key: ValueKey('menu-${entry.row.id}'),
      tooltip: context.l10n.libraryMoreActionsTooltip(entry.row.name),
      icon: const Icon(Icons.more_vert, size: 20),
      onPressed: () => _openActions(entry),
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
    final selected = _selected.contains(row.id);
    return Padding(
      key: ValueKey('category-item-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.three,
        0,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: Material(
        color: selected ? OrbitColors.accentSoft : Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _onEntryTap(entry),
          onLongPress: () => _enterSelection(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.two + 2,
              ),
              child: Row(
                children: [
                  if (_selecting) ...[
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      key: ValueKey('select-check-${row.id}'),
                      size: 22,
                      color: selected
                          ? OrbitColors.accent
                          : OrbitColors.textSecondary,
                    ),
                    const SizedBox(width: OrbitSpacing.two),
                  ],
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
                  if (!_selecting) _rowMenuButton(entry),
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
        for (final item in entries)
          if (isThumbnailImageName(item.row.name))
            GalleryEntry(nodeId: item.row.id, name: item.row.name),
      ];
      final tapped = images.indexWhere((item) => item.nodeId == row.id);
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
    required this.onLongPress,
    required this.onMenu,
    required this.selecting,
    required this.selected,
  });

  final CategoryFileEntry entry;
  final double size;
  final ThumbnailLoader loadThumbnail;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMenu;
  final bool selecting;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10);
    return Stack(
      children: [
        GestureDetector(
          onLongPress: onLongPress,
          child: OrbitPressable(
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
          ),
        ),
        if (selected)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: OrbitColors.accent, width: 2.5),
                ),
              ),
            ),
          ),
        if (selecting)
          Positioned(
            top: 4,
            left: 4,
            child: IgnorePointer(
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  key: ValueKey('select-check-${entry.row.id}'),
                  size: 22,
                  color:
                      selected ? OrbitColors.accent : OrbitColors.textSecondary,
                ),
              ),
            ),
          ),
        if (!selecting)
          Positioned(
            top: 2,
            right: 2,
            child: Material(
              color: Colors.black.withOpacity(0.42),
              shape: const CircleBorder(),
              child: IconButton(
                key: ValueKey('menu-${entry.row.id}'),
                tooltip: context.l10n.libraryMoreActionsTooltip(entry.row.name),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
                iconSize: 18,
                color: Colors.white,
                icon: const Icon(Icons.more_vert),
                onPressed: onMenu,
              ),
            ),
          ),
      ],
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
