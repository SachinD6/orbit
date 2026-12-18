import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core_models/models.dart';
import '../db/database.dart';
import '../health/health_screen.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/liquid_glass.dart';
import '../ui/tokens.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import '../sharing/orbit_picker.dart';
import '../vault/thumbnail_cache.dart';
import '../vault/vault_service.dart';
import 'category_screen.dart';
import 'rewind_screen.dart';
import 'search_screen.dart';

enum _LibraryAction { newFolder, rewind }

enum _RowAction { rename, details, saveCopy, delete }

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
  var _staging = false;
  var _grid = false;
  String? _menuRowId;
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
    final path = ref.read(libraryPathProvider);
    _startFolder(path.isEmpty ? null : path.last.id, notify: false);
  }

  @override
  void dispose() {
    _firstPageSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final path = ref.watch(libraryPathProvider);
    final ready = ref.watch(vaultReadyProvider);
    ref.listen(libraryPathProvider, (prev, next) {
      final prevParent = (prev == null || prev.isEmpty) ? null : prev.last.id;
      final nextParent = next.isEmpty ? null : next.last.id;
      if (prevParent != nextParent) _startFolder(nextParent, notify: true);
    });
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('import-fab'),
          tooltip: l10n.libraryImportTooltip,
          onPressed: _staging ? null : _importFile,
          icon: const Icon(Icons.add_rounded, size: 22),
          label: Text(l10n.libraryImport),
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            controller: _scrollController,
            slivers: [
              _header(context, path),
              SliverToBoxAdapter(child: _searchBar(context)),
              if (path.isNotEmpty)
                SliverToBoxAdapter(child: _breadcrumbs(context, path)),
              if (path.isEmpty && ready.hasValue) ..._homeExtras(context),
              if (_rows.isNotEmpty)
                SliverToBoxAdapter(child: _viewBar(context)),
              ..._content(context, ready: ready),
              _footerSliver(context),
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          ),
        ),
      ),
    );
  }

  // Folder navigation resets paging, then the first page reloads through
  // watchChildrenPageWithMeta. Later pages are appended on scroll and carry
  // their own counts and sizes, so no growing IN watchers are needed.
  void _startFolder(String? parentId, {required bool notify}) {
    if (_started && _folderParentId == parentId) return;
    _started = true;
    _folderParentId = parentId;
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
    if (_scrollController.position.extentAfter <= _prefetchPixels) {
      _scheduleLoadMore();
    }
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
      leading: path.isEmpty
          ? null
          : IconButton(
              tooltip: l10n.actionBack,
              onPressed: () => _jumpTo(path, path.length - 1),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
      titleSpacing: path.isEmpty ? OrbitSpacing.four : 0,
      title: Semantics(
        header: true,
        child: Text(
          l10n.tabLibrary,
          key: const ValueKey('library-title'),
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: OrbitColors.textPrimary,
          ),
        ),
      ),
      actions: [
        const TransfersButton(),
        PopupMenuButton<_LibraryAction>(
          key: const ValueKey('library-more'),
          tooltip: l10n.libraryOptionsTooltip,
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: (action) {
            switch (action) {
              case _LibraryAction.newFolder:
                _newFolder();
              case _LibraryAction.rewind:
                _openRewind();
            }
          },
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
          ],
        ),
        const SizedBox(width: 4),
      ],
    );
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

  List<Widget> _homeExtras(BuildContext context) {
    final summary = _summary;
    if (summary == null || summary.files + summary.folders == 0) {
      return const [];
    }
    return [
      SliverToBoxAdapter(child: _summaryCard(context, summary)),
      SliverToBoxAdapter(child: _categoryStrip(context, summary)),
    ];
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
          DecoratedBox(
            decoration: BoxDecoration(
              color: OrbitColors.surfaceRaised,
              shape: BoxShape.circle,
              border: Border.all(color: OrbitColors.hairline),
            ),
            child: IconButton(
              key: const ValueKey('library-view-toggle'),
              tooltip: _grid
                  ? context.l10n.libraryShowListTooltip
                  : context.l10n.libraryShowGridTooltip,
              onPressed: () => setState(() => _grid = !_grid),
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

  List<Widget> _content(
    BuildContext context, {
    required AsyncValue<void> ready,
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
    final rows = _rows;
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
                  loadedCount: rows.length,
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
                loadedCount: rows.length,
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
    final open = _menuRowId == row.id;
    final radius = BorderRadius.circular(16);
    return Padding(
      key: ValueKey('row-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.three,
        0,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: Material(
        color: open ? OrbitColors.surfaceRaised : Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openRow(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.two + 2,
              ),
              child: Row(
                children: [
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
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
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
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 13.5,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  _rowMenu(row),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridTile(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final folder = row.kind == NodeKind.folder.index;
    final radius = BorderRadius.circular(18);
    return DecoratedBox(
      key: ValueKey('grid-${row.id}'),
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        borderRadius: radius,
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openRow(row),
          child: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.three),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _leadingTile(row, folder, size: 56),
                    const Spacer(),
                    if (!folder) _rowMenu(row),
                  ],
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
        ),
      ),
    );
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
    return PopupMenuButton<_RowAction>(
      key: ValueKey('menu-${row.id}'),
      tooltip: l10n.libraryMoreActionsTooltip(row.name),
      icon: const Icon(Icons.more_vert, size: 20),
      onOpened: () => setState(() => _menuRowId = row.id),
      onCanceled: () {
        if (mounted) setState(() => _menuRowId = null);
      },
      onSelected: (action) {
        setState(() => _menuRowId = null);
        switch (action) {
          case _RowAction.rename:
            _rename(row);
          case _RowAction.details:
            _showDetails(row);
          case _RowAction.saveCopy:
            _saveCopy(row);
          case _RowAction.delete:
            _delete(row);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          key: ValueKey('menu-rename-${row.id}'),
          value: _RowAction.rename,
          child: Row(
            children: [
              const Icon(Icons.edit_outlined, size: 20),
              const SizedBox(width: 12),
              Text(l10n.actionRename),
            ],
          ),
        ),
        PopupMenuItem(
          key: ValueKey('menu-details-${row.id}'),
          value: _RowAction.details,
          child: Row(
            children: [
              const Icon(Icons.info_outline, size: 20),
              const SizedBox(width: 12),
              Text(l10n.actionDetails),
            ],
          ),
        ),
        if (row.kind == NodeKind.fileNode.index)
          PopupMenuItem(
            key: ValueKey('menu-save-copy-${row.id}'),
            value: _RowAction.saveCopy,
            child: Row(
              children: [
                const Icon(Icons.download_outlined, size: 20),
                const SizedBox(width: 12),
                Text(l10n.librarySaveCopy),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          key: ValueKey('menu-delete-${row.id}'),
          value: _RowAction.delete,
          child: Row(
            children: [
              Icon(
                Icons.delete_outline,
                size: 20,
                color: OrbitColors.danger,
              ),
              const SizedBox(width: 12),
              Text(
                l10n.actionDelete,
                style: TextStyle(color: OrbitColors.danger),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _rename(NodeRow row) async {
    final l10n = context.l10n;
    var edited = row.name;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.actionRename),
        content: TextFormField(
          key: const ValueKey('rename-field'),
          initialValue: row.name,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: l10n.libraryRenameNameLabel),
          onChanged: (value) => edited = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('rename-save'),
            onPressed: () => Navigator.of(dialogContext).pop(edited),
            child: Text(l10n.actionRename),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final messenger = _messenger;
    try {
      await ref.read(vaultServiceProvider).rename(row.id, name);
      messenger.showSnackBar(SnackBar(content: Text(l10n.libraryRenamed)));
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(_importFailed(error.message, l10n));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRenameFailed)),
      );
    }
  }

  void _showDetails(NodeRow row) {
    final path = ref.read(libraryPathProvider);
    final root = context.l10n.tabLibrary;
    final location = path.isEmpty
        ? root
        : '$root / ${path.map((crumb) => crumb.name).join(' / ')}';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _DetailsSheet(
        row: row,
        size: _sizes[row.id],
        itemCount: _counts[row.id],
        location: location,
      ),
    );
  }

  Future<void> _saveCopy(NodeRow row) async {
    final l10n = context.l10n;
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath(
        dialogTitle: l10n.librarySaveCopyDialogTitle,
      );
    } on Object {
      if (mounted) {
        _messenger.showSnackBar(
          SnackBar(content: Text(l10n.folderPickerFailed)),
        );
      }
      return;
    }
    if (target == null || target.isEmpty || !mounted) return;
    final messenger = _messenger;
    try {
      final bytes = await ref.read(vaultServiceProvider).readFileBytes(row.id);
      final safeName = p.basename(row.name);
      var destination = File(p.join(target, safeName));
      var suffix = 1;
      while (await destination.exists()) {
        final stem = p.basenameWithoutExtension(safeName);
        final ext = p.extension(safeName);
        destination = File(p.join(target, '$stem ($suffix)$ext'));
        suffix++;
      }
      await destination.writeAsBytes(bytes, flush: true);
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.librarySaved(p.basename(destination.path))),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(_importFailed(error.message, l10n));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.librarySaveFailed)),
      );
    }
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
    ref.read(libraryPathProvider.notifier).state = path.sublist(0, index);
  }

  void _openCategory(FileFilter filter) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CategoryScreen(filter: filter),
      ),
    );
  }

  void _openFile(NodeRow row) {
    final images = [
      for (final candidate in _rows)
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

  Future<void> _delete(NodeRow row) async {
    final messenger = _messenger;
    final service = ref.read(vaultServiceProvider);
    final l10n = context.l10n;
    try {
      await service.delete(row.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.movedToTrash),
          action: SnackBarAction(
            label: l10n.actionUndo,
            onPressed: () => _undoDelete(service, messenger, row, l10n),
          ),
        ),
      );
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryDeleteFailed)),
      );
    }
  }

  Future<void> _undoDelete(
    VaultService service,
    ScaffoldMessengerState messenger,
    NodeRow row,
    AppLocalizations l10n,
  ) async {
    try {
      await service.restoreNode(row.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestored(row.name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestoreFailed)),
      );
    }
  }
}

class _DetailsSheet extends StatelessWidget {
  const _DetailsSheet({
    required this.row,
    required this.size,
    required this.itemCount,
    required this.location,
  });

  final NodeRow row;
  final int? size;
  final int? itemCount;
  final String location;

  @override
  Widget build(BuildContext context) {
    final folder = row.kind == NodeKind.folder.index;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final rows = <(IconData, String, String)>[
      (
        folder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
        l10n.detailsType,
        folder ? l10n.commonFolder : _fileTypeLabel(row.name, l10n),
      ),
      (
        Icons.saved_search_outlined,
        l10n.detailsSize,
        folder
            ? (itemCount == null ? '—' : l10n.itemsCount(itemCount!))
            : (size == null ? '—' : formatBytes(size!)),
      ),
      (Icons.folder_outlined, l10n.detailsLocation, location),
      (
        Icons.schedule_outlined,
        l10n.detailsModified,
        formatFullDate(row.updatedPhysical, l10n: l10n),
      ),
      (
        Icons.lock_outline,
        l10n.detailsStored,
        l10n.detailsEncryptedBeforeStorage,
      ),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          0,
          OrbitSpacing.four,
          OrbitSpacing.six,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.actionDetails, style: theme.textTheme.titleLarge),
              const SizedBox(height: OrbitSpacing.four),
              Row(
                children: [
                  TypeTile(name: row.name, folder: folder, size: 48),
                  const SizedBox(width: OrbitSpacing.three),
                  Expanded(
                    child: Text(
                      row.name,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: OrbitSpacing.four),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.three,
                  vertical: OrbitSpacing.one,
                ),
                decoration: BoxDecoration(
                  color: OrbitColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: OrbitColors.hairline),
                ),
                child: Column(
                  children: [
                    for (final entry in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: OrbitSpacing.two + 2,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              entry.$1,
                              size: 20,
                              color: OrbitColors.accent,
                            ),
                            const SizedBox(width: OrbitSpacing.three),
                            Text(
                              entry.$2,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: OrbitColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: OrbitSpacing.four),
                            Expanded(
                              child: Text(
                                entry.$3,
                                textAlign: TextAlign.end,
                                style: theme.textTheme.bodyMedium?.copyWith(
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
            ],
          ),
        ),
      ),
    );
  }

  String _fileTypeLabel(String name, AppLocalizations l10n) {
    final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    if (ext.isEmpty) return l10n.commonFile;
    return l10n.detailsFileType(ext.toUpperCase());
  }
}
