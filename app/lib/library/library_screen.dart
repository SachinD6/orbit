import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../db/database.dart';
import '../health/health_screen.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../sharing/orbit_picker.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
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
import 'search_screen.dart';
import 'selection_bar.dart';
import 'storage_screen.dart';
import 'tags_screen.dart';
import 'trash_screen.dart';

enum _LibraryAction {
  newFolder,
  rewind,
  hidden,
  favorites,
  trash,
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

int _compareUtf8Binary(String a, String b) {
  if (a == b) return 0;
  final aBytes = utf8.encode(a);
  final bBytes = utf8.encode(b);
  final minLen = math.min(aBytes.length, bBytes.length);
  for (var i = 0; i < minLen; i++) {
    final diff = aBytes[i] - bBytes[i];
    if (diff != 0) return diff;
  }
  return aBytes.length - bBytes.length;
}

int _compareChildRows(NodeRow a, NodeRow b) {
  final byKind = a.kind.compareTo(b.kind);
  if (byKind != 0) return byKind;
  final byName = _compareUtf8Binary(a.name, b.name);
  if (byName != 0) return byName;
  return _compareUtf8Binary(a.id, b.id);
}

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
  var _tailRevalidationGeneration = 0;
  var _tailRevalidationInFlight = false;
  ({
    int folderGeneration,
    int firstGeneration,
    int tailGeneration,
    String? parentId,
    List<ChildPageEntry> firstPage,
    String cursor,
    int limit,
    int expectedRowCount,
  })? _pendingTailRevalidation;
  var _summaryFailed = false;
  var _summaryInFlight = false;
  var _summaryPending = false;
  Set<String> _firstPageIds = const {};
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
    final isRoot = path.isEmpty && !_selecting;
    final slivers = <Widget>[
      _header(context, path, visibleRows),
      if (isRoot) SliverToBoxAdapter(child: _homeSearchPill(context)),
      if (path.isNotEmpty)
        SliverToBoxAdapter(child: _breadcrumbs(context, path)),
      if (isRoot && ready.hasValue) ..._homeExtras(context, summary: _summary),
      if (_rows.isNotEmpty || _typeFilter != FileFilter.all)
        SliverToBoxAdapter(child: _viewBar(context, isRoot: isRoot)),
      ..._content(
        context,
        ready: ready,
        rows: visibleRows,
        isRoot: isRoot,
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
          floatingActionButton:
              _selecting || isRoot ? null : _subfolderFabBar(context),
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

  Widget _subfolderFabBar(BuildContext context) {
    final l10n = context.l10n;
    final softShadow = [
      BoxShadow(
        color: Colors.black.withOpacity(OrbitColors.isDark ? 0.34 : 0.14),
        blurRadius: 16,
        offset: const Offset(0, 6),
      ),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: softShadow,
            ),
            child: FloatingActionButton.small(
              key: const ValueKey('new-folder-fab'),
              heroTag: 'library-new-folder',
              tooltip: l10n.libraryNewFolder,
              backgroundColor: OrbitColors.accentSoft,
              foregroundColor: OrbitColors.accent,
              elevation: 0,
              focusElevation: 0,
              hoverElevation: 0,
              highlightElevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              onPressed: _newFolder,
              child: const OrbitIcon(OrbitGlyph.folderPlus, size: 20),
            ),
          ),
        ),
        const SizedBox(width: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(OrbitRadii.full),
            boxShadow: [
              BoxShadow(
                color: OrbitColors.accent
                    .withOpacity(OrbitColors.isDark ? 0.24 : 0.28),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: FloatingActionButton.extended(
            key: const ValueKey('import-fab'),
            heroTag: 'library-import',
            tooltip: l10n.libraryImportTooltip,
            backgroundColor: OrbitColors.accent,
            foregroundColor: OrbitColors.onAccent,
            elevation: 0,
            focusElevation: 0,
            hoverElevation: 0,
            highlightElevation: 0,
            shape: const StadiumBorder(),
            extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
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
                : const OrbitIcon(OrbitGlyph.add, size: 20),
            label: Text(l10n.libraryImport),
          ),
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
    _tailRevalidationGeneration++;
    _pendingTailRevalidation = null;
    _rows = const [];
    _counts = const {};
    _sizes = const {};
    _summary = null;
    _summaryFailed = false;
    _summaryPending = false;
    _firstPageIds = const {};
    _firstLoading = true;
    _firstError = false;
    _moreLoading = false;
    _moreError = false;
    _hasMore = false;
  }

  void _applyFirstPage(List<ChildPageEntry> page) {
    _firstPageGeneration++;
    _tailRevalidationGeneration++;
    final pageRows = [for (final entry in page) entry.row];
    final pageIds = {for (final row in pageRows) row.id};
    final previousFirstPageIds = _firstPageIds;
    final hasMore = page.length >= _pageSize;
    final preserved = <NodeRow>[];
    if (hasMore && pageRows.isNotEmpty) {
      final seen = <String>{...pageIds};
      final lastRow = pageRows.last;
      for (final row in _rows) {
        if (!seen.add(row.id)) continue;
        if (previousFirstPageIds.contains(row.id) &&
            _compareChildRows(row, lastRow) <= 0) {
          continue;
        }
        preserved.add(row);
      }
    }
    final rows = [...pageRows, ...preserved];
    if (preserved.isNotEmpty) rows.sort(_compareChildRows);
    setState(() {
      final previousCounts = _counts;
      final previousSizes = _sizes;
      _rows = rows;
      _counts = {
        for (final entry in page)
          if (entry.childCount != null) entry.row.id: entry.childCount!,
        for (final row in preserved)
          if (previousCounts[row.id] != null) row.id: previousCounts[row.id]!,
      };
      _sizes = {
        for (final entry in page)
          if (entry.size != null) entry.row.id: entry.size!,
        for (final row in preserved)
          if (previousSizes[row.id] != null) row.id: previousSizes[row.id]!,
      };
      _firstPageIds = pageIds;
      _hasMore = hasMore;
      _firstLoading = false;
      _firstError = false;
      _moreLoading = false;
      _moreError = false;
    });
    if (preserved.isNotEmpty && pageRows.isNotEmpty) {
      _scheduleTailRevalidation(
        folderGeneration: _folderGeneration,
        firstGeneration: _firstPageGeneration,
        tailGeneration: _tailRevalidationGeneration,
        parentId: _folderParentId,
        firstPage: page,
        cursor: childrenPageCursorOf(pageRows.last),
        limit: preserved.length,
        expectedRowCount: rows.length,
      );
    } else {
      _pendingTailRevalidation = null;
    }
    if (_folderParentId == null) _loadSummary();
    _scheduleScrollRestore();
  }

  void _scheduleTailRevalidation({
    required int folderGeneration,
    required int firstGeneration,
    required int tailGeneration,
    required String? parentId,
    required List<ChildPageEntry> firstPage,
    required String cursor,
    required int limit,
    required int expectedRowCount,
  }) {
    _pendingTailRevalidation = (
      folderGeneration: folderGeneration,
      firstGeneration: firstGeneration,
      tailGeneration: tailGeneration,
      parentId: parentId,
      firstPage: firstPage,
      cursor: cursor,
      limit: limit,
      expectedRowCount: expectedRowCount,
    );
    if (_tailRevalidationInFlight) return;
    _tailRevalidationInFlight = true;
    unawaited(_drainTailRevalidations());
  }

  Future<void> _drainTailRevalidations() async {
    try {
      while (_pendingTailRevalidation != null) {
        final request = _pendingTailRevalidation!;
        _pendingTailRevalidation = null;
        if (!mounted ||
            request.folderGeneration != _folderGeneration ||
            request.firstGeneration != _firstPageGeneration ||
            request.tailGeneration != _tailRevalidationGeneration) {
          continue;
        }
        List<ChildPageEntry> tail;
        try {
          tail = await ref.read(databaseProvider).childrenPageWithMeta(
                request.parentId,
                limit: request.limit,
                afterKindNameId: request.cursor,
              );
        } on Object {
          if (!mounted ||
              request.folderGeneration != _folderGeneration ||
              request.firstGeneration != _firstPageGeneration ||
              request.tailGeneration != _tailRevalidationGeneration ||
              _moreLoading ||
              _rows.length != request.expectedRowCount) {
            continue;
          }
          final firstPage = request.firstPage;
          setState(() {
            _rows = [for (final entry in firstPage) entry.row];
            _counts = {
              for (final entry in firstPage)
                if (entry.childCount != null) entry.row.id: entry.childCount!,
            };
            _sizes = {
              for (final entry in firstPage)
                if (entry.size != null) entry.row.id: entry.size!,
            };
            _hasMore = firstPage.length >= _pageSize;
            _moreError = true;
          });
          continue;
        }
        if (!mounted ||
            request.folderGeneration != _folderGeneration ||
            request.firstGeneration != _firstPageGeneration ||
            request.tailGeneration != _tailRevalidationGeneration ||
            _moreLoading ||
            _rows.length != request.expectedRowCount) {
          continue;
        }
        final firstPage = request.firstPage;
        final tailRows = [for (final entry in tail) entry.row];
        setState(() {
          _rows = [
            for (final entry in firstPage) entry.row,
            ...tailRows,
          ];
          _counts = {
            for (final entry in firstPage)
              if (entry.childCount != null) entry.row.id: entry.childCount!,
            for (final entry in tail)
              if (entry.childCount != null) entry.row.id: entry.childCount!,
          };
          _sizes = {
            for (final entry in firstPage)
              if (entry.size != null) entry.row.id: entry.size!,
            for (final entry in tail)
              if (entry.size != null) entry.row.id: entry.size!,
          };
          _hasMore = tail.length >= request.limit;
          _moreError = false;
        });
        _scheduleScrollRestore();
      }
    } finally {
      _tailRevalidationInFlight = false;
      if (_pendingTailRevalidation != null && mounted) {
        _tailRevalidationInFlight = true;
        unawaited(_drainTailRevalidations());
      } else if (mounted &&
          _hasMore &&
          !_moreLoading &&
          !_moreError &&
          _scrollController.hasClients &&
          _scrollController.position.extentAfter <= _prefetchPixels) {
        _scheduleLoadMore();
      }
    }
  }

  void _loadSummary() {
    if (_summaryInFlight) {
      _summaryPending = true;
      return;
    }
    _summaryInFlight = true;
    _summaryPending = false;
    unawaited(_refreshSummary());
  }

  Future<void> _refreshSummary() async {
    try {
      while (true) {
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
          if (!mounted ||
              generation != _folderGeneration ||
              _folderParentId != null) {
            return;
          }
          setState(() => _summaryFailed = true);
        }
        if (!_summaryPending) return;
        _summaryPending = false;
      }
    } finally {
      _summaryInFlight = false;
      if (_summaryPending && mounted && _folderParentId == null) {
        _summaryPending = false;
        _loadSummary();
      }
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
    if (_loadScheduled ||
        _moreLoading ||
        _moreError ||
        _tailRevalidationInFlight ||
        !_hasMore ||
        _rows.isEmpty) {
      return;
    }
    _loadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScheduled = false;
      _loadNextPage();
    });
  }

  Future<void> _loadNextPage() async {
    if (_moreLoading ||
        _moreError ||
        _tailRevalidationInFlight ||
        !_hasMore ||
        _rows.isEmpty) {
      return;
    }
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

  Widget _header(
    BuildContext context,
    List<FolderCrumb> path,
    List<NodeRow> visible,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final title = _selecting
        ? l10n.selectionCount(_selected.length)
        : path.isEmpty
            ? l10n.tabLibrary
            : path.last.name;
    final allSelected = visible.isNotEmpty &&
        visible.every((row) => _selected.contains(row.id));
    final isRoot = path.isEmpty && !_selecting;
    return SliverAppBar(
      pinned: true,
      toolbarHeight: isRoot ? 54 : 56,
      backgroundColor: OrbitColors.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(
          color: OrbitColors.background,
          border: isRoot
              ? null
              : Border(
                  bottom: BorderSide(
                    color: OrbitColors.hairline.withOpacity(0.6),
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
              icon: const OrbitIcon(OrbitGlyph.close),
            )
          : path.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(left: OrbitSpacing.three),
                  child: Center(child: _drawerMenuButton(context)),
                )
              : IconButton(
                  tooltip: l10n.actionBack,
                  onPressed: () => _jumpTo(path, path.length - 1),
                  icon: const OrbitIcon(OrbitGlyph.back),
                ),
      leadingWidth: isRoot ? 60 : null,
      titleSpacing: 0,
      title: isRoot
          ? null
          : Semantics(
              identifier: 'library-title',
              header: true,
              child: Text(
                title,
                key: const ValueKey('library-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall,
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
          if (!isRoot) ...[
            const SizedBox(width: 6),
            _drawerMenuButton(context),
          ],
          const SizedBox(width: OrbitSpacing.three),
        ],
      ],
    );
  }

  Widget _drawerMenuButton(BuildContext context) {
    final l10n = context.l10n;
    return MergeSemantics(
      child: Semantics(
        identifier: 'library-more',
        label: l10n.libraryOptionsTooltip,
        button: true,
        child: Material(
          color: OrbitColors.surface,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: IconButton(
            key: const ValueKey('library-more'),
            tooltip: l10n.libraryOptionsTooltip,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            onPressed: () {
              HapticFeedback.selectionClick();
              _openLibraryDrawer();
            },
            icon: const OrbitIcon(OrbitGlyph.menu, size: 21),
          ),
        ),
      ),
    );
  }

  Widget _homeSearchPill(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    const radius = BorderRadius.all(Radius.circular(OrbitRadii.full));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        2,
        OrbitSpacing.page,
        10,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        decoration: BoxDecoration(
          color: OrbitColors.surfaceRaised,
          borderRadius: radius,
          border: Border.all(
            color: OrbitColors.hairline.withOpacity(
              OrbitColors.isDark ? 0.65 : 0.78,
            ),
          ),
        ),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: l10n.librarySearchTooltip,
              child: IconButton(
                key: const ValueKey('home-search-icon'),
                tooltip: l10n.librarySearchTooltip,
                constraints:
                    const BoxConstraints.tightFor(width: 44, height: 44),
                padding: EdgeInsets.zero,
                onPressed: _openSearch,
                icon: OrbitIcon(
                  OrbitGlyph.search,
                  size: 20,
                  color: OrbitColors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Semantics(
                button: true,
                label: l10n.librarySearchPlaceholder,
                child: InkWell(
                  key: const ValueKey('home-search-bar'),
                  borderRadius: radius,
                  onTap: _openSearch,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      OrbitSpacing.three,
                      OrbitSpacing.four,
                      OrbitSpacing.three,
                    ),
                    child: Text(
                      l10n.librarySearchPlaceholder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15.5,
                        color: OrbitColors.textSecondary,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openLibraryDrawer() async {
    final l10n = context.l10n;
    final recent = _recentFolders();
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withOpacity(OrbitColors.isDark ? 0.62 : 0.34),
      transitionDuration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, _, __) {
        final theme = Theme.of(dialogContext);
        final screenWidth = MediaQuery.sizeOf(dialogContext).width;
        Widget drawerRow({
          required Key key,
          required OrbitGlyph glyph,
          required String label,
          required VoidCallback onTap,
        }) {
          return Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(OrbitRadii.small),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: key,
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(dialogContext).pop();
                onTap();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      OrbitIcon(
                        glyph,
                        size: 20,
                        color: OrbitColors.textPrimary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: OrbitColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            key: const ValueKey('library-drawer'),
            width: screenWidth * 0.5,
            height: double.infinity,
            child: Material(
              color: OrbitColors.settingsBackground,
              shape: Border(
                right: BorderSide(color: OrbitColors.settingsCardBorder),
              ),
              child: SafeArea(
                right: false,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 52, 10, 24),
                  children: [
                    drawerRow(
                      key: const ValueKey('library-menu-new-folder'),
                      glyph: OrbitGlyph.folderPlus,
                      label: l10n.libraryNewFolder,
                      onTap: () => _onLibraryMenu(_LibraryAction.newFolder),
                    ),
                    if (_folderParentId != null)
                      drawerRow(
                        key: const ValueKey('library-menu-rewind'),
                        glyph: OrbitGlyph.history,
                        label: l10n.libraryRewindThisFolder,
                        onTap: () => _onLibraryMenu(_LibraryAction.rewind),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: OrbitColors.settingsDivider,
                      ),
                    ),
                    drawerRow(
                      key: const ValueKey('library-menu-favorites'),
                      glyph: OrbitGlyph.star,
                      label: l10n.favoritesTitle,
                      onTap: () => _onLibraryMenu(_LibraryAction.favorites),
                    ),
                    drawerRow(
                      key: const ValueKey('library-menu-hidden'),
                      glyph: OrbitGlyph.visibilityOff,
                      label: l10n.hiddenItemsTitle,
                      onTap: () => _onLibraryMenu(_LibraryAction.hidden),
                    ),
                    drawerRow(
                      key: const ValueKey('library-menu-trash'),
                      glyph: OrbitGlyph.trash,
                      label: l10n.settingsTrashTitle,
                      onTap: () => _onLibraryMenu(_LibraryAction.trash),
                    ),
                    drawerRow(
                      key: const ValueKey('library-menu-tags'),
                      glyph: OrbitGlyph.tag,
                      label: l10n.ocrTagsLabel,
                      onTap: () => _onLibraryMenu(_LibraryAction.tags),
                    ),
                    drawerRow(
                      key: const ValueKey('library-menu-storage'),
                      glyph: OrbitGlyph.storage,
                      label: l10n.storageTitle,
                      onTap: () => _onLibraryMenu(_LibraryAction.storage),
                    ),
                    drawerRow(
                      key: const ValueKey('library-menu-health'),
                      glyph: OrbitGlyph.shieldCheck,
                      label: l10n.settingsHealthTitle,
                      onTap: () => _onLibraryMenu(_LibraryAction.health),
                    ),
                    if (recent.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Divider(
                          height: 1,
                          thickness: 1,
                          color: OrbitColors.settingsDivider,
                        ),
                      ),
                      for (final folder in recent)
                        drawerRow(
                          key: ValueKey('drawer-recent-${folder.id}'),
                          glyph: OrbitGlyph.folder,
                          label: folder.name,
                          onTap: () => _openFolderById(folder.id),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, _, child) {
        if (disableAnimations) return child;
        final offset = Tween<Offset>(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(
            parent: animation,
            curve: OrbitMotion.emphasizedDecelerate,
          ),
        );
        return SlideTransition(position: offset, child: child);
      },
    );
  }

  Future<void> _openSearch() async {
    HapticFeedback.selectionClick();
    final folder = await Navigator.of(context).push<NodeRow>(
      OrbitPageRoute<NodeRow>(
        builder: (_) => const SearchScreen(),
      ),
    );
    if (folder == null || !mounted) return;
    await revealFolder(ref, folder.id);
    ref.read(selectedTabProvider.notifier).state = 0;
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
      case _LibraryAction.trash:
        Navigator.of(context).push(
          OrbitPageRoute<void>(
            builder: (context) => const TrashScreen(),
          ),
        );
      case _LibraryAction.storage:
        _openStorage();
      case _LibraryAction.tags:
        _openTags();
      case _LibraryAction.health:
        Navigator.of(context).push(
          OrbitPageRoute<void>(
            builder: (context) => const HealthScreen(),
          ),
        );
    }
  }

  List<Widget> _homeExtras(
    BuildContext context, {
    required LibrarySummary? summary,
  }) {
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
    final pulse = SliverToBoxAdapter(
      child: _vaultPulseCard(context, effective),
    );
    final recent = SliverToBoxAdapter(child: _recentSection(context));
    if (summary == null && !_summaryFailed) {
      return [
        pulse,
        recent,
        SliverToBoxAdapter(child: _homeSummarySkeleton(context)),
      ];
    }
    return [
      pulse,
      recent,
      SliverToBoxAdapter(child: _categoryStrip(context, effective)),
      SliverToBoxAdapter(child: _collectionsSection(context)),
    ];
  }

  Widget _vaultPulseCard(BuildContext context, LibrarySummary summary) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Note: in LibrarySummary, appsBytes (.apk) is already included inside
    // otherBytes, so subtract it for the non-app Other segment to avoid double
    // counting while keeping the total exact.
    final nonAppOtherBytes =
        math.max(0, summary.otherBytes - summary.appsBytes);
    final nonAppOtherCount = math.max(0, summary.other - summary.apps);
    final totalBytes = summary.imagesBytes +
        summary.videosBytes +
        summary.audioBytes +
        summary.documentsBytes +
        summary.otherBytes;
    final segments = <OrbitStorageSegment>[
      OrbitStorageSegment(
        bytes: summary.imagesBytes,
        color: filterTint(FileFilter.images),
      ),
      OrbitStorageSegment(
        bytes: summary.videosBytes,
        color: filterTint(FileFilter.videos),
      ),
      OrbitStorageSegment(
        bytes: summary.audioBytes,
        color: filterTint(FileFilter.audio),
      ),
      OrbitStorageSegment(
        bytes: summary.documentsBytes,
        color: filterTint(FileFilter.documents),
      ),
      OrbitStorageSegment(
        bytes: summary.appsBytes,
        color: OrbitColors.accent,
      ),
      OrbitStorageSegment(
        bytes: nonAppOtherBytes,
        color: filterTint(FileFilter.other),
      ),
    ];
    final dotSummary = <(int, Color)>[
      (summary.images, filterTint(FileFilter.images)),
      (summary.videos, filterTint(FileFilter.videos)),
      (summary.audio, filterTint(FileFilter.audio)),
      (summary.documents, filterTint(FileFilter.documents)),
      (summary.apps, OrbitColors.accent),
      (nonAppOtherCount, filterTint(FileFilter.other)),
    ].where((entry) => entry.$1 > 0).take(4).toList();
    final cardSurface = Color.alphaBlend(
      OrbitColors.accent.withOpacity(OrbitColors.isDark ? 0.10 : 0.045),
      OrbitColors.surfaceRaised,
    );
    final cardRadius = BorderRadius.circular(OrbitRadii.large);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        2,
        OrbitSpacing.page,
        0,
      ),
      child: Container(
        key: const ValueKey('home-vault-pulse'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: cardSurface,
          borderRadius: cardRadius,
          border: Border.all(
            color: OrbitColors.hairline.withOpacity(
              OrbitColors.isDark ? 0.65 : 0.72,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Semantics(
              button: true,
              label: l10n.storageTitle,
              child: InkWell(
                borderRadius: BorderRadius.circular(OrbitRadii.medium),
                onTap: _openStorage,
                child: OrbitStorageDial(
                  totalBytes: totalBytes,
                  segments: segments,
                  size: 92,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(OrbitRadii.small),
                    onTap: _openStorage,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            l10n.storageStoredInVault,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: OrbitColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Expanded(
                                child: dotSummary.isEmpty
                                    ? Text(
                                        l10n.libraryEncryptedOnPhone,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          fontSize: 12,
                                          color: OrbitColors.textSecondary,
                                        ),
                                      )
                                    : Wrap(
                                        spacing: 7,
                                        runSpacing: 2,
                                        children: [
                                          for (final item in dotSummary)
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  width: 7,
                                                  height: 7,
                                                  decoration: BoxDecoration(
                                                    color: item.$2,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  '${item.$1}',
                                                  style: orbitTabularStyle(
                                                    theme.textTheme.labelSmall
                                                        ?.copyWith(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: OrbitColors
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                        ],
                                      ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: OrbitColors.accentSoft,
                                    borderRadius:
                                        BorderRadius.circular(OrbitRadii.full),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          l10n.storageTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: OrbitColors.accent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 1),
                                      OrbitIcon(
                                        OrbitGlyph.chevronRight,
                                        size: 13,
                                        color: OrbitColors.accent,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: l10n.libraryImportTooltip,
                          child: FilledButton(
                            key: const ValueKey('import-fab'),
                            onPressed: _staging ? null : _importFile,
                            style: FilledButton.styleFrom(
                              backgroundColor: OrbitColors.accent,
                              foregroundColor: OrbitColors.onAccent,
                              disabledBackgroundColor:
                                  OrbitColors.accent.withOpacity(0.65),
                              disabledForegroundColor: OrbitColors.onAccent,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              shape: const StadiumBorder(),
                              elevation: 0,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_staging)
                                    SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: OrbitColors.onAccent,
                                      ),
                                    )
                                  else
                                    OrbitIcon(
                                      OrbitGlyph.add,
                                      size: 18,
                                      color: OrbitColors.onAccent,
                                    ),
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.libraryImport,
                                    maxLines: 1,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: OrbitColors.onAccent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: OrbitColors.accentSoft,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: IconButton(
                          key: const ValueKey('new-folder-fab'),
                          tooltip: l10n.libraryNewFolder,
                          onPressed: _newFolder,
                          constraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 40,
                          ),
                          padding: EdgeInsets.zero,
                          icon: OrbitIcon(
                            OrbitGlyph.folderPlus,
                            size: 20,
                            color: OrbitColors.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _homeSummarySkeleton(BuildContext context) {
    return const ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          OrbitSpacing.page,
          OrbitSpacing.four,
          OrbitSpacing.page,
          OrbitSpacing.two,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OrbitSkeleton(width: 112, height: 22),
            SizedBox(height: OrbitSpacing.three),
            OrbitSkeleton(height: 94, radius: 24),
            SizedBox(height: OrbitSpacing.three),
            OrbitSkeleton(height: 94, radius: 24),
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
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
          if (onViewAll != null)
            Material(
              color: OrbitColors.accentSoft,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('home-recent-view-all'),
                onTap: onViewAll,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          context.l10n.homeViewAll,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: OrbitColors.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      OrbitIcon(
                        OrbitGlyph.chevronRight,
                        size: 14,
                        color: OrbitColors.accent,
                      ),
                    ],
                  ),
                ),
              ),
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
      padding: const EdgeInsets.only(bottom: OrbitSpacing.one),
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
                constraints: const BoxConstraints(minHeight: 112),
                padding: const EdgeInsets.all(OrbitSpacing.four),
                decoration: BoxDecoration(
                  color: OrbitColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(OrbitRadii.large),
                  border: Border.all(
                    color: OrbitColors.hairline.withOpacity(
                      OrbitColors.isDark ? 0.55 : 0.65,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    OrbitIcon(
                      OrbitGlyph.recent,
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
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.page,
              ),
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
    final isVideo = matchesFileFilter(row.name, FileFilter.videos);
    final isImage = matchesFileFilter(row.name, FileFilter.images);
    final extRaw = p.extension(row.name).replaceFirst('.', '').toUpperCase();
    final ext = extRaw.length > 4 ? extRaw.substring(0, 4) : extRaw;
    const radius = BorderRadius.all(Radius.circular(22));
    return OrbitPressable(
      key: ValueKey('home-recent-${row.id}'),
      borderRadius: radius,
      semanticLabel: row.name,
      onTap: () => _openFile(
        row,
        heroTag:
            isThumbnailImageName(row.name) ? 'home-recent-${row.id}' : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: 146,
          height: 168,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: OrbitColors.surface),
              ExcludeSemantics(
                child: ThumbnailImage(
                  nodeId: row.id,
                  name: row.name,
                  width: 152,
                  height: 192,
                  borderRadius: 22,
                  loadThumbnail: _loadThumbnail,
                  heroTag: 'home-recent-${row.id}',
                ),
              ),
              if (OrbitColors.isDark && !isImage && !isVideo)
                IgnorePointer(
                  child: ColoredBox(color: Colors.black.withOpacity(0.10)),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 82,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withOpacity(0.76),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (ext.isNotEmpty && isThumbnailImageName(row.name))
                Positioned(
                  top: 10,
                  left: 10,
                  child: ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.48),
                        borderRadius: BorderRadius.circular(OrbitRadii.full),
                      ),
                      child: Text(
                        ext,
                        maxLines: 1,
                        style: orbitTabularStyle(
                          theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: Colors.white,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (isVideo)
                Positioned(
                  left: 10,
                  bottom: 34,
                  child: ExcludeSemantics(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.52),
                        shape: BoxShape.circle,
                      ),
                      child: const OrbitIcon(
                        OrbitGlyph.play,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: ExcludeSemantics(
                  child: Text(
                    row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: OrbitColors.isDark
                            ? Colors.white.withOpacity(0.14)
                            : OrbitColors.hairline.withOpacity(0.55),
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
  }

  Widget _wideCardGrid(List<Widget> Function(double cardWidth) buildCards) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.page),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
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

  Widget _bentoCategoryCard({
    required Key key,
    required double width,
    required OrbitGlyph glyph,
    required Color iconColor,
    required String label,
    required int count,
    required int bytes,
    required String semanticLabel,
    String? semanticIdentifier,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final isDark = OrbitColors.isDark;
    const radius = BorderRadius.all(Radius.circular(22));
    final active = count > 0;
    final cardDecoration = active
        ? BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(
                  iconColor.withOpacity(isDark ? 0.18 : 0.11),
                  OrbitColors.surfaceRaised,
                ),
                Color.alphaBlend(
                  iconColor.withOpacity(isDark ? 0.06 : 0.035),
                  OrbitColors.surfaceRaised,
                ),
              ],
            ),
            border: Border.all(
              color: iconColor.withOpacity(isDark ? 0.28 : 0.18),
            ),
          )
        : BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: radius,
            border: Border.all(
              color: OrbitColors.hairline.withOpacity(isDark ? 0.55 : 0.65),
            ),
          );
    final pressable = OrbitPressable(
      key: key,
      borderRadius: radius,
      semanticLabel: semanticLabel,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: cardDecoration,
        child: ExcludeSemantics(
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: active
                      ? iconColor
                      : iconColor.withOpacity(isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: iconColor.withOpacity(
                              isDark ? 0.26 : 0.22,
                            ),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: OrbitIcon(
                  glyph,
                  size: 20,
                  color: active ? OrbitColors.onAccent : iconColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: OrbitColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatBytes(bytes),
                            maxLines: 1,
                            softWrap: false,
                            style: orbitTabularStyle(
                              theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12.5,
                                color: OrbitColors.textSecondary,
                              ),
                            ),
                          ),
                        if (active) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: iconColor.withOpacity(
                                isDark ? 0.24 : 0.14,
                              ),
                              borderRadius:
                                  BorderRadius.circular(OrbitRadii.full),
                            ),
                            child: Text(
                              '$count',
                              maxLines: 1,
                              style: orbitTabularStyle(
                                theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: iconColor,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: semanticIdentifier == null
          ? pressable
          : Semantics(
              identifier: semanticIdentifier,
              child: pressable,
            ),
    );
  }

  Widget _collectionBentoCard({
    required Key key,
    required double width,
    required OrbitGlyph glyph,
    required Color iconColor,
    required String label,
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
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: radius,
            border: Border.all(
              color: OrbitColors.hairline.withOpacity(
                OrbitColors.isDark ? 0.55 : 0.65,
              ),
            ),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconColor.withOpacity(
                      OrbitColors.isDark ? 0.20 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: OrbitIcon(glyph, size: 20, color: iconColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: OrbitColors.textPrimary,
                      ),
                    ),
                  ),
                ),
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
      required OrbitGlyph glyph,
      required String label,
      required int count,
      required int bytes,
      required FileFilter filter,
      String? pageLabel,
    }) {
      return _bentoCategoryCard(
        key: ValueKey('category-$name'),
        width: cardWidth,
        glyph: glyph,
        iconColor: filterTint(filter),
        label: label,
        count: count,
        bytes: bytes,
        semanticLabel: l10n.libraryCategorySemantics(
          label,
          l10n.itemsCount(count),
          pageLabel ?? label,
        ),
        semanticIdentifier: 'category-$name',
        onTap: () => _openCategory(filter),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _homeSectionHeader(context, l10n.homeCategoriesTitle),
          _wideCardGrid(
            (cardWidth) => [
              card(
                cardWidth,
                name: 'images',
                glyph: pinnedCategoryGlyph(FileFilter.images),
                label: localizedFilterLabel(FileFilter.images, l10n),
                count: summary.images,
                bytes: summary.imagesBytes,
                filter: FileFilter.images,
              ),
              card(
                cardWidth,
                name: 'videos',
                glyph: pinnedCategoryGlyph(FileFilter.videos),
                label: localizedFilterLabel(FileFilter.videos, l10n),
                count: summary.videos,
                bytes: summary.videosBytes,
                filter: FileFilter.videos,
              ),
              card(
                cardWidth,
                name: 'audio',
                glyph: pinnedCategoryGlyph(FileFilter.audio),
                label: localizedFilterLabel(FileFilter.audio, l10n),
                count: summary.audio,
                bytes: summary.audioBytes,
                filter: FileFilter.audio,
              ),
              card(
                cardWidth,
                name: 'documents',
                glyph: pinnedCategoryGlyph(FileFilter.documents),
                label: localizedFilterLabel(FileFilter.documents, l10n),
                count: summary.documents,
                bytes: summary.documentsBytes,
                filter: FileFilter.documents,
              ),
              // Apps is an .apk lens over Other until it gets its own
              // filter; the card still shows apk-only count and bytes.
              card(
                cardWidth,
                name: 'apps',
                glyph: OrbitGlyph.grid,
                label: l10n.homeCategoryApps,
                count: summary.apps,
                bytes: summary.appsBytes,
                filter: FileFilter.other,
                pageLabel: localizedFilterLabel(FileFilter.other, l10n),
              ),
              card(
                cardWidth,
                name: 'other',
                glyph: pinnedCategoryGlyph(FileFilter.other),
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
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _homeSectionHeader(context, l10n.homeCollectionsTitle),
          _wideCardGrid(
            (cardWidth) => [
              _collectionBentoCard(
                key: const ValueKey('collection-favorites'),
                width: cardWidth,
                glyph: OrbitGlyph.star,
                iconColor: OrbitColors.warning,
                label: l10n.favoritesTitle,
                semanticLabel: l10n.favoritesTitle,
                onTap: _openFavorites,
              ),
              _collectionBentoCard(
                key: const ValueKey('collection-safe-folder'),
                width: cardWidth,
                glyph: OrbitGlyph.lock,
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
        separatorBuilder: (context, index) => OrbitIcon(
          OrbitGlyph.chevronRight,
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

  Widget _viewBar(BuildContext context, {required bool isRoot}) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final activeSort = _sortField != LibrarySortField.defaultOrder;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        OrbitSpacing.two,
        OrbitSpacing.page,
        OrbitSpacing.two,
      ),
      child: Row(
        children: [
          if (isRoot)
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  l10n.tabLibrary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: OrbitSpacing.two),
          Container(
            decoration: BoxDecoration(
              color: OrbitColors.surfaceRaised,
              borderRadius: BorderRadius.circular(OrbitRadii.full),
              border: Border.all(
                color: OrbitColors.hairline.withOpacity(
                  OrbitColors.isDark ? 0.65 : 0.72,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 44,
                  height: 40,
                  child: PopupMenuButton<_SortMenuAction>(
                    key: const ValueKey('library-sort-button'),
                    tooltip: l10n.librarySortTooltip,
                    padding: EdgeInsets.zero,
                    icon: OrbitIcon(
                      OrbitGlyph.sort,
                      size: 20,
                      color: activeSort
                          ? OrbitColors.accent
                          : OrbitColors.textPrimary,
                    ),
                    onSelected: _onSortMenu,
                    itemBuilder: (context) => [
                      _sortItem(
                        const ValueKey('library-sort-name'),
                        l10n.libraryRenameNameLabel,
                        LibrarySortField.name,
                        OrbitGlyph.sort,
                      ),
                      _sortItem(
                        const ValueKey('library-sort-date'),
                        l10n.librarySortDate,
                        LibrarySortField.date,
                        OrbitGlyph.recent,
                      ),
                      _sortItem(
                        const ValueKey('library-sort-size'),
                        l10n.detailsSize,
                        LibrarySortField.size,
                        OrbitGlyph.search,
                      ),
                      _sortItem(
                        const ValueKey('library-sort-type'),
                        l10n.detailsType,
                        LibrarySortField.type,
                        OrbitGlyph.tag,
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
                _pillDivider(),
                SizedBox(
                  width: 44,
                  height: 40,
                  child: PopupMenuButton<FileFilter>(
                    key: const ValueKey('library-filter-button'),
                    tooltip: l10n.libraryFilterTooltip,
                    padding: EdgeInsets.zero,
                    icon: OrbitIcon(
                      OrbitGlyph.filter,
                      size: 20,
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
                _pillDivider(),
                IconButton(
                  key: const ValueKey('library-view-toggle'),
                  tooltip: _grid
                      ? l10n.libraryShowListTooltip
                      : l10n.libraryShowGridTooltip,
                  constraints:
                      const BoxConstraints.tightFor(width: 44, height: 40),
                  padding: EdgeInsets.zero,
                  onPressed: _toggleView,
                  icon: OrbitIcon(
                    _grid ? OrbitGlyph.list : OrbitGlyph.grid,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pillDivider() {
    return Container(
      width: 1,
      height: 20,
      color: OrbitColors.hairline,
    );
  }

  PopupMenuItem<_SortMenuAction> _sortItem(
    Key key,
    String label,
    LibrarySortField field,
    OrbitGlyph glyph,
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
          OrbitIcon(
            _sortField == field ? OrbitGlyph.check : glyph,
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
              ? OrbitIcon(
                  OrbitGlyph.check,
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
              glyph: OrbitGlyph.folder,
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
            OrbitSpacing.page,
            OrbitSpacing.two,
            OrbitSpacing.page,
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
                index: index,
                total: rows.length,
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
    Map<String, int> sizes, {
    required int index,
    required int total,
  }) {
    final theme = Theme.of(context);
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    final busy =
        _movingIds.contains(row.id) || _openingActionIds.contains(row.id);
    final isFirst = index == 0;
    final isLast = index == total - 1;
    final radius = BorderRadius.vertical(
      top: Radius.circular(isFirst ? 24.0 : 0.0),
      bottom: Radius.circular(isLast ? 24.0 : 0.0),
    );
    final rimColor = OrbitColors.hairline.withOpacity(
      OrbitColors.isDark ? 0.55 : 0.65,
    );
    Widget child = CustomPaint(
      foregroundPainter: _GroupedRowBorderPainter(
        color: rimColor,
        topRadius: isFirst ? 24.0 : 0.0,
        bottomRadius: isLast ? 24.0 : 0.0,
        isFirst: isFirst,
        isLast: isLast,
      ),
      child: AnimatedContainer(
        duration: orbitFade(context),
        decoration: BoxDecoration(
          color: selected
              ? OrbitColors.accentSoft.withOpacity(0.85)
              : OrbitColors.surfaceRaised,
          borderRadius: radius,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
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
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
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
              if (!isLast) const OrbitRowDivider(indent: 68),
            ],
          ),
        ),
      ),
    );
    if (folder) {
      child = _folderDropTarget(row, child, borderRadius: radius);
    }
    return Padding(
      key: ValueKey('row-${row.id}'),
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.page),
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
    final radius = BorderRadius.circular(22);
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
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, tileConstraints) => Row(
                        children: [
                          _leadingTile(row, folder, size: 52),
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
                        child: OrbitIcon(
                          selected ? OrbitGlyph.checkCircle : OrbitGlyph.circle,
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
      child = _folderDropTarget(row, child, borderRadius: radius);
    }
    return child;
  }

  Widget _folderDropTarget(
    NodeRow folder,
    Widget child, {
    BorderRadius? borderRadius,
  }) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          details.data.isNotEmpty && details.data != folder.id,
      onAcceptWithDetails: (details) => _moveDragged(details.data, folder),
      builder: (context, candidateData, rejectedData) {
        if (candidateData.isEmpty) return child;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius:
                borderRadius ?? BorderRadius.circular(OrbitRadii.large),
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
        child: OrbitIcon(OrbitGlyph.dragHandle, size: compact ? 16 : 18),
      ),
      child: Tooltip(
        message: context.l10n.libraryDragToMoveHint,
        child: Padding(
          padding: EdgeInsets.all(compact ? 1 : 3),
          child: OrbitIcon(
            OrbitGlyph.dragHandle,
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
      icon: const OrbitIcon(OrbitGlyph.more, size: 20),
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
          glyph: OrbitGlyph.info,
          label: l10n.actionDetails,
          onTap: _showSelectionDetails,
        ),
      if (single && rows.first.kind == NodeKind.fileNode.index)
        SelectionAction(
          key: const ValueKey('selection-save-copy'),
          icon: Icons.download_outlined,
          glyph: OrbitGlyph.download,
          label: l10n.librarySaveCopy,
          onTap: _saveSelectionCopy,
        ),
      SelectionAction(
        key: const ValueKey('selection-move'),
        icon: Icons.drive_file_move_outlined,
        glyph: OrbitGlyph.move,
        label: l10n.actionMove,
        onTap: () => _moveSelection(moving: true),
      ),
      SelectionAction(
        key: const ValueKey('selection-copy'),
        icon: Icons.copy_outlined,
        glyph: OrbitGlyph.copy,
        label: l10n.actionCopy,
        onTap: () => _moveSelection(moving: false),
      ),
      SelectionAction(
        key: const ValueKey('selection-rename'),
        icon: Icons.edit_outlined,
        glyph: OrbitGlyph.edit,
        label: l10n.actionRename,
        onTap: _renameSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-share'),
        icon: Icons.ios_share_rounded,
        glyph: OrbitGlyph.share,
        label: l10n.actionShare,
        onTap: _shareSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-favorite'),
        icon: allFavorite ? Icons.star_rounded : Icons.star_border_rounded,
        glyph: OrbitGlyph.star,
        filledGlyph: allFavorite,
        label: l10n.actionFavorite,
        onTap: () => _favoriteSelection(allFavorite),
      ),
      SelectionAction(
        key: const ValueKey('selection-hide'),
        icon: Icons.visibility_off_outlined,
        glyph: OrbitGlyph.visibilityOff,
        label: l10n.actionHide,
        onTap: _hideSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-compress'),
        icon: Icons.archive_outlined,
        glyph: OrbitGlyph.archive,
        label: l10n.actionCompress,
        onTap: _compressSelection,
      ),
      SelectionAction(
        key: const ValueKey('selection-delete'),
        icon: Icons.delete_outline,
        glyph: OrbitGlyph.trash,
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
      OrbitPageRoute(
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
      OrbitPageRoute(builder: (context) => const FavoritesScreen()),
    );
    if (!mounted || folderId == null) return;
    await _openFolderById(folderId);
  }

  void _openHiddenItems() {
    Navigator.of(context).push(
      OrbitPageRoute(builder: (context) => const HiddenItemsScreen()),
    );
  }

  void _openStorage() {
    Navigator.of(context).push(
      OrbitPageRoute(builder: (context) => const StorageScreen()),
    );
  }

  void _openTags() {
    Navigator.of(context).push(
      OrbitPageRoute(builder: (context) => const TagsScreen()),
    );
  }

  void _openCategory(FileFilter filter) {
    if (_selecting) _endSelection();
    Navigator.of(context).push(
      OrbitPageRoute<void>(
        builder: (context) => CategoryScreen(filter: filter),
      ),
    );
  }

  void _openFile(NodeRow row, {String? heroTag}) {
    final images = [
      for (final candidate in _displayRows())
        if (candidate.kind == NodeKind.fileNode.index &&
            isThumbnailImageName(candidate.name))
          GalleryEntry(nodeId: candidate.id, name: candidate.name),
    ];
    final index = images.indexWhere((entry) => entry.nodeId == row.id);
    final gallery = index < 0 ? null : images;
    Navigator.of(context).push<bool>(
      OrbitPageRoute(
        fadeThrough: true,
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: gallery,
          initialIndex: index < 0 ? 0 : index,
          heroTag: heroTag,
        ),
      ),
    );
  }

  void _openRewind() {
    final path = ref.read(libraryPathProvider);
    Navigator.of(context).push(
      OrbitPageRoute(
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
    final combined = firstFailure == null
        ? message
        : '$message ${firstFailure.isEmpty ? l10n.shareAddFailed : firstFailure}';
    _toast(
      combined,
      actionLabel: l10n.actionView,
      onAction: () {
        ref.read(transfersOpenProvider.notifier).state = true;
      },
    );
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

class _GroupedRowBorderPainter extends CustomPainter {
  const _GroupedRowBorderPainter({
    required this.color,
    required this.topRadius,
    required this.bottomRadius,
    required this.isFirst,
    required this.isLast,
  });

  final Color color;
  final double topRadius;
  final double bottomRadius;
  final bool isFirst;
  final bool isLast;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    const inset = 0.5;
    const left = inset;
    const top = inset;
    final right = size.width - inset;
    final bottom = size.height - inset;

    if (isFirst && isLast) {
      final rrect = RRect.fromLTRBAndCorners(
        left,
        top,
        right,
        bottom,
        topLeft: Radius.circular(topRadius),
        topRight: Radius.circular(topRadius),
        bottomLeft: Radius.circular(bottomRadius),
        bottomRight: Radius.circular(bottomRadius),
      );
      canvas.drawRRect(rrect, paint);
      return;
    }

    final path = Path();
    if (isFirst) {
      final r = topRadius.clamp(0.0, size.height / 2);
      path
        ..moveTo(left, size.height)
        ..lineTo(left, top + r)
        ..arcToPoint(
          Offset(left + r, top),
          radius: Radius.circular(r),
        )
        ..lineTo(right - r, top)
        ..arcToPoint(
          Offset(right, top + r),
          radius: Radius.circular(r),
        )
        ..lineTo(right, size.height);
    } else if (isLast) {
      final r = bottomRadius.clamp(0.0, size.height / 2);
      path
        ..moveTo(left, 0)
        ..lineTo(left, bottom - r)
        ..arcToPoint(
          Offset(left + r, bottom),
          radius: Radius.circular(r),
          clockwise: false,
        )
        ..lineTo(right - r, bottom)
        ..arcToPoint(
          Offset(right, bottom - r),
          radius: Radius.circular(r),
          clockwise: false,
        )
        ..lineTo(right, 0);
    } else {
      path
        ..moveTo(left, 0)
        ..lineTo(left, size.height)
        ..moveTo(right, 0)
        ..lineTo(right, size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_GroupedRowBorderPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.topRadius != topRadius ||
      oldDelegate.bottomRadius != bottomRadius ||
      oldDelegate.isFirst != isFirst ||
      oldDelegate.isLast != isLast;
}
