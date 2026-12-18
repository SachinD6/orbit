import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../health/health_screen.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../sharing/orbit_picker.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/liquid_glass.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../vault/vault_service.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'category_screen.dart';
import 'hidden_items_screen.dart';
import 'library_file_actions.dart';
import 'library_sidebar.dart';
import 'library_view_store.dart';
import 'move_copy_picker.dart';
import 'rewind_screen.dart';
import 'search_screen.dart';
import 'selection_bar.dart';
import 'storage_screen.dart';
import 'tags_screen.dart';

enum _LibraryAction { newFolder, rewind, hidden, favorites, storage, tags }

enum _SortMenuAction {
  name,
  date,
  size,
  type,
  ascending,
  descending,
  foldersFirst,
}

const _pageSize = 100;
const _prefetchRows = 20;

// About 20 list rows of scroll distance.
const _prefetchPixels = 1600;

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _scrollController = ScrollController();
  StreamSubscription<List<ChildPageEntry>>? _firstPageSub;
  StreamSubscription<Set<String>>? _favoriteIdsSub;
  StreamSubscription<Set<String>>? _hiddenIdsSub;
  StreamSubscription<List<NodeRow>>? _nodesSub;
  var _staging = false;
  var _grid = false;
  var _sortField = LibrarySortField.defaultOrder;
  var _ascending = true;
  var _foldersFirst = true;
  var _typeFilter = FileFilter.all;
  List<String> _recentFolderIds = const [];
  Set<String> _favoriteIds = const {};
  Set<String> _hiddenIds = const {};
  Map<String, NodeRow> _allNodes = const {};
  final Set<String> _selected = {};
  var _selecting = false;
  final Map<String, double> _scrollOffsets = {};
  double? _pendingScrollOffset;
  var _settingsLoaded = false;
  List<NodeRow> _rows = const [];
  Map<String, int> _counts = const {};
  Map<String, int> _sizes = const {};
  String? _folderParentId;
  var _started = false;
  var _firstLoading = true;
  var _firstError = false;
  var _moreLoading = false;
  var _moreError = false;
  var _hasMore = false;
  var _loadScheduled = false;
  var _folderGeneration = 0;
  var _firstPageGeneration = 0;
  LibrarySummary? _summary;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    final db = ref.read(databaseProvider);
    _favoriteIdsSub = db.watchFavoriteIds().listen((ids) {
      if (mounted) setState(() => _favoriteIds = ids);
    });
    _hiddenIdsSub = db.watchHiddenIds().listen((ids) {
      if (!mounted) return;
      setState(() {
        _hiddenIds = ids;
        _selected.removeWhere(ids.contains);
      });
    });
    _nodesSub = db.select(db.nodes).watch().listen((rows) {
      if (!mounted) return;
      setState(() {
        _allNodes = {for (final row in rows) row.id: row};
      });
    });
    final path = ref.read(libraryPathProvider);
    _startFolder(path.isEmpty ? null : path.last.id, notify: false);
    unawaited(_restoreSettings());
  }

  @override
  void dispose() {
    _firstPageSub?.cancel();
    _favoriteIdsSub?.cancel();
    _hiddenIdsSub?.cancel();
    _nodesSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _restoreSettings() async {
    final db = ref.read(databaseProvider);
    final store = LibraryViewStore(db);
    final settings = await store.load();
    final folderPath = await liveFolderPath(db, settings.folderId);
    if (!mounted) return;
    setState(() {
      _grid = settings.grid;
      _sortField = settings.sortField;
      _ascending = settings.ascending;
      _foldersFirst = settings.foldersFirst;
      _typeFilter = settings.typeFilter;
      _recentFolderIds = [...settings.recentFolderIds];
      _settingsLoaded = true;
    });
    if (folderPath.isNotEmpty) {
      ref.read(libraryViewProvider.notifier).state = settings;
      ref.read(libraryPathProvider.notifier).state = [
        for (final entry in folderPath)
          FolderCrumb(id: entry.id, name: entry.name),
      ];
    } else {
      if (settings.folderId != null) {
        _persistSettings();
      } else {
        ref.read(libraryViewProvider.notifier).state = settings;
      }
    }
  }

  void _persistSettings() {
    if (!_settingsLoaded) return;
    final settings = LibraryViewSettings(
      folderId: _folderParentId,
      grid: _grid,
      sortField: _sortField,
      ascending: _ascending,
      foldersFirst: _foldersFirst,
      typeFilter: _typeFilter,
      recentFolderIds: List.unmodifiable(_recentFolderIds),
    );
    ref.read(libraryViewProvider.notifier).state = settings;
    unawaited(
      LibraryViewStore(ref.read(databaseProvider)).save(settings),
    );
  }

  String _folderKey(String? id) => id ?? '';

  List<NodeRow> _favoriteNodes() {
    final rows = [
      for (final row in _allNodes.values)
        if (_favoriteIds.contains(row.id) && row.deletedPhysical == null) row,
    ];
    rows.sort((a, b) {
      final byKind = a.kind.compareTo(b.kind);
      if (byKind != 0) return byKind;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return rows;
  }

  List<FolderPathEntry> _recentFolders() {
    final result = <FolderPathEntry>[];
    for (final id in _recentFolderIds) {
      final node = _allNodes[id];
      if (node == null ||
          node.deletedPhysical != null ||
          node.kind != NodeKind.folder.index) {
        continue;
      }
      result.add(FolderPathEntry(id: node.id, name: node.name));
    }
    return result;
  }

  List<NodeRow> _displayRows() {
    var rows = [
      for (final row in _rows)
        if (!_hiddenIds.contains(row.id)) row,
    ];
    if (_typeFilter != FileFilter.all) {
      rows = [
        for (final row in rows)
          if (row.kind == NodeKind.folder.index ||
              matchesFileFilter(row.name, _typeFilter))
            row,
      ];
    }
    if (_sortField != LibrarySortField.defaultOrder) {
      final settings = LibraryViewSettings(
        sortField: _sortField,
        ascending: _ascending,
        foldersFirst: _foldersFirst,
      );
      rows.sort(
        (a, b) => compareLibraryRows(
          a,
          b,
          settings,
          sizeA: _sizes[a.id],
          sizeB: _sizes[b.id],
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final path = ref.watch(libraryPathProvider);
    final ready = ref.watch(vaultReadyProvider);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    ref.listen(libraryPathProvider, (prev, next) {
      final prevParent = (prev == null || prev.isEmpty) ? null : prev.last.id;
      final nextParent = next.isEmpty ? null : next.last.id;
      if (prevParent == nextParent) return;
      if (_selecting) {
        // System back while selecting exits selection instead of leaving the
        // folder, even though the shell handles back for folder navigation.
        _endSelection();
        ref.read(libraryPathProvider.notifier).state =
            prev ?? const <FolderCrumb>[];
        return;
      }
      _startFolder(nextParent, notify: true);
    });
    final visibleRows = _displayRows();
    final favorites = _favoriteNodes();
    final recent = _recentFolders();
    final slivers = <Widget>[
      _header(context, path),
      SliverToBoxAdapter(child: _searchBar(context)),
      if (path.isNotEmpty)
        SliverToBoxAdapter(child: _breadcrumbs(context, path)),
      if (path.isEmpty && ready.hasValue)
        ..._homeExtras(context,
            summary: _summary, favorites: favorites, showFavorites: !wide),
      if (_rows.isNotEmpty || _typeFilter != FileFilter.all)
        SliverToBoxAdapter(child: _viewBar(context)),
      ..._content(context, ready: ready, rows: visibleRows),
      _footerSliver(context),
      const SliverToBoxAdapter(child: SizedBox(height: 96)),
    ];
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_selecting) return;
        final currentPath = ref.read(libraryPathProvider);
        if (currentPath.isEmpty) _endSelection();
      },
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: _selecting ? null : _fabColumn(context),
          bottomNavigationBar: _selecting
              ? FileSelectionBar(actions: _selectionActions(context))
              : null,
          body: SafeArea(
            top: false,
            child: wide
                ? Row(
                    children: [
                      LibrarySidebar(
                        favorites: favorites,
                        recentFolders: recent,
                        currentFolderId: _folderParentId,
                        onOpenFolder: _openFolderById,
                        onOpenNode: _openQuickNode,
                        onOpenFavorites: _goRoot,
                        onOpenCategories: _goRoot,
                        onOpenHidden: _openHiddenItems,
                        onOpenStorage: _openStorage,
                        onOpenTags: _openTags,
                      ),
                      Expanded(
                        child: CustomScrollView(
                          controller: _scrollController,
                          slivers: slivers,
                        ),
                      ),
                    ],
                  )
                : CustomScrollView(
                    controller: _scrollController,
                    slivers: slivers,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _fabColumn(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton(
          key: const ValueKey('new-folder-fab'),
          heroTag: 'library-new-folder',
          tooltip: l10n.libraryNewFolder,
          onPressed: _newFolder,
          child: const Icon(Icons.create_new_folder_outlined, size: 22),
        ),
        const SizedBox(height: OrbitSpacing.three),
        FloatingActionButton.extended(
          key: const ValueKey('import-fab'),
          heroTag: 'library-import',
          tooltip: l10n.libraryImportTooltip,
          onPressed: _staging ? null : _importFile,
          icon: const Icon(Icons.add_rounded, size: 22),
          label: Text(l10n.libraryImport),
        ),
      ],
    );
  }

  // Folder navigation resets paging, then the first page reloads through
  // watchChildrenPageWithMeta. Later pages are appended on scroll and carry
  // their own counts and sizes, so no growing IN watchers are needed.
  void _startFolder(String? parentId, {required bool notify}) {
    if (_started && _folderParentId == parentId) return;
    if (_started) {
      _selecting = false;
      _selected.clear();
      if (_scrollController.hasClients) {
        _scrollOffsets[_folderKey(_folderParentId)] = _scrollController.offset;
      }
    }
    _started = true;
    _folderParentId = parentId;
    if (parentId != null) {
      final next = [
        parentId,
        ..._recentFolderIds.where((id) => id != parentId),
      ];
      if (next.length > 6) next.removeRange(6, next.length);
      _recentFolderIds = next;
    }
    _pendingScrollOffset = _scrollOffsets[_folderKey(parentId)] ?? 0;
    _folderGeneration++;
    _firstPageGeneration++;
    _firstPageSub?.cancel();
    _firstPageSub = null;
    if (notify && mounted) {
      setState(_resetPaging);
    } else {
      _resetPaging();
    }
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _persistSettings();
    final generation = _folderGeneration;
    _firstPageSub = ref
        .read(databaseProvider)
        .watchChildrenPageWithMeta(parentId, limit: _pageSize)
        .listen(
      (page) {
        if (mounted && generation == _folderGeneration) {
          _applyFirstPage(page);
        }
      },
      onError: (Object _) {
        if (mounted && generation == _folderGeneration) {
          setState(() => _firstError = true);
        }
      },
    );
  }

  void _resetPaging() {
    _rows = const [];
    _counts = const {};
    _sizes = const {};
    _summary = null;
    _firstLoading = true;
    _firstError = false;
    _moreLoading = false;
    _moreError = false;
    _hasMore = false;
  }

  void _applyFirstPage(List<ChildPageEntry> page) {
    _firstPageGeneration++;
    setState(() {
      _rows = [for (final entry in page) entry.row];
      _counts = {
        for (final entry in page)
          if (entry.childCount != null) entry.row.id: entry.childCount!,
      };
      _sizes = {
        for (final entry in page)
          if (entry.size != null) entry.row.id: entry.size!,
      };
      _hasMore = page.length >= _pageSize;
      _firstLoading = false;
      _firstError = false;
      _moreLoading = false;
      _moreError = false;
    });
    if (_folderParentId == null) _loadSummary();
    _scheduleScrollRestore();
  }

  Future<void> _loadSummary() async {
    final generation = _folderGeneration;
    try {
      final summary = await ref.read(databaseProvider).librarySummary();
      if (!mounted ||
          generation != _folderGeneration ||
          _folderParentId != null) {
        return;
      }
      setState(() => _summary = summary);
    } on Object {
      // The list stays usable when the summary query fails.
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_started) {
      _scrollOffsets[_folderKey(_folderParentId)] = _scrollController.offset;
    }
    if (_scrollController.position.extentAfter <= _prefetchPixels) {
      _scheduleLoadMore();
    }
  }

  void _scheduleScrollRestore() {
    final pending = _pendingScrollOffset;
    if (pending == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final currentPending = _pendingScrollOffset;
      if (currentPending == null) return;
      final max = _scrollController.position.maxScrollExtent;
      final target = currentPending.clamp(0.0, max);
      if ((_scrollController.offset - target).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
      if (_hasMore && currentPending > max + 0.5) {
        // More pages load on scroll; keep the target until it is reachable.
      } else {
        _pendingScrollOffset = null;
      }
    });
  }

  void _maybePrefetch({
    required int loadedIndex,
    required int loadedCount,
    required bool isLastVisible,
  }) {
    if (isLastVisible || loadedIndex >= loadedCount - _prefetchRows) {
      _scheduleLoadMore();
    }
  }

  void _scheduleLoadMore() {
    if (_loadScheduled || _moreLoading || !_hasMore || _rows.isEmpty) return;
    _loadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScheduled = false;
      _loadNextPage();
    });
  }

  Future<void> _loadNextPage() async {
    if (_moreLoading || !_hasMore || _rows.isEmpty) return;
    final parentId = _folderParentId;
    final cursor = childrenPageCursorOf(_rows.last);
    final folderGeneration = _folderGeneration;
    final firstGeneration = _firstPageGeneration;
    setState(() => _moreLoading = true);
    try {
      final page = await ref.read(databaseProvider).childrenPageWithMeta(
            parentId,
            limit: _pageSize,
            afterKindNameId: cursor,
          );
      if (!mounted ||
          folderGeneration != _folderGeneration ||
          firstGeneration != _firstPageGeneration) {
        return;
      }
      setState(() {
        _rows = [..._rows, for (final entry in page) entry.row];
        _counts = {
          ..._counts,
          for (final entry in page)
            if (entry.childCount != null) entry.row.id: entry.childCount!,
        };
        _sizes = {
          ..._sizes,
          for (final entry in page)
            if (entry.size != null) entry.row.id: entry.size!,
        };
        _hasMore = page.length >= _pageSize;
        _moreLoading = false;
        _moreError = false;
      });
      _scheduleScrollRestore();
    } on Object {
      if (!mounted || folderGeneration != _folderGeneration) return;
      setState(() {
        _moreLoading = false;
        _moreError = true;
      });
    }
  }

  void _retryLoadMore() {
    setState(() => _moreError = false);
    _loadNextPage();
  }

  Widget _footerSliver(BuildContext context) {
    if (_moreError && _hasMore) {
      return SliverToBoxAdapter(
        child: InkWell(
          key: const ValueKey('library-load-more-error'),
          onTap: _retryLoadMore,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.three),
            child: Text(
              context.l10n.libraryLoadMoreFailed,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: OrbitColors.textSecondary),
            ),
          ),
        ),
      );
    }
    if (!_moreLoading) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: OrbitSpacing.three),
        child: Center(
          child: SizedBox(
            key: ValueKey('library-loading-more'),
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, List<FolderCrumb> path) {
    final l10n = context.l10n;
    final title = _selecting
        ? l10n.selectionCount(_selected.length)
        : path.isEmpty
            ? l10n.tabLibrary
            : path.last.name;
    final visible = _displayRows();
    final allSelected = visible.isNotEmpty &&
        visible.every((row) => _selected.contains(row.id));
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 64,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      flexibleSpace: GlassSurface(
        borderRadius: BorderRadius.zero,
        blur: 16,
        tint: OrbitColors.glassTint,
        opacity: OrbitColors.isDark ? 0.80 : 0.82,
        border: Border(
          bottom: BorderSide(color: OrbitColors.hairline.withOpacity(0.7)),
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
          : path.isEmpty
              ? null
              : IconButton(
                  tooltip: l10n.actionBack,
                  onPressed: () => _jumpTo(path, path.length - 1),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
      titleSpacing: path.isEmpty && !_selecting ? OrbitSpacing.four : 0,
      title: Semantics(
        header: true,
        child: Text(
          title,
          key: const ValueKey('library-title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: OrbitColors.textPrimary,
          ),
        ),
      ),
      actions: [
        if (_selecting) ...[
          TextButton(
            key: const ValueKey('selection-select-all'),
            onPressed: _toggleSelectAll,
            child: Text(
              allSelected ? l10n.actionClearAll : l10n.actionSelectAll,
              style: TextStyle(
                color: OrbitColors.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: OrbitSpacing.two),
        ] else ...[
          const TransfersButton(),
          PopupMenuButton<_LibraryAction>(
            key: const ValueKey('library-more'),
            tooltip: l10n.libraryOptionsTooltip,
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: _onLibraryMenu,
            itemBuilder: (context) => [
              PopupMenuItem(
                key: const ValueKey('library-menu-new-folder'),
                value: _LibraryAction.newFolder,
                child: Row(
                  children: [
                    const Icon(Icons.create_new_folder_outlined, size: 20),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        l10n.libraryNewFolder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                key: const ValueKey('library-menu-rewind'),
                value: _LibraryAction.rewind,
                child: Row(
                  children: [
                    const Icon(Icons.history, size: 20),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        l10n.libraryRewindThisFolder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                key: const ValueKey('library-menu-favorites'),
                value: _LibraryAction.favorites,
                child: Row(
                  children: [
                    const Icon(Icons.star_outline_rounded, size: 20),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        l10n.favoritesTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                key: const ValueKey('library-menu-hidden'),
                value: _LibraryAction.hidden,
                child: Row(
                  children: [
                    const Icon(Icons.visibility_off_outlined, size: 20),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        l10n.hiddenItemsTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                key: const ValueKey('library-menu-storage'),
                value: _LibraryAction.storage,
                child: Row(
                  children: [
                    const Icon(Icons.storage_rounded, size: 20),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        l10n.storageTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                key: const ValueKey('library-menu-tags'),
                value: _LibraryAction.tags,
                child: Row(
                  children: [
                    const Icon(Icons.sell_outlined, size: 20),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        l10n.ocrTagsLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ],
    );
  }

  void _onLibraryMenu(_LibraryAction action) {
    switch (action) {
      case _LibraryAction.newFolder:
        _newFolder();
      case _LibraryAction.rewind:
        _openRewind();
      case _LibraryAction.hidden:
        _openHiddenItems();
      case _LibraryAction.favorites:
        _goRoot();
      case _LibraryAction.storage:
        _openStorage();
      case _LibraryAction.tags:
        _openTags();
    }
  }

  Widget _searchBar(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.two,
        OrbitSpacing.four,
        OrbitSpacing.three,
      ),
      child: Tooltip(
        message: l10n.librarySearchTooltip,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(18),
          blur: 16,
          tint: OrbitColors.glassTint,
          opacity: OrbitColors.isDark ? 0.68 : 0.72,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('library-search'),
              onTap: _openSearch,
              child: SizedBox(
                height: 52,
                child: Row(
                  children: [
                    const SizedBox(width: OrbitSpacing.four),
                    Icon(
                      Icons.search_rounded,
                      size: 22,
                      color: OrbitColors.textSecondary,
                    ),
                    const SizedBox(width: OrbitSpacing.three),
                    Expanded(
                      child: Text(
                        l10n.librarySearchPlaceholder,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: OrbitColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: OrbitSpacing.four),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _homeExtras(
    BuildContext context, {
    required LibrarySummary? summary,
    required List<NodeRow> favorites,
    required bool showFavorites,
  }) {
    final slivers = <Widget>[];
    final hasContent = summary != null && summary.files + summary.folders > 0;
    if (hasContent) {
      slivers.add(SliverToBoxAdapter(child: _summaryCard(context, summary)));
    }
    if (showFavorites && favorites.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: _favoritesRow(context, favorites),
        ),
      );
    }
    if (hasContent) {
      slivers.add(SliverToBoxAdapter(child: _categoryStrip(context, summary)));
    }
    return slivers;
  }

  Widget _favoritesRow(BuildContext context, List<NodeRow> favorites) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
      child: Column(
        key: const ValueKey('favorites-row'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four,
              0,
              OrbitSpacing.four,
              OrbitSpacing.two,
            ),
            child: Text(
              l10n.favoritesTitle,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: OrbitColors.textSecondary,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: Row(
              children: [
                for (var i = 0; i < favorites.length; i++) ...[
                  if (i > 0) const SizedBox(width: OrbitSpacing.two),
                  _favoriteChip(context, favorites[i]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _favoriteChip(BuildContext context, NodeRow row) {
    final folder = row.kind == NodeKind.folder.index;
    return OrbitPressable(
      key: ValueKey('favorite-${row.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openQuickNode(row),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220, minHeight: 48),
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.three,
          vertical: OrbitSpacing.two,
        ),
        decoration: BoxDecoration(
          color: OrbitColors.surfaceRaised,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: OrbitColors.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              folder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
              size: 20,
              color: folder ? OrbitColors.accent : OrbitColors.textSecondary,
            ),
            const SizedBox(width: OrbitSpacing.two),
            Flexible(
              child: Text(
                row.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard(BuildContext context, LibrarySummary summary) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final filesLabel = l10n.filesCount(summary.files);
    final foldersLabel = l10n.foldersCount(summary.folders);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        0,
        OrbitSpacing.four,
        OrbitSpacing.three,
      ),
      child: OrbitPressable(
        key: const ValueKey('library-summary-card'),
        borderRadius: BorderRadius.circular(OrbitRadii.large),
        semanticLabel: l10n.libraryEncryptedSemantics(filesLabel, foldersLabel),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => const HealthScreen()),
        ),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(OrbitRadii.large),
          blur: 14,
          tint: OrbitColors.glassTint,
          opacity: OrbitColors.isDark ? 0.72 : 0.78,
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              IconBadge(
                icon: Icons.lock_outline_rounded,
                color: OrbitColors.accent,
                filled: true,
                size: 44,
              ),
              const SizedBox(width: OrbitSpacing.three),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.libraryEncryptedOnPhone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$filesLabel · $foldersLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: OrbitSpacing.two),
              ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: OrbitColors.textSecondary,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryStrip(BuildContext context, LibrarySummary summary) {
    const filters = [
      FileFilter.images,
      FileFilter.videos,
      FileFilter.audio,
      FileFilter.documents,
      FileFilter.other,
    ];
    int countFor(FileFilter filter) => switch (filter) {
          FileFilter.images => summary.images,
          FileFilter.videos => summary.videos,
          FileFilter.audio => summary.audio,
          FileFilter.documents => summary.documents,
          FileFilter.other => summary.other,
          FileFilter.all => summary.files,
        };
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = OrbitSpacing.three - 2;
        final available = constraints.maxWidth - OrbitSpacing.four * 2;
        final columns = available >= 552 ? 5 : 3;
        final tileWidth = (available - gap * (columns - 1)) / columns;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            0,
            OrbitSpacing.four,
            OrbitSpacing.three,
          ),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final filter in filters)
                SizedBox(
                  width: tileWidth,
                  child: OrbitPressable(
                    key: ValueKey('category-${filter.name}'),
                    borderRadius: BorderRadius.circular(18),
                    semanticLabel: l10n.libraryCategorySemantics(
                      localizedFilterLabel(filter, l10n),
                      l10n.itemsCount(countFor(filter)),
                      localizedFilterLabel(filter, l10n),
                    ),
                    onTap: () => _openCategory(filter),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 92),
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
                      decoration: BoxDecoration(
                        color: OrbitColors.surfaceRaised,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: OrbitColors.hairline),
                      ),
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  filterIcon(filter),
                                  size: 22,
                                  color: OrbitColors.textSecondary,
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: OrbitColors.textSecondary,
                                ),
                              ],
                            ),
                            const SizedBox(height: OrbitSpacing.two),
                            Text(
                              localizedFilterLabel(filter, l10n),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${countFor(filter)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 13,
                                color: OrbitColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _breadcrumbs(BuildContext context, List<FolderCrumb> path) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
        itemCount: path.length + 1,
        separatorBuilder: (context, index) => Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: OrbitColors.textSecondary,
        ),
        itemBuilder: (context, index) {
          final label = index == 0 ? l10n.tabLibrary : path[index - 1].name;
          final selected = index == path.length;
          return Center(
            child: SizedBox(
              height: 48,
              child: InkWell(
                key: ValueKey('crumb-$index'),
                borderRadius: BorderRadius.circular(OrbitRadii.full),
                onTap: selected ? null : () => _jumpTo(path, index),
                child: Center(
                  child: Container(
                    height: 34,
                    constraints: const BoxConstraints(maxWidth: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: selected
                          ? OrbitColors.accent
                          : OrbitColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(OrbitRadii.full),
                      border: Border.all(
                        color: selected
                            ? Colors.transparent
                            : OrbitColors.hairline,
                      ),
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: selected
                              ? OrbitColors.onAccent
                              : OrbitColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _viewBar(BuildContext context) {
    final l10n = context.l10n;
    final activeSort = _sortField != LibrarySortField.defaultOrder;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.one,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _roundMenu(
            child: PopupMenuButton<_SortMenuAction>(
              key: const ValueKey('library-sort-button'),
              tooltip: l10n.librarySortTooltip,
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.sort_rounded,
                size: 21,
                color:
                    activeSort ? OrbitColors.accent : OrbitColors.textPrimary,
              ),
              onSelected: _onSortMenu,
              itemBuilder: (context) => [
                _sortItem(
                  const ValueKey('library-sort-name'),
                  l10n.libraryRenameNameLabel,
                  LibrarySortField.name,
                  Icons.sort_by_alpha_rounded,
                ),
                _sortItem(
                  const ValueKey('library-sort-date'),
                  l10n.librarySortDate,
                  LibrarySortField.date,
                  Icons.schedule_outlined,
                ),
                _sortItem(
                  const ValueKey('library-sort-size'),
                  l10n.detailsSize,
                  LibrarySortField.size,
                  Icons.saved_search_outlined,
                ),
                _sortItem(
                  const ValueKey('library-sort-type'),
                  l10n.detailsType,
                  LibrarySortField.type,
                  Icons.label_outline_rounded,
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  key: const ValueKey('library-sort-ascending'),
                  value: _SortMenuAction.ascending,
                  child: _checkRow(
                    _ascending,
                    l10n.librarySortAscending,
                  ),
                ),
                PopupMenuItem(
                  key: const ValueKey('library-sort-descending'),
                  value: _SortMenuAction.descending,
                  child: _checkRow(
                    !_ascending,
                    l10n.librarySortDescending,
                  ),
                ),
                PopupMenuItem(
                  key: const ValueKey('library-sort-folders-first'),
                  value: _SortMenuAction.foldersFirst,
                  child: _checkRow(
                    _foldersFirst,
                    l10n.librarySortFoldersFirst,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: OrbitSpacing.two),
          _roundMenu(
            child: PopupMenuButton<FileFilter>(
              key: const ValueKey('library-filter-button'),
              tooltip: l10n.libraryFilterTooltip,
              padding: EdgeInsets.zero,
              icon: Icon(
                _typeFilter == FileFilter.all
                    ? Icons.filter_list_rounded
                    : Icons.filter_list_alt,
                size: 21,
                color: _typeFilter == FileFilter.all
                    ? OrbitColors.textPrimary
                    : OrbitColors.accent,
              ),
              onSelected: _setTypeFilter,
              itemBuilder: (context) => [
                for (final filter in FileFilter.values)
                  PopupMenuItem(
                    key: ValueKey('library-filter-${filter.name}'),
                    value: filter,
                    child: _checkRow(
                      _typeFilter == filter,
                      localizedFilterLabel(filter, l10n),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: OrbitSpacing.two),
          _roundMenu(
            child: IconButton(
              key: const ValueKey('library-view-toggle'),
              tooltip: _grid
                  ? l10n.libraryShowListTooltip
                  : l10n.libraryShowGridTooltip,
              onPressed: _toggleView,
              icon: Icon(
                _grid ? Icons.view_list_rounded : Icons.grid_view_rounded,
                size: 21,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundMenu({required Widget child}) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        shape: BoxShape.circle,
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: child,
    );
  }

  PopupMenuItem<_SortMenuAction> _sortItem(
    Key key,
    String label,
    LibrarySortField field,
    IconData icon,
  ) {
    return PopupMenuItem(
      key: key,
      value: switch (field) {
        LibrarySortField.name => _SortMenuAction.name,
        LibrarySortField.date => _SortMenuAction.date,
        LibrarySortField.size => _SortMenuAction.size,
        LibrarySortField.type => _SortMenuAction.type,
        LibrarySortField.defaultOrder => _SortMenuAction.name,
      },
      child: Row(
        children: [
          Icon(
            _sortField == field ? Icons.check_rounded : icon,
            size: 20,
            color: _sortField == field
                ? OrbitColors.accent
                : OrbitColors.textSecondary,
          ),
          const SizedBox(width: OrbitSpacing.three),
          Text(label),
        ],
      ),
    );
  }

  Widget _checkRow(bool checked, String label) {
    return Row(
      children: [
        SizedBox(
          width: 20,
          child: checked
              ? Icon(
                  Icons.check_rounded,
                  size: 20,
                  color: OrbitColors.accent,
                )
              : null,
        ),
        const SizedBox(width: OrbitSpacing.three),
        Text(label),
      ],
    );
  }

  void _onSortMenu(_SortMenuAction action) {
    setState(() {
      switch (action) {
        case _SortMenuAction.name:
          _sortField = LibrarySortField.name;
        case _SortMenuAction.date:
          _sortField = LibrarySortField.date;
        case _SortMenuAction.size:
          _sortField = LibrarySortField.size;
        case _SortMenuAction.type:
          _sortField = LibrarySortField.type;
        case _SortMenuAction.ascending:
          _ascending = true;
          if (_sortField == LibrarySortField.defaultOrder) {
            _sortField = LibrarySortField.name;
          }
        case _SortMenuAction.descending:
          _ascending = false;
          if (_sortField == LibrarySortField.defaultOrder) {
            _sortField = LibrarySortField.name;
          }
        case _SortMenuAction.foldersFirst:
          _foldersFirst = !_foldersFirst;
          if (_sortField == LibrarySortField.defaultOrder) {
            _sortField = LibrarySortField.name;
          }
      }
    });
    _persistSettings();
  }

  void _setTypeFilter(FileFilter filter) {
    setState(() => _typeFilter = filter);
    _persistSettings();
  }

  void _toggleView() {
    setState(() => _grid = !_grid);
    _persistSettings();
  }

  List<Widget> _content(
    BuildContext context, {
    required AsyncValue<void> ready,
    required List<NodeRow> rows,
  }) {
    Widget message(String text) => SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.six),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: OrbitColors.textSecondary),
            ),
          ),
        );

    final l10n = context.l10n;
    if (ready.hasError) {
      return [message(l10n.libraryVaultOpenFailed)];
    }
    if (ready.isLoading) {
      return const [SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    if (_firstError) {
      return [message(l10n.libraryLoadFailed)];
    }
    if (_firstLoading) {
      return const [SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: OrbitEmptyState(
              icon: Icons.folder_open_outlined,
              title: l10n.libraryEmptyTitle,
              body: l10n.libraryEmptyBody,
              secondaryLabel: l10n.libraryNewFolder,
              onSecondary: _newFolder,
            ),
          ),
        ),
      ];
    }
    if (_grid) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.two,
            OrbitSpacing.four,
            OrbitSpacing.four,
          ),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 176,
              mainAxisSpacing: OrbitSpacing.three,
              crossAxisSpacing: OrbitSpacing.three,
              childAspectRatio: 0.82,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                _maybePrefetch(
                  loadedIndex: index,
                  loadedCount: _rows.length,
                  isLastVisible: index == rows.length - 1,
                );
                return _gridTile(
                  context,
                  rows[index],
                  _counts,
                  _sizes,
                );
              },
              childCount: rows.length,
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.only(bottom: OrbitSpacing.four),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              _maybePrefetch(
                loadedIndex: index,
                loadedCount: _rows.length,
                isLastVisible: index == rows.length - 1,
              );
              return _row(
                context,
                rows[index],
                _counts,
                _sizes,
              );
            },
            childCount: rows.length,
          ),
        ),
      ),
    ];
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    final radius = BorderRadius.circular(16);
    Widget child = Material(
      color: selected ? OrbitColors.accentSoft : Colors.transparent,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openRow(row),
        onLongPress: () {
          if (_selecting) {
            _toggleSelected(row);
          } else {
            _enterSelection(row);
          }
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.three,
              vertical: OrbitSpacing.two + 2,
            ),
            child: Row(
              children: [
                if (_selecting) ...[
                  Checkbox(
                    key: ValueKey('select-check-${row.id}'),
                    value: selected,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (_) => _toggleSelected(row),
                  ),
                  const SizedBox(width: OrbitSpacing.one),
                ],
                _leadingTile(row, folder, size: 52),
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
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _subtitle(row, folder, counts, sizes),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 13.5,
                            ),
                      ),
                    ],
                  ),
                ),
                if (!_selecting) _dragHandle(row),
                if (!_selecting) _rowMenu(row),
              ],
            ),
          ),
        ),
      ),
    );
    if (folder) {
      child = _folderDropTarget(row, child);
    }
    return Padding(
      key: ValueKey('row-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.three,
        0,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: child,
    );
  }

  Widget _gridTile(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    final radius = BorderRadius.circular(18);
    Widget child = DecoratedBox(
      key: ValueKey('grid-${row.id}'),
      decoration: BoxDecoration(
        color: selected ? OrbitColors.accentSoft : OrbitColors.surfaceRaised,
        borderRadius: radius,
        border: Border.all(
          color: selected ? OrbitColors.accent : OrbitColors.hairline,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openRow(row),
          onLongPress: () {
            if (_selecting) {
              _toggleSelected(row);
            } else {
              _enterSelection(row);
            }
          },
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(OrbitSpacing.three),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, tileConstraints) => Row(
                        children: [
                          _leadingTile(row, folder, size: 56),
                          const Spacer(),
                          if (!_selecting && tileConstraints.maxWidth >= 126)
                            _dragHandle(row, compact: true),
                          if (!_selecting) _rowMenu(row),
                        ],
                      ),
                    ),
                    const SizedBox(height: OrbitSpacing.three),
                    Text(
                      row.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const Spacer(),
                    Text(
                      _subtitle(row, folder, counts, sizes),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_selecting)
                Positioned(
                  top: 6,
                  left: 6,
                  child: IgnorePointer(
                    child: Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      key: ValueKey('select-check-${row.id}'),
                      color: selected
                          ? OrbitColors.accent
                          : OrbitColors.textSecondary,
                      size: 22,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (folder) {
      child = _folderDropTarget(row, child);
    }
    return child;
  }

  Widget _folderDropTarget(NodeRow folder, Widget child) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          details.data.isNotEmpty && details.data != folder.id,
      onAcceptWithDetails: (details) => _moveDragged(details.data, folder),
      builder: (context, candidateData, rejectedData) {
        if (candidateData.isEmpty) return child;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: OrbitColors.accent, width: 1.5),
          ),
          child: child,
        );
      },
    );
  }

  Widget _dragHandle(NodeRow row, {bool compact = false}) {
    return Draggable<String>(
      key: ValueKey('drag-${row.id}'),
      data: row.id,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: OrbitColors.accent),
          ),
          child: Text(
            row.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.35,
        child: Icon(Icons.drag_indicator, size: compact ? 16 : 18),
      ),
      child: Tooltip(
        message: context.l10n.libraryDragToMoveHint,
        child: Padding(
          padding: EdgeInsets.all(compact ? 1 : 3),
          child: Icon(
            Icons.drag_indicator,
            size: compact ? 16 : 18,
            color: OrbitColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Future<void> _moveDragged(String draggedId, NodeRow folder) async {
    final l10n = context.l10n;
    final messenger = _messenger;
    try {
      await ref.read(vaultServiceProvider).move(draggedId, folder.id);
      HapticFeedback.selectionClick();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryMovedToFolder(folder.name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryMoveFailed)),
      );
    }
  }

  Widget _leadingTile(NodeRow row, bool folder, {double size = 44}) {
    if (folder || !isThumbnailImageName(row.name)) {
      return TypeTile(name: row.name, folder: folder, size: size);
    }
    final service = ref.read(vaultServiceProvider);
    return ThumbnailImage(
      nodeId: row.id,
      name: row.name,
      size: size,
      loadThumbnail: service.thumbnailEntryFor,
    );
  }

  Widget _rowMenu(NodeRow row) {
    final l10n = context.l10n;
    return IconButton(
      key: ValueKey('menu-${row.id}'),
      tooltip: l10n.libraryMoreActionsTooltip(row.name),
      icon: const Icon(Icons.more_vert, size: 20),
      onPressed: () => _openActions(row),
    );
  }

  Future<void> _openActions(NodeRow row) async {
    await openNodeActionSheet(
      context: context,
      ref: ref,
      messenger: _messenger,
      row: row,
      size: _sizes[row.id],
      itemCount: _counts[row.id],
      archiveParentId: _folderParentId,
      loadThumbnail: ref.read(vaultServiceProvider).thumbnailEntryFor,
    );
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

  void _toggleSelectAll() {
    final visible = _displayRows();
    final allSelected = visible.isNotEmpty &&
        visible.every((row) => _selected.contains(row.id));
    setState(() {
      if (allSelected) {
        _selected.clear();
      } else {
        _selected.addAll([for (final row in visible) row.id]);
      }
    });
  }

  List<NodeRow> _selectedRows() => [
        for (final row in _rows)
          if (_selected.contains(row.id) && !_hiddenIds.contains(row.id)) row,
      ];

  List<SelectionAction> _selectionActions(BuildContext context) {
    final l10n = context.l10n;
    final rows = _selectedRows();
    final single = rows.length == 1;
    final allFavorite =
        rows.isNotEmpty && rows.every((row) => _favoriteIds.contains(row.id));
    return [
      if (single)
        SelectionAction(
          key: const ValueKey('selection-details'),
          icon: Icons.info_outline,
          label: l10n.actionDetails,
          onTap: _showSelectionDetails,
        ),
      if (single && rows.first.kind == NodeKind.fileNode.index)
        SelectionAction(
          key: const ValueKey('selection-save-copy'),
          icon: Icons.download_outlined,
          label: l10n.librarySaveCopy,
          onTap: _saveSelectionCopy,
        ),
      SelectionAction(
        key: const ValueKey('selection-move'),
        icon: Icons.drive_file_move_outlined,
        label: l10n.actionMove,
        onTap: () => _moveSelection(moving: true),
      ),
      SelectionAction(
        key: const ValueKey('selection-copy'),
        icon: Icons.copy_outlined,
        label: l10n.actionCopy,
        onTap: () => _moveSelection(moving: false),
      ),
      SelectionAction(
        key: const ValueKey('selection-rename'),
        icon: Icons.edit_outlined,
        label: l10n.actionRename,
        onTap: _renameSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-share'),
        icon: Icons.ios_share_rounded,
        label: l10n.actionShare,
        onTap: _shareSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-favorite'),
        icon: allFavorite ? Icons.star_rounded : Icons.star_border_rounded,
        label: l10n.actionFavorite,
        onTap: () => _favoriteSelection(allFavorite),
      ),
      SelectionAction(
        key: const ValueKey('selection-hide'),
        icon: Icons.visibility_off_outlined,
        label: l10n.actionHide,
        onTap: _hideSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-compress'),
        icon: Icons.archive_outlined,
        label: l10n.actionCompress,
        onTap: _compressSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-delete'),
        icon: Icons.delete_outline,
        label: l10n.actionDelete,
        danger: true,
        onTap: _deleteSelection,
      ),
    ];
  }

  Future<void> _moveSelection({required bool moving}) async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final outcome = await Navigator.of(context).push<MoveCopyOutcome>(
      MaterialPageRoute(
        builder: (_) => MoveCopyPicker(
          nodeIds: [for (final row in rows) row.id],
          moving: moving,
        ),
      ),
    );
    if (!mounted || outcome == null) return;
    _messenger.removeCurrentSnackBar();
    _messenger.showSnackBar(SnackBar(content: Text(outcome.message)));
    if (outcome.success) _endSelection();
  }

  Future<void> _renameSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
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

  Future<void> _shareSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await shareNodes(context, ref, _messenger, rows);
    if (ok && mounted) _endSelection();
  }

  Future<void> _saveSelectionCopy() async {
    final rows = _selectedRows();
    if (rows.length != 1) return;
    await saveCopyNode(context, ref, _messenger, rows.single);
  }

  Future<void> _showSelectionDetails() async {
    final rows = _selectedRows();
    if (rows.length != 1) return;
    final row = rows.single;
    final location = await locationForParent(ref, row.parentId, context.l10n);
    if (!mounted) return;
    showDetailsSheet(
      context,
      row: row,
      size: _sizes[row.id],
      itemCount: _counts[row.id],
      location: location,
    );
  }

  Future<void> _favoriteSelection(bool allFavorite) async {
    final rows = _selectedRows();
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

  Future<void> _hideSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await hideNodes(ref, _messenger, rows, context.l10n);
    if (ok && mounted) _endSelection();
  }

  Future<void> _compressSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await compressNodes(
      ref,
      _messenger,
      rows,
      context.l10n,
      parentId: _folderParentId,
    );
    if (ok && mounted) _endSelection();
  }

  Future<void> _deleteSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await deleteNodes(context, ref, _messenger, rows);
    if (ok && mounted) _endSelection();
  }

  String _subtitle(
    NodeRow row,
    bool folder,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final l10n = context.l10n;
    if (folder) {
      final count = counts[row.id];
      if (count == null) return l10n.commonFolder;
      return l10n.itemsCount(count);
    }
    final size = sizes[row.id];
    final date = relativeDate(row.updatedPhysical, l10n: l10n);
    return size == null ? date : '${formatBytes(size)} · $date';
  }

  void _openRow(NodeRow row) {
    HapticFeedback.selectionClick();
    if (_selecting) {
      _toggleSelected(row);
      return;
    }
    if (row.kind == NodeKind.folder.index) {
      final path = ref.read(libraryPathProvider);
      ref.read(libraryPathProvider.notifier).state = [
        ...path,
        FolderCrumb(id: row.id, name: row.name),
      ];
    } else {
      _openFile(row);
    }
  }

  void _jumpTo(List<FolderCrumb> path, int index) {
    if (index >= path.length) return;
    if (_selecting) _endSelection();
    ref.read(libraryPathProvider.notifier).state = path.sublist(0, index);
  }

  Future<void> _openFolderById(String folderId) async {
    if (_selecting) _endSelection();
    final entries = await liveFolderPath(ref.read(databaseProvider), folderId);
    if (!mounted) return;
    if (entries.isEmpty) {
      _messenger.showSnackBar(
        SnackBar(content: Text(context.l10n.libraryFolderUnavailable)),
      );
      return;
    }
    ref.read(libraryPathProvider.notifier).state = [
      for (final entry in entries) FolderCrumb(id: entry.id, name: entry.name),
    ];
  }

  void _goRoot() {
    if (_selecting) _endSelection();
    ref.read(libraryPathProvider.notifier).state = const [];
  }

  void _openQuickNode(NodeRow node) {
    if (_selecting) _endSelection();
    HapticFeedback.selectionClick();
    if (node.kind == NodeKind.folder.index) {
      _openFolderById(node.id);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ViewerScreen(
          nodeId: node.id,
          name: node.name,
        ),
      ),
    );
  }

  void _openHiddenItems() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const HiddenItemsScreen()),
    );
  }

  void _openStorage() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const StorageScreen()),
    );
  }

  void _openTags() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const TagsScreen()),
    );
  }

  void _openCategory(FileFilter filter) {
    if (_selecting) _endSelection();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CategoryScreen(filter: filter),
      ),
    );
  }

  void _openFile(NodeRow row) {
    final images = [
      for (final candidate in _displayRows())
        if (candidate.kind == NodeKind.fileNode.index &&
            isThumbnailImageName(candidate.name))
          GalleryEntry(nodeId: candidate.id, name: candidate.name),
    ];
    final index = images.indexWhere((entry) => entry.nodeId == row.id);
    final gallery = index < 0 ? null : images;
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: gallery,
          initialIndex: index < 0 ? 0 : index,
        ),
      ),
    );
  }

  Future<void> _openSearch() async {
    final folder = await Navigator.of(context).push<NodeRow>(
      MaterialPageRoute(builder: (context) => const SearchScreen()),
    );
    if (folder == null || !mounted) return;
    await revealFolder(ref, folder.id);
  }

  void _openRewind() {
    final path = ref.read(libraryPathProvider);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => RewindScreen(
          folderId: path.isEmpty ? null : path.last.id,
          folderName: path.isEmpty ? context.l10n.tabLibrary : path.last.name,
        ),
      ),
    );
  }

  Future<void> _importFile() async {
    if (_staging) return;
    final l10n = context.l10n;
    setState(() => _staging = true);
    try {
      List<PickedDocument>? native;
      try {
        native = await ref.read(orbitPickerProvider).pick();
      } on MissingPluginException {
        native = null;
      } on PlatformException {
        if (mounted) {
          _messenger.showSnackBar(
            SnackBar(content: Text(l10n.libraryFilePickerFailed)),
          );
        }
        return;
      }
      if (!mounted) return;
      if (native != null) {
        await _enqueueNativeDocuments(native, l10n);
        return;
      }
      FilePickerResult? result;
      try {
        result = await FilePicker.platform.pickFiles(
          withData: false,
          allowMultiple: true,
        );
      } on Object {
        if (mounted) {
          _messenger.showSnackBar(
            SnackBar(content: Text(l10n.libraryFilePickerFailed)),
          );
        }
        return;
      }
      if (!mounted) return;
      await _enqueuePickedFiles(result, l10n);
    } finally {
      if (mounted) setState(() => _staging = false);
    }
  }

  Future<void> _enqueueNativeDocuments(
    List<PickedDocument> documents,
    AppLocalizations l10n,
  ) async {
    if (documents.isEmpty) return;
    final path = ref.read(libraryPathProvider);
    final parentId = path.isEmpty ? null : path.last.id;
    final messenger = _messenger;
    final queue = ref.read(transferQueueProvider);
    var added = 0;
    String? firstFailure;
    for (final document in documents) {
      try {
        final stagedPath = document.stagedPath;
        if (stagedPath != null) {
          await queue.enqueueUpload(
            parentId: parentId,
            name: document.name,
            source: File(stagedPath),
            stageInBackground: true,
            moveSource: true,
          );
        } else {
          await queue.enqueuePickedUri(
            parentId: parentId,
            name: document.name,
            uri: document.uri,
            size: document.size,
          );
        }
        added++;
      } on VaultServiceException catch (error) {
        firstFailure ??= error.message;
      } on StateError catch (error) {
        firstFailure ??= error.message.toString();
      } on Object {
        firstFailure ??= l10n.shareAddFailed;
      }
    }
    _finishImport(added, documents.length, firstFailure, messenger, l10n);
  }

  Future<void> _enqueuePickedFiles(
    FilePickerResult? result,
    AppLocalizations l10n,
  ) async {
    final picked = [
      for (final file in result?.files ?? const <PlatformFile>[])
        if (file.path != null) file,
    ];
    if (picked.isEmpty) {
      if (result != null && result.files.isNotEmpty) {
        _messenger.showSnackBar(
          SnackBar(content: Text(l10n.libraryCouldNotReadFile)),
        );
      }
      return;
    }
    final path = ref.read(libraryPathProvider);
    final parentId = path.isEmpty ? null : path.last.id;
    final messenger = _messenger;
    final queue = ref.read(transferQueueProvider);
    var added = 0;
    String? firstFailure;
    for (final file in picked) {
      try {
        await queue.enqueueUpload(
          parentId: parentId,
          name: file.name,
          source: File(file.path!),
          stageInBackground: true,
          moveSource: true,
        );
        added++;
      } on VaultServiceException catch (error) {
        firstFailure ??= error.message;
      } on StateError catch (error) {
        firstFailure ??= error.message.toString();
      } on Object {
        firstFailure ??= l10n.shareAddFailed;
      }
    }
    _finishImport(added, picked.length, firstFailure, messenger, l10n);
  }

  void _finishImport(
    int added,
    int total,
    String? firstFailure,
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
  ) {
    if (!mounted) return;
    if (added == 0) {
      messenger.showSnackBar(
        _importFailed(firstFailure ?? l10n.shareAddFailed, l10n),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    final message = added == 1
        ? l10n.addedToTransfers
        : added == total
            ? l10n.libraryAddedFiles(added)
            : l10n.libraryAddedSomeFiles(added, total);
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: l10n.actionView,
          onPressed: () {
            ref.read(transfersOpenProvider.notifier).state = true;
          },
        ),
      ),
    );
    if (firstFailure != null && mounted) {
      messenger.showSnackBar(_importFailed(firstFailure, l10n));
    }
  }

  SnackBar _importFailed(String message, AppLocalizations l10n) {
    return SnackBar(
      content: Text(message.isEmpty ? l10n.shareAddFailed : message),
      action: SnackBarAction(label: l10n.actionOk, onPressed: () {}),
    );
  }

  Future<void> _newFolder() async {
    final l10n = context.l10n;
    var name = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.libraryNewFolder),
        content: TextField(
          key: const ValueKey('new-folder-field'),
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: l10n.libraryFolderNameLabel),
          onChanged: (value) => name = value,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('new-folder-create'),
            onPressed: () => Navigator.of(dialogContext).pop(name),
            child: Text(l10n.actionCreate),
          ),
        ],
      ),
    );
    if (entered == null || entered.trim().isEmpty || !mounted) return;
    final path = ref.read(libraryPathProvider);
    final messenger = _messenger;
    try {
      await ref.read(vaultServiceProvider).createFolder(
            path.isEmpty ? null : path.last.id,
            entered,
          );
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryFolderCreated)),
      );
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryFolderCreateFailed)),
      );
    }
  }
}
