import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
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
import '../ui/orbit_feedback.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../vault/vault_service.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'category_screen.dart';
import 'favorites_screen.dart';
import 'hidden_items_screen.dart';
import 'library_file_actions.dart';
import 'library_sidebar.dart';
import 'library_view_store.dart';
import 'move_copy_picker.dart';
import 'recent_screen.dart' show nodeHiddenIdsProvider;
import 'rewind_screen.dart';
import 'selection_bar.dart';
import 'storage_screen.dart';
import 'tags_screen.dart';

enum _LibraryAction {
  newFolder,
  rewind,
  hidden,
  favorites,
  storage,
  tags,
  health,
}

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
  StreamSubscription<List<NodeRow>>? _recentNodesSub;
  List<String> _recentNodesIds = const [];
  var _staging = false;
  var _grid = false;
  var _sortField = LibrarySortField.defaultOrder;
  var _ascending = true;
  var _foldersFirst = true;
  var _typeFilter = FileFilter.all;
  List<String> _recentFolderIds = const [];
  Set<String> _favoriteIds = const {};
  Set<String> _hiddenIds = const {};
  Map<String, NodeRow> _recentNodes = const {};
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
  var _summaryFailed = false;
  LibrarySummary? _summary;
  final Set<String> _movingIds = {};
  final Set<String> _openingActionIds = {};
  Key? _selectionBusyKey;
  late final ThumbnailLoader _loadThumbnail;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  void _toast(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    double bottomOffset = 0,
  }) {
    if (!mounted) return;
    OrbitToast.showOn(
      _messengerKey.currentState,
      message,
      actionLabel: actionLabel,
      onAction: onAction,
      bottomOffset: bottomOffset,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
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
    final path = ref.read(libraryPathProvider);
    _startFolder(path.isEmpty ? null : path.last.id, notify: false);
    unawaited(_restoreSettings());
  }

  @override
  void dispose() {
    _firstPageSub?.cancel();
    _favoriteIdsSub?.cancel();
    _hiddenIdsSub?.cancel();
    _recentNodesSub?.cancel();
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
    _resubscribeRecentNodes();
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

  List<FolderPathEntry> _recentFolders() {
    final result = <FolderPathEntry>[];
    for (final id in _recentFolderIds) {
      final node = _recentNodes[id];
      if (node == null ||
          node.deletedPhysical != null ||
          node.kind != NodeKind.folder.index) {
        continue;
      }
      result.add(FolderPathEntry(id: node.id, name: node.name));
    }
    return result;
  }

  void _resubscribeRecentNodes() {
    if (listEquals(_recentFolderIds, _recentNodesIds)) return;
    _recentNodesIds = List.unmodifiable(_recentFolderIds);
    _recentNodesSub?.cancel();
    _recentNodesSub = null;
    if (_recentFolderIds.isEmpty) {
      _recentNodes = const {};
      return;
    }
    _recentNodesSub = ref
        .read(databaseProvider)
        .watchNodesByIds(_recentFolderIds)
        .listen((rows) {
      if (!mounted) return;
      final next = {for (final row in rows) row.id: row};
      if (mapEquals(_recentNodes, next)) return;
      setState(() => _recentNodes = next);
    });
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
    final recent = _recentFolders();
    final slivers = <Widget>[
      _header(context, path),
      if (path.isNotEmpty)
        SliverToBoxAdapter(child: _breadcrumbs(context, path)),
      if (path.isEmpty && !_selecting && ready.hasValue)
        ..._homeExtras(
          context,
          summary: _summary,
          fillHeight: visibleRows.isEmpty && _typeFilter == FileFilter.all,
        ),
      if (_rows.isNotEmpty || _typeFilter != FileFilter.all)
        SliverToBoxAdapter(child: _viewBar(context)),
      ..._content(
        context,
        ready: ready,
        rows: visibleRows,
        isRoot: path.isEmpty && !_selecting,
      ),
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
          bottomNavigationBar: AnimatedSwitcher(
            duration: orbitFade(context),
            transitionBuilder: (child, animation) {
              final offset = Tween<Offset>(
                begin: const Offset(0, 0.25),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              );
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(position: offset, child: child),
              );
            },
            child: _selecting
                ? FileSelectionBar(
                    actions: _selectionActions(context),
                    busyKey: _selectionBusyKey,
                  )
                : const SizedBox.shrink(),
          ),
          body: SafeArea(
            top: false,
            child: wide
                ? Row(
                    children: [
                      LibrarySidebar(
                        recentFolders: recent,
                        currentFolderId: _folderParentId,
                        onOpenFolder: _openFolderById,
                        onOpenFavorites: _openFavorites,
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
        FloatingActionButton.small(
          key: const ValueKey('new-folder-fab'),
          heroTag: 'library-new-folder',
          tooltip: l10n.libraryNewFolder,
          backgroundColor: OrbitColors.surfaceRaised,
          foregroundColor: OrbitColors.accent,
          elevation: 0,
          focusElevation: 0,
          hoverElevation: 0,
          highlightElevation: 0,
          onPressed: _newFolder,
          child: const Icon(Icons.create_new_folder_outlined, size: 20),
        ),
        const SizedBox(height: OrbitSpacing.two),
        FloatingActionButton.extended(
          key: const ValueKey('import-fab'),
          heroTag: 'library-import',
          tooltip: l10n.libraryImportTooltip,
          extendedPadding: const EdgeInsets.symmetric(horizontal: 14),
          extendedIconLabelSpacing: 6,
          onPressed: _staging ? null : _importFile,
          icon: _staging
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: OrbitColors.onAccent,
                  ),
                )
              : const Icon(Icons.add_rounded, size: 20),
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
      _selectionBusyKey = null;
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
    _resubscribeRecentNodes();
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
    _summaryFailed = false;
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
      setState(() {
        _summary = summary;
        _summaryFailed = false;
      });
    } on Object {
      if (!mounted || generation != _folderGeneration) return;
      setState(() => _summaryFailed = true);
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
    final isRoot = path.isEmpty && !_selecting;
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 56,
      backgroundColor: OrbitColors.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(
          color: OrbitColors.background,
          border: Border(
            bottom: BorderSide(color: OrbitColors.hairline.withOpacity(0.6)),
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
          : path.isEmpty
              ? null
              : IconButton(
                  tooltip: l10n.actionBack,
                  onPressed: () => _jumpTo(path, path.length - 1),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
      titleSpacing: path.isEmpty && !_selecting ? OrbitSpacing.page : 0,
      title: isRoot
          ? const SizedBox.shrink()
          : Semantics(
              identifier: 'library-title',
              header: true,
              child: Text(
                title,
                key: const ValueKey('library-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
      actions: [
        if (_selecting) ...[
          TextButton(
            key: const ValueKey('selection-select-all'),
            onPressed: _toggleSelectAll,
            child: Text(
              allSelected ? l10n.actionClearAll : l10n.actionSelectAll,
            ),
          ),
          const SizedBox(width: OrbitSpacing.two),
        ] else ...[
          const TransfersButton(),
          MergeSemantics(
            child: Semantics(
              identifier: 'library-more',
              label: l10n.libraryOptionsTooltip,
              button: true,
              child: PopupMenuButton<_LibraryAction>(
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
                  PopupMenuItem(
                    key: const ValueKey('library-menu-health'),
                    value: _LibraryAction.health,
                    child: Row(
                      children: [
                        const Icon(Icons.health_and_safety_outlined, size: 20),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            l10n.settingsHealthTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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
        _openFavorites();
      case _LibraryAction.storage:
        _openStorage();
      case _LibraryAction.tags:
        _openTags();
      case _LibraryAction.health:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) => const HealthScreen(),
          ),
        );
    }
  }

  List<Widget> _homeExtras(
    BuildContext context, {
    required LibrarySummary? summary,
    bool fillHeight = false,
  }) {
    final recent = SliverToBoxAdapter(child: _recentSection(context));
    if (summary == null && !_summaryFailed) {
      return [
        recent,
        SliverToBoxAdapter(child: _homeSummarySkeleton(context)),
      ];
    }
    final effective = summary ??
        const LibrarySummary(
          files: 0,
          folders: 0,
          images: 0,
          videos: 0,
          audio: 0,
          documents: 0,
          apps: 0,
          imagesBytes: 0,
          videosBytes: 0,
          audioBytes: 0,
          documentsBytes: 0,
          otherBytes: 0,
          appsBytes: 0,
        );
    final categories = _categoryStrip(context, effective);
    final collections = _collectionsSection(context);
    if (!fillHeight) {
      return [
        recent,
        SliverToBoxAdapter(child: categories),
        SliverToBoxAdapter(child: collections),
      ];
    }
    final freeHeight = MediaQuery.sizeOf(context).height - 796;
    final sectionGap = (freeHeight / 2).clamp(0.0, 120.0).toDouble();
    return [
      recent,
      SliverToBoxAdapter(child: SizedBox(height: sectionGap)),
      SliverToBoxAdapter(child: categories),
      SliverToBoxAdapter(child: SizedBox(height: sectionGap)),
      SliverToBoxAdapter(child: collections),
    ];
  }

  Widget _homeSummarySkeleton(BuildContext context) {
    return const ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          OrbitSpacing.page,
          OrbitSpacing.three,
          OrbitSpacing.page,
          OrbitSpacing.three,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OrbitSkeleton(width: 160, height: 20),
            SizedBox(height: OrbitSpacing.three),
            OrbitSkeleton(height: 64, radius: 20),
            SizedBox(height: OrbitSpacing.three),
            OrbitSkeleton(height: 64, radius: 20),
          ],
        ),
      ),
    );
  }

  Widget _homeSectionHeader(
    BuildContext context,
    String title, {
    VoidCallback? onViewAll,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        OrbitSpacing.three,
        OrbitSpacing.page,
        OrbitSpacing.two,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (onViewAll != null)
            TextButton(
              key: const ValueKey('home-recent-view-all'),
              onPressed: onViewAll,
              child: Text(context.l10n.homeViewAll),
            ),
        ],
      ),
    );
  }

  Widget _recentSection(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final files = ref.watch(recentFilesProvider);
    final hidden =
        ref.watch(nodeHiddenIdsProvider).valueOrNull ?? const <String>{};
    final loaded = files.valueOrNull ?? const <NodeRow>[];
    final rows = [
      for (final row in loaded)
        if (!hidden.contains(row.id)) row,
    ].take(8).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _homeSectionHeader(
            context,
            l10n.tabRecent,
            // Recent is tab 1 in the shell.
            onViewAll: () => ref.read(selectedTabProvider.notifier).state = 1,
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.page,
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 120),
                padding: const EdgeInsets.all(OrbitSpacing.four),
                decoration: BoxDecoration(
                  color: OrbitColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(OrbitRadii.large),
                  border: Border.all(color: OrbitColors.hairline),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_outlined,
                      size: 28,
                      color: OrbitColors.accent,
                    ),
                    const SizedBox(width: OrbitSpacing.three),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.recentEmptyTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.recentEmptyBody,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: OrbitColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: OrbitSpacing.page),
              child: Row(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const SizedBox(width: OrbitSpacing.three),
                    _recentCard(context, rows[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _recentCard(BuildContext context, NodeRow row) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final visual = fileVisual(row.name);
    const radius = BorderRadius.all(Radius.circular(24));
    return OrbitPressable(
      key: ValueKey('home-recent-${row.id}'),
      borderRadius: radius,
      semanticLabel: row.name,
      onTap: () => _openFile(row),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: 170,
          height: 210,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: OrbitColors.surface),
              ExcludeSemantics(
                child: ThumbnailImage(
                  nodeId: row.id,
                  name: row.name,
                  width: 170,
                  height: 210,
                  borderRadius: OrbitRadii.large,
                  loadThumbnail: _loadThumbnail,
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 96,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0xB3000000),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: OrbitSpacing.three,
                right: OrbitSpacing.three,
                bottom: OrbitSpacing.three,
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            visual.icon,
                            size: 14,
                            color: Colors.white70,
                          ),
                          const SizedBox(width: OrbitSpacing.one),
                          Flexible(
                            child: Text(
                              relativeDate(row.updatedPhysical, l10n: l10n),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wideCardGrid(List<Widget> Function(double cardWidth) buildCards) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.page),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = OrbitSpacing.three;
          final columns = constraints.maxWidth >= 552 ? 4 : 2;
          final cardWidth =
              (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: buildCards(cardWidth),
          );
        },
      ),
    );
  }

  Widget _wideRowCard({
    required Key key,
    required double width,
    required IconData icon,
    required Color iconColor,
    required String label,
    String? subtitle,
    String? trailing,
    required String semanticLabel,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    const radius = BorderRadius.all(Radius.circular(20));
    return SizedBox(
      width: width,
      child: OrbitPressable(
        key: key,
        borderRadius: radius,
        semanticLabel: semanticLabel,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.four,
            vertical: OrbitSpacing.two,
          ),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: radius,
            border: Border.all(color: OrbitColors.hairline),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Icon(icon, size: 24, color: iconColor),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: OrbitColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: OrbitSpacing.three),
                  Text(
                    trailing,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: OrbitColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryStrip(BuildContext context, LibrarySummary summary) {
    final l10n = context.l10n;

    Widget card(
      double cardWidth, {
      required String name,
      required IconData icon,
      required String label,
      required int count,
      required int bytes,
      required FileFilter filter,
      String? pageLabel,
    }) {
      return _wideRowCard(
        key: ValueKey('category-$name'),
        width: cardWidth,
        icon: icon,
        iconColor: filterTint(filter),
        label: label,
        subtitle: formatBytes(bytes),
        trailing: '$count',
        semanticLabel: l10n.libraryCategorySemantics(
          label,
          l10n.itemsCount(count),
          pageLabel ?? label,
        ),
        onTap: () => _openCategory(filter),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _homeSectionHeader(context, l10n.homeCategoriesTitle),
          _wideCardGrid(
            (cardWidth) => [
              card(
                cardWidth,
                name: 'images',
                icon: pinnedCategoryIcon(FileFilter.images),
                label: localizedFilterLabel(FileFilter.images, l10n),
                count: summary.images,
                bytes: summary.imagesBytes,
                filter: FileFilter.images,
              ),
              card(
                cardWidth,
                name: 'videos',
                icon: pinnedCategoryIcon(FileFilter.videos),
                label: localizedFilterLabel(FileFilter.videos, l10n),
                count: summary.videos,
                bytes: summary.videosBytes,
                filter: FileFilter.videos,
              ),
              // Apps is an .apk lens over Other until it gets its own
              // filter; the card still shows apk-only count and bytes.
              card(
                cardWidth,
                name: 'apps',
                icon: Icons.apps_outlined,
                label: l10n.homeCategoryApps,
                count: summary.apps,
                bytes: summary.appsBytes,
                filter: FileFilter.other,
                pageLabel: localizedFilterLabel(FileFilter.other, l10n),
              ),
              card(
                cardWidth,
                name: 'documents',
                icon: pinnedCategoryIcon(FileFilter.documents),
                label: localizedFilterLabel(FileFilter.documents, l10n),
                count: summary.documents,
                bytes: summary.documentsBytes,
                filter: FileFilter.documents,
              ),
              card(
                cardWidth,
                name: 'other',
                icon: pinnedCategoryIcon(FileFilter.other),
                label: localizedFilterLabel(FileFilter.other, l10n),
                count: summary.other,
                bytes: summary.otherBytes,
                filter: FileFilter.other,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _collectionsSection(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.three),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _homeSectionHeader(context, l10n.homeCollectionsTitle),
          _wideCardGrid(
            (cardWidth) => [
              _wideRowCard(
                key: const ValueKey('collection-favorites'),
                width: cardWidth,
                icon: Icons.star_outline_rounded,
                iconColor: OrbitColors.warning,
                label: l10n.favoritesTitle,
                semanticLabel: l10n.favoritesTitle,
                onTap: _openFavorites,
              ),
              _wideRowCard(
                key: const ValueKey('collection-safe-folder'),
                width: cardWidth,
                icon: Icons.lock_outline_rounded,
                iconColor: OrbitColors.accent,
                label: l10n.homeSafeFolder,
                semanticLabel: l10n.homeSafeFolder,
                onTap: () => _toast(l10n.homeSafeFolderSoon),
              ),
            ],
          ),
        ],
      ),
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
    required bool isRoot,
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
      return [SliverToBoxAdapter(child: _loadingSkeleton())];
    }
    if (_firstError) {
      return [message(l10n.libraryLoadFailed)];
    }
    if (_firstLoading) {
      return [SliverToBoxAdapter(child: _loadingSkeleton())];
    }
    if (rows.isEmpty) {
      // The root home sections above already explain the empty vault, so
      // the folder empty state only renders inside folders.
      if (isRoot) {
        return [const SliverToBoxAdapter(child: SizedBox.shrink())];
      }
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

  Widget _loadingSkeleton() {
    return ExcludeSemantics(
      child: Padding(
        key: const ValueKey('library-loading-skeleton'),
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.three,
          OrbitSpacing.two,
          OrbitSpacing.three,
          OrbitSpacing.four,
        ),
        child: Column(
          children: [
            for (var i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: OrbitSpacing.two,
                ),
                child: Row(
                  children: [
                    const OrbitSkeleton(
                      width: 44,
                      height: 44,
                      radius: OrbitRadii.tile,
                    ),
                    const SizedBox(width: OrbitSpacing.three),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OrbitSkeleton(
                            width: 150.0 + (i % 3) * 24,
                            height: 12,
                          ),
                          const SizedBox(height: OrbitSpacing.two),
                          const OrbitSkeleton(width: 96, height: 10),
                        ],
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

  Widget _busyIndicator(NodeRow row) {
    return Padding(
      padding: const EdgeInsets.all(OrbitSpacing.two),
      child: SizedBox(
        key: ValueKey('busy-${row.id}'),
        width: 18,
        height: 18,
        child: const CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final theme = Theme.of(context);
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    final busy =
        _movingIds.contains(row.id) || _openingActionIds.contains(row.id);
    final radius = BorderRadius.circular(OrbitRadii.large);
    Widget child = AnimatedContainer(
      duration: orbitFade(context),
      decoration: BoxDecoration(
        color: selected
            ? OrbitColors.accentSoft.withOpacity(0.85)
            : Colors.transparent,
        borderRadius: radius,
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.two,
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
                  _leadingTile(row, folder, size: 44),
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
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _subtitle(row, folder, counts, sizes),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (!_selecting && busy)
                    _busyIndicator(row)
                  else ...[
                    if (!_selecting) _dragHandle(row),
                    if (!_selecting) _rowMenu(row),
                  ],
                ],
              ),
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
    final theme = Theme.of(context);
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    final busy =
        _movingIds.contains(row.id) || _openingActionIds.contains(row.id);
    final radius = BorderRadius.circular(OrbitRadii.large);
    Widget child = AnimatedContainer(
      key: ValueKey('grid-${row.id}'),
      duration: orbitFade(context),
      decoration: BoxDecoration(
        color: selected
            ? OrbitColors.accentSoft.withOpacity(0.85)
            : OrbitColors.surfaceRaised,
        borderRadius: radius,
        border: Border.all(
          color: selected
              ? OrbitColors.accent
              : OrbitColors.hairline.withOpacity(0.55),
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
                          _leadingTile(row, folder, size: 48),
                          const Spacer(),
                          if (busy)
                            _busyIndicator(row)
                          else ...[
                            if (!_selecting && tileConstraints.maxWidth >= 126)
                              _dragHandle(row, compact: true),
                            if (!_selecting) _rowMenu(row),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: OrbitSpacing.two),
                    Text(
                      row.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const Spacer(),
                    Text(
                      _subtitle(row, folder, counts, sizes),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_selecting)
                Positioned(
                  top: 6,
                  left: 6,
                  child: IgnorePointer(
                    child: SizedBox(
                      key: ValueKey('select-check-${row.id}'),
                      width: 22,
                      height: 22,
                      child: AnimatedSwitcher(
                        duration: orbitFade(context),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                          scale: animation,
                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        ),
                        child: Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          key: ValueKey(selected),
                          color: selected
                              ? OrbitColors.accent
                              : OrbitColors.textSecondary,
                          size: 22,
                        ),
                      ),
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
            borderRadius: BorderRadius.circular(OrbitRadii.large),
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
      onDragStarted: () {
        HapticFeedback.selectionClick();
      },
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: BorderRadius.circular(OrbitRadii.small),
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
    if (_movingIds.contains(draggedId)) return;
    final l10n = context.l10n;
    setState(() {
      _movingIds.add(draggedId);
      _movingIds.add(folder.id);
    });
    try {
      await ref.read(vaultServiceProvider).move(draggedId, folder.id);
      if (!mounted) return;
      HapticFeedback.selectionClick();
      _toast(l10n.libraryMovedToFolder(folder.name));
    } on VaultServiceException catch (error) {
      if (!mounted) return;
      _toast(
        error.message.isEmpty ? l10n.libraryMoveFailed : error.message,
      );
    } on Object {
      if (!mounted) return;
      _toast(l10n.libraryMoveFailed);
    } finally {
      if (mounted) {
        setState(() {
          _movingIds.remove(draggedId);
          _movingIds.remove(folder.id);
        });
      }
    }
  }

  Widget _leadingTile(NodeRow row, bool folder, {double size = 44}) {
    if (folder) {
      return TypeTile(name: row.name, folder: true, size: size);
    }
    return FileTile(
      nodeId: row.id,
      name: row.name,
      size: size,
      loadThumbnail: _loadThumbnail,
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
      loadThumbnail: _loadThumbnail,
      onBusy: (busy) {
        if (!mounted) return;
        setState(() {
          if (busy) {
            _openingActionIds.add(row.id);
          } else {
            _openingActionIds.remove(row.id);
          }
        });
      },
    );
  }

  ValueChanged<bool> _selectionBusy(String name) {
    final key = ValueKey(name);
    return (busy) {
      if (!mounted) return;
      if (busy) {
        setState(() => _selectionBusyKey = key);
      } else if (_selectionBusyKey == key) {
        setState(() => _selectionBusyKey = null);
      }
    };
  }

  void _enterSelection(NodeRow row) {
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    _messengerKey.currentState?.removeCurrentSnackBar();
    setState(() {
      _selecting = true;
      _selected.add(row.id);
      _selectionBusyKey = null;
    });
  }

  void _endSelection() {
    if (!mounted) return;
    if (_selecting || _selected.isNotEmpty || _selectionBusyKey != null) {
      setState(() {
        _selecting = false;
        _selected.clear();
        _selectionBusyKey = null;
      });
    }
  }

  void _toggleSelected(NodeRow row) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.add(row.id)) _selected.remove(row.id);
    });
  }

  void _toggleSelectAll() {
    HapticFeedback.selectionClick();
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
    if (outcome.success) {
      _endSelection();
      _toast(outcome.message);
    } else {
      _toast(outcome.message, bottomOffset: OrbitToast.barClearance);
    }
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
        onBusy: _selectionBusy('selection-rename'),
        bottomOffset: OrbitToast.barClearance,
      );
      return;
    }
    final ok = await batchRenameNodes(
      context,
      ref,
      _messenger,
      rows,
      onBusy: _selectionBusy('selection-rename'),
      bottomOffset: OrbitToast.barClearance,
    );
    if (ok && mounted) _endSelection();
  }

  Future<void> _shareSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await shareNodes(
      context,
      ref,
      _messenger,
      rows,
      onBusy: _selectionBusy('selection-share'),
      bottomOffset: OrbitToast.barClearance,
    );
    if (ok && mounted) _endSelection();
  }

  Future<void> _saveSelectionCopy() async {
    final rows = _selectedRows();
    if (rows.length != 1) return;
    await saveCopyNode(
      context,
      ref,
      _messenger,
      rows.single,
      onBusy: _selectionBusy('selection-save-copy'),
      bottomOffset: OrbitToast.barClearance,
    );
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
      loadThumbnail: _loadThumbnail,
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
      onBusy: _selectionBusy('selection-favorite'),
      bottomOffset: OrbitToast.barClearance,
    );
    if (mounted) _endSelection();
  }

  Future<void> _hideSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await hideNodes(
      ref,
      _messenger,
      rows,
      context.l10n,
      onBusy: _selectionBusy('selection-hide'),
      bottomOffset: OrbitToast.barClearance,
    );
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
      onBusy: _selectionBusy('selection-compress'),
      bottomOffset: OrbitToast.barClearance,
    );
    if (ok && mounted) _endSelection();
  }

  Future<void> _deleteSelection() async {
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    final ok = await deleteNodes(
      context,
      ref,
      _messenger,
      rows,
      onBusy: _selectionBusy('selection-delete'),
      bottomOffset: OrbitToast.barClearance,
    );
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
    if (_selecting) {
      _toggleSelected(row);
      return;
    }
    HapticFeedback.selectionClick();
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
      _toast(context.l10n.libraryFolderUnavailable);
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

  Future<void> _openFavorites() async {
    if (_selecting) _endSelection();
    final folderId = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (context) => const FavoritesScreen()),
    );
    if (!mounted || folderId == null) return;
    await _openFolderById(folderId);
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
        if (mounted) _toast(l10n.libraryFilePickerFailed);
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
        if (mounted) _toast(l10n.libraryFilePickerFailed);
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
    _finishImport(added, documents.length, firstFailure, l10n);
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
        _toast(l10n.libraryCouldNotReadFile);
      }
      return;
    }
    final path = ref.read(libraryPathProvider);
    final parentId = path.isEmpty ? null : path.last.id;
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
    _finishImport(added, picked.length, firstFailure, l10n);
  }

  void _finishImport(
    int added,
    int total,
    String? firstFailure,
    AppLocalizations l10n,
  ) {
    if (!mounted) return;
    if (added == 0) {
      _toast(
        firstFailure == null || firstFailure.isEmpty
            ? l10n.shareAddFailed
            : firstFailure,
      );
      return;
    }
    HapticFeedback.mediumImpact();
    final message = added == 1
        ? l10n.addedToTransfers
        : added == total
            ? l10n.libraryAddedFiles(added)
            : l10n.libraryAddedSomeFiles(added, total);
    _toast(
      message,
      actionLabel: l10n.actionView,
      onAction: () {
        ref.read(transfersOpenProvider.notifier).state = true;
      },
    );
    if (firstFailure != null) {
      _toast(
        firstFailure.isEmpty ? l10n.shareAddFailed : firstFailure,
      );
    }
  }

  Future<void> _newFolder() async {
    final l10n = context.l10n;
    final path = ref.read(libraryPathProvider);
    final parentId = path.isEmpty ? null : path.last.id;
    final created = await showNewFolderDialog(
      context: context,
      onCreate: (name) =>
          ref.read(vaultServiceProvider).createFolder(parentId, name),
    );
    if (!created || !mounted) return;
    _toast(l10n.libraryFolderCreated);
  }
}
