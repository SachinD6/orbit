import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/tokens.dart';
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
  AppLocalizations? l10n,
}) =>
    formatTimelineDate(millis, l10n: l10n);

List<CategoryDateGroup> groupCategoryEntriesByDate(
  List<CategoryFileEntry> entries, {
  AppLocalizations? l10n,
}) {
  final groups = <CategoryDateGroup>[];
  String? label;
  for (final entry in entries) {
    final next = categoryDateHeading(
      entry.row.updatedPhysical,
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
  final _scrollController = ScrollController();
  final _headerKeys = <String, GlobalKey>{};
  var _grid = true;
  StreamSubscription<Set<String>>? _hiddenSub;
  StreamSubscription<Set<String>>? _favoriteSub;
  Set<String> _hiddenIds = const {};
  Set<String> _favoriteIds = const {};
  final Set<String> _selected = {};
  var _selecting = false;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  GlobalKey _headerKeyFor(String label) =>
      _headerKeys.putIfAbsent(label, GlobalKey.new);

  void _onTabSelect(FileFilter filter) {
    if (filter == widget.filter) return;
    HapticFeedback.selectionClick();
    if (filter == FileFilter.all) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => CategoryScreen(filter: filter),
        ),
      );
    }
  }

  void _toggleSection(List<CategoryFileEntry> entries) {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = true;
      final ids = [for (final entry in entries) entry.row.id];
      if (ids.every(_selected.contains)) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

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
    _scrollController.dispose();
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
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.add(row.id)) _selected.remove(row.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
    final tabsHeight =
        (OrbitFilterTabs.baseHeight * scale).clamp(48.0, 96.0).toDouble();
    final visible = entries ?? const <CategoryFileEntry>[];
    final allSelected = visible.isNotEmpty &&
        visible.every((entry) => _selected.contains(entry.row.id));
    final groups = entries == null
        ? const <CategoryDateGroup>[]
        : groupCategoryEntriesByDate(entries, l10n: l10n);
    final sections = [
      for (final group in groups)
        TimelineSection(
          _headerKeyFor(group.label),
          DateTime.fromMillisecondsSinceEpoch(
            group.entries.first.row.updatedPhysical,
          ),
        ),
    ];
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
              child: OrbitTimelineScroll(
                controller: _scrollController,
                sections: sections,
                topOffset: toolbarHeight + tabsHeight,
                labelFor: (date) =>
                    '${monthShort(l10n, date.month)} ${date.year}',
                child: CustomScrollView(
                  controller: _scrollController,
                  slivers: [
                    SliverAppBar(
                      pinned: true,
                      toolbarHeight: toolbarHeight,
                      bottom: OrbitFilterTabs(
                        active: widget.filter,
                        onSelect: _onTabSelect,
                        height: tabsHeight,
                      ),
                      backgroundColor: OrbitColors.background,
                      surfaceTintColor: Colors.transparent,
                      scrolledUnderElevation: 0,
                      flexibleSpace: DecoratedBox(
                        decoration: BoxDecoration(
                          color: OrbitColors.background,
                          border: Border(
                            bottom: BorderSide(
                              color: OrbitColors.hairline.withOpacity(0.7),
                            ),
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
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                Navigator.of(context).maybePop();
                              },
                              icon: const Icon(Icons.arrow_back_rounded),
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
                              style: theme.textTheme.headlineSmall,
                            ),
                          ),
                          if (countLabel != null && !_selecting)
                            Text(
                              countLabel,
                              key: const ValueKey('category-count'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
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
                          if (entries != null && entries.isNotEmpty)
                            _viewToggle(),
                          const SizedBox(width: OrbitSpacing.two),
                        ],
                      ],
                    ),
                    ..._body(
                      context,
                      files,
                      entries,
                      groups,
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
    OrbitToast.showOn(_messenger, outcome.message);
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
    List<CategoryDateGroup> groups,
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
          child: OrbitLoadingBlock(key: ValueKey('category-loading')),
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
            iconColor: filterTint(widget.filter),
            title: _emptyTitle(l10n),
            body: l10n.categoryEmptyBody,
            primaryLabel: l10n.categoryBackToLibrary,
            onPrimary: () => Navigator.of(context).maybePop(),
          ),
        ),
      ];
    }
    return _grid
        ? _gridSlivers(context, groups, loadThumbnail)
        : _listSlivers(context, groups, loadThumbnail);
  }

  String _emptyTitle(AppLocalizations l10n) => switch (widget.filter) {
        FileFilter.images => l10n.categoryEmptyImages,
        FileFilter.videos => l10n.categoryEmptyVideos,
        FileFilter.audio => l10n.categoryEmptyAudio,
        FileFilter.documents => l10n.categoryEmptyDocuments,
        FileFilter.other => l10n.categoryEmptyOther,
        FileFilter.all => l10n.categoryEmptyAll,
      };

  Widget _sectionHeader(BuildContext context, CategoryDateGroup group) {
    return SliverToBoxAdapter(
      child: OrbitDateHeader(
        key: _headerKeyFor(group.label),
        label: group.label,
        textKey: ValueKey('category-date-${group.label}'),
        allSelected:
            group.entries.every((entry) => _selected.contains(entry.row.id)),
        onToggle: () => _toggleSection(group.entries),
      ),
    );
  }

  List<Widget> _gridSlivers(
    BuildContext context,
    List<CategoryDateGroup> groups,
    ThumbnailLoader loadThumbnail,
  ) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900
        ? 6
        : width >= 720
            ? 5
            : width >= 520
                ? 4
                : 3;
    final aspects = ref.watch(thumbnailAspectProvider);

    Widget tileFor(CategoryFileEntry entry) {
      return OrbitPhotoTile(
        key: ValueKey('category-item-${entry.row.id}'),
        nodeId: entry.row.id,
        name: entry.row.name,
        bytes: entry.size,
        isVideo: matchesFileFilter(entry.row.name, FileFilter.videos),
        loadThumbnail: loadThumbnail,
        aspectRatio: aspects[entry.row.id] ?? 1.0,
        onAspectRatio: (ratio) =>
            rememberThumbnailAspect(ref, entry.row.id, ratio),
        onTap: () => _onEntryTap(entry),
        onLongPress: () => _enterSelection(entry.row),
        selecting: _selecting,
        selected: _selected.contains(entry.row.id),
      );
    }

    Widget rowFor(List<CategoryFileEntry> entries) {
      final children = <Widget>[];
      for (var i = 0; i < entries.length; i++) {
        if (i > 0) children.add(const SizedBox(width: 2));
        children.add(Expanded(child: tileFor(entries[i])));
      }
      for (var i = entries.length; i < columns; i++) {
        children.add(const SizedBox(width: 2));
        children.add(const Expanded(child: SizedBox.shrink()));
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );
    }

    return [
      for (final group in groups) ...[
        _sectionHeader(context, group),
        SliverList.builder(
          itemCount: (group.entries.length + columns - 1) ~/ columns,
          itemBuilder: (context, rowIndex) {
            final start = rowIndex * columns;
            final end = start + columns > group.entries.length
                ? group.entries.length
                : start + columns;
            final isLastRow = end >= group.entries.length;
            return Padding(
              padding: EdgeInsets.only(bottom: isLastRow ? 0 : 2),
              child: rowFor(group.entries.sublist(start, end)),
            );
          },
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

  Widget _videoRow(
    BuildContext context,
    CategoryFileEntry entry,
    ThumbnailLoader loadThumbnail,
  ) {
    final row = entry.row;
    final selected = _selected.contains(row.id);
    return Padding(
      key: ValueKey('category-item-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.two,
        0,
        OrbitSpacing.two,
        OrbitSpacing.one,
      ),
      child: Material(
        color: selected ? OrbitColors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _onEntryTap(entry),
          onLongPress: () => _enterSelection(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 84),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.two,
                vertical: OrbitSpacing.two,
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
                  _VideoThumb(
                    nodeId: row.id,
                    name: row.name,
                    loadThumbnail: loadThumbnail,
                  ),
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
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _meta(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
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
    List<CategoryDateGroup> groups,
    ThumbnailLoader loadThumbnail,
  ) {
    return [
      for (final group in groups) ...[
        _sectionHeader(context, group),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final entry = group.entries[index];
                return widget.filter == FileFilter.videos
                    ? _videoRow(context, entry, loadThumbnail)
                    : _listRow(
                        context,
                        entry,
                        loadThumbnail,
                        playGlyph: widget.filter == FileFilter.audio,
                      );
              },
              childCount: group.entries.length,
            ),
          ),
        ),
      ],
    ];
  }

  Widget _listRow(
    BuildContext context,
    CategoryFileEntry entry,
    ThumbnailLoader loadThumbnail, {
    required bool playGlyph,
  }) {
    final row = entry.row;
    final radius = BorderRadius.circular(OrbitRadii.medium);
    final selected = _selected.contains(row.id);
    return Padding(
      key: ValueKey('category-item-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.two,
        0,
        OrbitSpacing.two,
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
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.two,
                vertical: OrbitSpacing.two,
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
                  ThumbnailImage(
                    nodeId: row.id,
                    name: row.name,
                    size: 44,
                    borderRadius: 4,
                    loadThumbnail: loadThumbnail,
                  ),
                  const SizedBox(width: OrbitSpacing.three),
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
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _meta(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (playGlyph) ...[
                    const SizedBox(width: OrbitSpacing.two),
                    ExcludeSemantics(
                      child: Container(
                        width: 32,
                        height: 32,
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
    final images = [
      for (final item in entries)
        if (matchesFileFilter(item.row.name, FileFilter.images))
          GalleryEntry(nodeId: item.row.id, name: item.row.name),
    ];
    final tapped = images.indexWhere((item) => item.nodeId == row.id);
    if (tapped >= 0) {
      gallery = images;
      initialIndex = tapped;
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

class _VideoThumb extends StatelessWidget {
  const _VideoThumb({
    required this.nodeId,
    required this.name,
    required this.loadThumbnail,
  });

  final String nodeId;
  final String name;
  final ThumbnailLoader loadThumbnail;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 120,
        height: 76,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: ThumbnailImage(
                nodeId: nodeId,
                name: name,
                width: 120,
                height: 76,
                borderRadius: 4,
                loadThumbnail: loadThumbnail,
              ),
            ),
            Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.45),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
