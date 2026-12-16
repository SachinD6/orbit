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
import '../main.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import '../viewer/viewer_screen.dart';
import '../sharing/orbit_picker.dart';
import '../vault/thumbnail_cache.dart';
import '../vault/vault_service.dart';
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
  var _filter = FileFilter.all;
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
          tooltip: 'Import file',
          onPressed: _staging ? null : _importFile,
          icon: const Icon(Icons.add),
          label: const Text('Import'),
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
              if (_rows.isNotEmpty || _filter != FileFilter.all)
                SliverToBoxAdapter(child: _filters(context)),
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
              'Could not load more. Tap to retry.',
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
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 64,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      leading: path.isEmpty
          ? null
          : IconButton(
              tooltip: 'Back',
              onPressed: () => _jumpTo(path, path.length - 1),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
      titleSpacing: path.isEmpty ? OrbitSpacing.four + OrbitSpacing.one : 0,
      title: Text(
        'Library',
        key: const ValueKey('library-title'),
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.9,
          color: OrbitColors.textPrimary,
        ),
      ),
      actions: [
        const TransfersButton(),
        PopupMenuButton<_LibraryAction>(
          key: const ValueKey('library-more'),
          tooltip: 'Library options',
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: (action) {
            switch (action) {
              case _LibraryAction.newFolder:
                _newFolder();
              case _LibraryAction.rewind:
                _openRewind();
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              key: ValueKey('library-menu-new-folder'),
              value: _LibraryAction.newFolder,
              child: Row(
                children: [
                  Icon(Icons.create_new_folder_outlined, size: 20),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'New folder',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              key: ValueKey('library-menu-rewind'),
              value: _LibraryAction.rewind,
              child: Row(
                children: [
                  Icon(Icons.history, size: 20),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'Rewind this folder',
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.one,
        OrbitSpacing.four,
        OrbitSpacing.three,
      ),
      child: Tooltip(
        message: 'Search',
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: OrbitColors.cardGradient,
            borderRadius: BorderRadius.circular(OrbitRadii.large),
            border: Border.all(color: OrbitColors.hairline),
            boxShadow: [
              BoxShadow(
                color: (OrbitColors.isDark ? Colors.black : OrbitColors.accent)
                    .withOpacity(OrbitColors.isDark ? 0.28 : 0.08),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(OrbitRadii.large),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('library-search'),
              onTap: _openSearch,
              child: SizedBox(
                height: 56,
                child: Row(
                  children: [
                    const SizedBox(width: OrbitSpacing.three),
                    IconBadge(
                      icon: Icons.search_rounded,
                      color: OrbitColors.accent,
                      filled: true,
                      size: 36,
                    ),
                    const SizedBox(width: OrbitSpacing.three),
                    Expanded(
                      child: Text(
                        'Search files',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: OrbitColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.tune_rounded,
                      size: 20,
                      color: OrbitColors.textSecondary.withOpacity(0.75),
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
    final filesLabel = summary.files == 1 ? '1 file' : '${summary.files} files';
    final foldersLabel =
        summary.folders == 1 ? '1 folder' : '${summary.folders} folders';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        0,
        OrbitSpacing.four,
        OrbitSpacing.three,
      ),
      child: OrbitPressable(
        key: const ValueKey('library-summary-card'),
        borderRadius: BorderRadius.circular(OrbitRadii.xl),
        semanticLabel:
            'Encrypted on this phone, $filesLabel, $foldersLabel. Opens Health.',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => const HealthScreen()),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: OrbitColors.heroGradient,
            borderRadius: BorderRadius.circular(OrbitRadii.xl),
            border: Border.all(color: OrbitColors.heroBorder),
            boxShadow: [
              BoxShadow(
                color: OrbitColors.accent.withOpacity(
                  OrbitColors.isDark ? 0.24 : 0.20,
                ),
                blurRadius: 28,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(OrbitRadii.xl - 1),
            child: Stack(
              children: [
                Positioned(
                  right: -34,
                  top: -48,
                  child: ExcludeSemantics(
                    child: Container(
                      width: 156,
                      height: 156,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: OrbitColors.textPrimary.withOpacity(0.07),
                          width: 22,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 34,
                  bottom: -62,
                  child: ExcludeSemantics(
                    child: Container(
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: OrbitColors.accentEdge.withOpacity(
                          OrbitColors.isDark ? 0.14 : 0.12,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OrbitSpacing.four + 2,
                    OrbitSpacing.four + 2,
                    OrbitSpacing.four,
                    OrbitSpacing.four + 2,
                  ),
                  child: Row(
                    children: [
                      IconBadge(
                        icon: Icons.lock_rounded,
                        color: OrbitColors.accent,
                        filled: true,
                        size: 52,
                      ),
                      const SizedBox(width: OrbitSpacing.three + 2),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ENCRYPTED ON THIS PHONE',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: OrbitColors.accent,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '$filesLabel · $foldersLabel',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  Icons.verified_user_rounded,
                                  size: 13,
                                  color: OrbitColors.textSecondary,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    'Zero-knowledge vault',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: OrbitSpacing.two),
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: OrbitColors.accentGradient,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.arrow_outward_rounded,
                          size: 20,
                          color: OrbitColors.onAccent,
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

  Widget _categoryStrip(BuildContext context, LibrarySummary summary) {
    const filters = [
      FileFilter.images,
      FileFilter.videos,
      FileFilter.audio,
      FileFilter.documents,
      FileFilter.other,
    ];
    int countFor(FileFilter filter) => switch (filter) {
          FileFilter.all => summary.files,
          FileFilter.images => summary.images,
          FileFilter.videos => summary.videos,
          FileFilter.audio => summary.audio,
          FileFilter.documents => summary.documents,
          FileFilter.other => summary.other,
        };
    final theme = Theme.of(context);
    final dark = OrbitColors.isDark;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = OrbitSpacing.three - 2;
        final available = constraints.maxWidth - OrbitSpacing.four * 2;
        final columns = available >= 552 ? 5 : 3;
        final tileWidth = (available - gap * (columns - 1)) / columns;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.one,
            OrbitSpacing.four,
            OrbitSpacing.one,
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
                    borderRadius: BorderRadius.circular(OrbitRadii.large),
                    semanticLabel: '${filter.label}, ${countFor(filter)} items',
                    onTap: () => _setFilter(
                      _filter == filter ? FileFilter.all : filter,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(OrbitSpacing.three),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(
                              OrbitColors.surfaceRaised,
                              filterTint(filter),
                              _filter == filter
                                  ? (dark ? 0.30 : 0.22)
                                  : (dark ? 0.14 : 0.07),
                            )!,
                            OrbitColors.surfaceRaised.withOpacity(0.94),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(OrbitRadii.large),
                        border: Border.all(
                          color: _filter == filter
                              ? filterTint(filter).withOpacity(0.8)
                              : filterTint(filter)
                                  .withOpacity(dark ? 0.22 : 0.18),
                          width: _filter == filter ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              IconBadge(
                                icon: filterIcon(filter),
                                color: filterTint(filter),
                                filled: _filter == filter,
                                size: 36,
                              ),
                              const Spacer(),
                              Icon(
                                _filter == filter
                                    ? Icons.check_circle_rounded
                                    : Icons.north_east_rounded,
                                size: 15,
                                color: _filter == filter
                                    ? filterTint(filter)
                                    : OrbitColors.textSecondary
                                        .withOpacity(0.55),
                              ),
                            ],
                          ),
                          const SizedBox(height: OrbitSpacing.three - 2),
                          Text(
                            '${countFor(filter)}',
                            maxLines: 1,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              height: 1.05,
                              color: _filter == filter
                                  ? filterTint(filter)
                                  : OrbitColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            filter.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: OrbitColors.textSecondary,
                            ),
                          ),
                        ],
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
          final label = index == 0 ? 'Library' : path[index - 1].name;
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

  Widget _filters(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.one,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final filter in FileFilter.values) ...[
                    FilterChip(
                      label: Text(filter.label),
                      selected: _filter == filter,
                      onSelected: (_) => _setFilter(filter),
                    ),
                    if (filter != FileFilter.values.last)
                      const SizedBox(width: OrbitSpacing.two),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: OrbitSpacing.one),
          DecoratedBox(
            decoration: BoxDecoration(
              color: OrbitColors.surfaceRaised,
              shape: BoxShape.circle,
              border: Border.all(color: OrbitColors.hairline),
            ),
            child: IconButton(
              key: const ValueKey('library-view-toggle'),
              tooltip: _grid ? 'Show list' : 'Show grid',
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

    if (ready.hasError) {
      return [message('Could not open the saved vault.')];
    }
    if (ready.isLoading) {
      return const [SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    if (_firstError) {
      return [message('Could not load the library.')];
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
              title: 'Nothing here yet',
              body: 'Tap Import to add files. They are encrypted on this '
                  'phone before they are stored, so your folder stays '
                  'private to this device.',
              secondaryLabel: 'New folder',
              onSecondary: _newFolder,
            ),
          ),
        ),
      ];
    }
    // Filters and grid mode work on loaded pages only. Rows past _rows
    // are not shown or searched until scrolling loads the next page.
    final visible = <NodeRow>[];
    final visibleLoadedIndexes = <int>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (_filter == FileFilter.all ||
          (row.kind == NodeKind.fileNode.index &&
              matchesFileFilter(row.name, _filter))) {
        visible.add(row);
        visibleLoadedIndexes.add(i);
      }
    }
    if (visible.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: OrbitEmptyState(
              icon: Icons.filter_alt_off_outlined,
              title: 'No files match this filter',
              body: 'Try another type, or show everything in this folder.',
              primaryLabel: 'Show all',
              onPrimary: () => _setFilter(FileFilter.all),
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
                  loadedIndex: visibleLoadedIndexes[index],
                  loadedCount: rows.length,
                  isLastVisible: index == visible.length - 1,
                );
                return _gridTile(
                  context,
                  visible[index],
                  _counts,
                  _sizes,
                );
              },
              childCount: visible.length,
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
                loadedIndex: visibleLoadedIndexes[index],
                loadedCount: rows.length,
                isLastVisible: index == visible.length - 1,
              );
              return _row(
                context,
                visible[index],
                _counts,
                _sizes,
              );
            },
            childCount: visible.length,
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
    final radius = BorderRadius.circular(OrbitRadii.large - 2);
    return Padding(
      key: ValueKey('row-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        0,
        OrbitSpacing.four,
        OrbitSpacing.two + 2,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: open
              ? LinearGradient(
                  colors: [
                    OrbitColors.accentSoft,
                    Color.lerp(
                      OrbitColors.accentSoft,
                      OrbitColors.accentAlt,
                      0.18,
                    )!,
                  ],
                )
              : OrbitColors.cardGradient,
          borderRadius: radius,
          border: Border.all(
            color: open
                ? OrbitColors.accent.withOpacity(0.5)
                : OrbitColors.hairline,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openRow(row),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 76),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.three,
                  vertical: OrbitSpacing.three - 2,
                ),
                child: Row(
                  children: [
                    _leadingTile(row, folder, size: 48),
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
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                    ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _subtitle(row, folder, counts, sizes),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    _rowMenu(row),
                    if (folder)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 22,
                        color: OrbitColors.textSecondary,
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

  Widget _gridTile(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final folder = row.kind == NodeKind.folder.index;
    final radius = BorderRadius.circular(OrbitRadii.large);
    return DecoratedBox(
      key: ValueKey('grid-${row.id}'),
      decoration: BoxDecoration(
        gradient: OrbitColors.cardGradient,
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
                    _leadingTile(row, folder, size: 52),
                    const Spacer(),
                    if (!folder) _rowMenu(row),
                  ],
                ),
                const SizedBox(height: OrbitSpacing.three),
                Text(
                  row.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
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
    return PopupMenuButton<_RowAction>(
      key: ValueKey('menu-${row.id}'),
      tooltip: 'More actions for ${row.name}',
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
          child: const Row(
            children: [
              Icon(Icons.edit_outlined, size: 20),
              SizedBox(width: 12),
              Text('Rename'),
            ],
          ),
        ),
        PopupMenuItem(
          key: ValueKey('menu-details-${row.id}'),
          value: _RowAction.details,
          child: const Row(
            children: [
              Icon(Icons.info_outline, size: 20),
              SizedBox(width: 12),
              Text('Details'),
            ],
          ),
        ),
        if (row.kind == NodeKind.fileNode.index)
          PopupMenuItem(
            key: ValueKey('menu-save-copy-${row.id}'),
            value: _RowAction.saveCopy,
            child: const Row(
              children: [
                Icon(Icons.download_outlined, size: 20),
                SizedBox(width: 12),
                Text('Save a copy'),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          key: ValueKey('menu-delete-${row.id}'),
          value: _RowAction.delete,
          child: Row(
            children: [
              Icon(Icons.delete_outline, size: 20, color: OrbitColors.danger),
              const SizedBox(width: 12),
              Text('Delete', style: TextStyle(color: OrbitColors.danger)),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _rename(NodeRow row) async {
    var edited = row.name;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename'),
        content: TextFormField(
          key: const ValueKey('rename-field'),
          initialValue: row.name,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (value) => edited = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('rename-save'),
            onPressed: () => Navigator.of(dialogContext).pop(edited),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final messenger = _messenger;
    try {
      await ref.read(vaultServiceProvider).rename(row.id, name);
      messenger.showSnackBar(const SnackBar(content: Text('Renamed.')));
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(_importFailed(error.message));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not rename that item.')),
      );
    }
  }

  void _showDetails(NodeRow row) {
    final path = ref.read(libraryPathProvider);
    final location = path.isEmpty
        ? 'Library'
        : 'Library / ${path.map((crumb) => crumb.name).join(' / ')}';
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
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Save a copy to',
      );
    } on Object {
      if (mounted) {
        _messenger.showSnackBar(
          const SnackBar(content: Text('Could not open the folder picker.')),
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
        SnackBar(content: Text('Saved ${p.basename(destination.path)}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(_importFailed(error.message));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save that file.')),
      );
    }
  }

  String _subtitle(
    NodeRow row,
    bool folder,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    if (folder) {
      final count = counts[row.id];
      if (count == null) return 'Folder';
      return count == 1 ? '1 item' : '$count items';
    }
    final size = sizes[row.id];
    final date = relativeDate(row.updatedPhysical);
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

  void _setFilter(FileFilter filter) {
    if (filter == _filter) return;
    HapticFeedback.selectionClick();
    setState(() => _filter = filter);
  }

  void _openFile(NodeRow row) {
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ViewerScreen(nodeId: row.id, name: row.name),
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
          folderName: path.isEmpty ? 'Library' : path.last.name,
        ),
      ),
    );
  }

  Future<void> _importFile() async {
    if (_staging) return;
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
            const SnackBar(content: Text('Could not open the file picker.')),
          );
        }
        return;
      }
      if (!mounted) return;
      if (native != null) {
        await _enqueueNativeDocuments(native);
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
            const SnackBar(content: Text('Could not open the file picker.')),
          );
        }
        return;
      }
      if (!mounted) return;
      await _enqueuePickedFiles(result);
    } finally {
      if (mounted) setState(() => _staging = false);
    }
  }

  Future<void> _enqueueNativeDocuments(List<PickedDocument> documents) async {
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
        firstFailure ??= 'Could not add that file.';
      }
    }
    _finishImport(added, documents.length, firstFailure, messenger);
  }

  Future<void> _enqueuePickedFiles(FilePickerResult? result) async {
    final picked = [
      for (final file in result?.files ?? const <PlatformFile>[])
        if (file.path != null) file,
    ];
    if (picked.isEmpty) {
      if (result != null && result.files.isNotEmpty) {
        _messenger.showSnackBar(
          const SnackBar(content: Text('Could not read that file.')),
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
        firstFailure ??= 'Could not add that file.';
      }
    }
    _finishImport(added, picked.length, firstFailure, messenger);
  }

  void _finishImport(
    int added,
    int total,
    String? firstFailure,
    ScaffoldMessengerState messenger,
  ) {
    if (!mounted) return;
    if (added == 0) {
      messenger.showSnackBar(
        _importFailed(firstFailure ?? 'Could not add that file.'),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    final message = added == 1
        ? 'Added to Transfers'
        : added == total
            ? 'Added $added files to Transfers'
            : 'Added $added of $total files to Transfers';
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'View',
          onPressed: () {
            ref.read(transfersOpenProvider.notifier).state = true;
          },
        ),
      ),
    );
    if (firstFailure != null && mounted) {
      messenger.showSnackBar(_importFailed(firstFailure));
    }
  }

  SnackBar _importFailed(String message) {
    return SnackBar(
      content: Text(message.isEmpty ? 'Could not add that file.' : message),
      action: SnackBarAction(label: 'OK', onPressed: () {}),
    );
  }

  Future<void> _newFolder() async {
    var name = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Folder name'),
          onChanged: (value) => name = value,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(name),
            child: const Text('Create'),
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
      messenger.showSnackBar(const SnackBar(content: Text('Folder created.')));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not create the folder.')),
      );
    }
  }

  Future<void> _delete(NodeRow row) async {
    final messenger = _messenger;
    final service = ref.read(vaultServiceProvider);
    try {
      await service.delete(row.id);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Moved to Trash.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undoDelete(service, messenger, row),
          ),
        ),
      );
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete that item.')),
      );
    }
  }

  Future<void> _undoDelete(
    VaultService service,
    ScaffoldMessengerState messenger,
    NodeRow row,
  ) async {
    try {
      await service.restoreNode(row.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${row.name}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not restore that item.')),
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
    final rows = <(IconData, String, String)>[
      (
        folder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
        'Type',
        folder ? 'Folder' : _fileTypeLabel(row.name),
      ),
      (
        Icons.saved_search_outlined,
        'Size',
        folder
            ? (itemCount == null
                ? '—'
                : itemCount == 1
                    ? '1 item'
                    : '$itemCount items')
            : (size == null ? '—' : formatBytes(size!)),
      ),
      (Icons.folder_outlined, 'Location', location),
      (
        Icons.schedule_outlined,
        'Modified',
        formatFullDate(row.updatedPhysical),
      ),
      (Icons.lock_outline, 'Stored', 'Encrypted before storage'),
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
              Text('Details', style: theme.textTheme.titleLarge),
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

  String _fileTypeLabel(String name) {
    final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    if (ext.isEmpty) return 'File';
    return '${ext.toUpperCase()} file';
  }
}
