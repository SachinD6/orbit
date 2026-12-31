import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/clean_surfaces.dart';
import '../ui/clean_timeline.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'safe_folder_store.dart';
import 'selection_bar.dart';

enum _SafeGateState { checking, unlocked, locked, noDeviceLock }

class _SafeFolderGroup {
  const _SafeFolderGroup(this.label, this.nodes);

  final String label;
  final List<NodeRow> nodes;
}

/// Authenticated container for sensitive files kept out of normal browsing.
/// Always requires device credential authentication before revealing entries
/// and re-locks whenever the app moves to the background.
class SafeFolderScreen extends ConsumerStatefulWidget {
  const SafeFolderScreen({super.key});

  @override
  ConsumerState<SafeFolderScreen> createState() => _SafeFolderScreenState();
}

class _SafeFolderScreenState extends ConsumerState<SafeFolderScreen>
    with WidgetsBindingObserver {
  _SafeGateState _gate = _SafeGateState.checking;
  StreamSubscription<List<NodeRow>>? _nodesSub;
  List<NodeRow> _nodes = const [];
  var _nodesLoaded = false;
  var _authenticating = false;
  final Set<String> _selected = <String>{};
  Key? _selectionBusyKey;
  var _selectionActionInFlight = false;
  bool get _selecting => _selected.isNotEmpty;
  StateController<int>? _safeSecureCounter;
  Route<void>? _openViewerRoute;
  final List<({String id, String name})> _folderPath = [];
  bool get _atSafeRoot => _folderPath.isEmpty;
  static const double _heroExtent = 230.0;
  final _scrollController = ScrollController();
  final _headerKeys = <String, GlobalKey>{};
  final _collapsed = ValueNotifier<bool>(false);
  var _grid = true;

  GlobalKey _headerKeyFor(String label) =>
      _headerKeys.putIfAbsent(label, GlobalKey.new);

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final collapsed = _scrollController.offset >= _heroExtent - 24;
    if (_collapsed.value != collapsed) {
      _collapsed.value = collapsed;
    }
  }

  @override
  void initState() {
    super.initState();
    _safeSecureCounter = ref.read(safeFolderSecureActiveProvider.notifier);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    _enterWindowProtection();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_authenticate());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nodesSub?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _collapsed.dispose();
    _exitWindowProtection();
    super.dispose();
  }

  void _enterWindowProtection() {
    final counter = _safeSecureCounter;
    if (counter == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      counter.state++;
    });
  }

  void _exitWindowProtection() {
    final counter = _safeSecureCounter;
    if (counter == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (counter.state > 0) counter.state--;
      } on Object {
        // ProviderScope may already be disposed during teardown.
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_gate == _SafeGateState.unlocked) {
        _nodesSub?.cancel();
        _nodesSub = null;
        final viewer = _openViewerRoute;
        _openViewerRoute = null;
        if (viewer != null && viewer.isActive && mounted) {
          Navigator.of(context).removeRoute(viewer);
        }
        if (mounted) {
          setState(() {
            _gate = _SafeGateState.locked;
            _nodes = const [];
            _nodesLoaded = false;
            _folderPath.clear();
            _selected.clear();
            _selectionBusyKey = null;
            _selectionActionInFlight = false;
          });
        }
      }
    }
  }

  Future<void> _authenticate() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _gate = _SafeGateState.checking;
    });
    final l10n = context.l10n;
    final service = ref.read(appLockServiceProvider);
    try {
      final secure = await service.isDeviceSecure();
      if (!mounted) return;
      if (!secure) {
        setState(() {
          _gate = _SafeGateState.noDeviceLock;
          _authenticating = false;
        });
        return;
      }
      final ok = await service.authenticate(
        title: l10n.homeSafeFolder,
        subtitle: l10n.safeFolderAuthSubtitle,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _gate = _SafeGateState.locked;
          _authenticating = false;
        });
        return;
      }
      _startWatching();
      setState(() {
        _gate = _SafeGateState.unlocked;
        _authenticating = false;
        _selected.clear();
        _selectionBusyKey = null;
        _selectionActionInFlight = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _gate = _SafeGateState.locked;
        _authenticating = false;
      });
    }
  }

  void _startWatching() {
    _nodesSub?.cancel();
    final db = ref.read(databaseProvider);
    final stream = _atSafeRoot
        ? SafeFolderStore(db).watchNodes()
        : db.watchChildrenOf(_folderPath.last.id);
    _nodesSub = stream.listen((rows) {
      if (!mounted || _gate != _SafeGateState.unlocked) return;
      final live = {for (final row in rows) row.id};
      setState(() {
        _nodes = rows;
        _nodesLoaded = true;
        _selected.removeWhere((id) => !live.contains(id));
      });
    });
  }

  void _openNestedFolder(NodeRow row) {
    setState(() {
      _folderPath.add((id: row.id, name: row.name));
      _nodes = const [];
      _nodesLoaded = false;
      _selected.clear();
      _selectionBusyKey = null;
      _headerKeys.clear();
    });
    _startWatching();
  }

  void _popNestedFolder() {
    if (_folderPath.isEmpty) return;
    setState(() {
      _folderPath.removeLast();
      _nodes = const [];
      _nodesLoaded = false;
      _selected.clear();
      _selectionBusyKey = null;
      _headerKeys.clear();
    });
    _startWatching();
  }

  void _openRow(NodeRow row) {
    HapticFeedback.selectionClick();
    if (row.kind == NodeKind.folder.index) {
      _openNestedFolder(row);
      return;
    }
    final images = [
      for (final node in _nodes)
        if (node.kind == NodeKind.fileNode.index &&
            matchesFileFilter(node.name, FileFilter.images))
          GalleryEntry(nodeId: node.id, name: node.name),
    ];
    final tapped = images.indexWhere((entry) => entry.nodeId == row.id);
    final route = OrbitPageRoute<void>(
      builder: (context) => ViewerScreen(
        nodeId: row.id,
        name: row.name,
        gallery: tapped >= 0 && images.length > 1 ? images : null,
        initialIndex: tapped >= 0 ? tapped : 0,
        heroTag: tapped >= 0 ? 'safe-folder-${row.id}' : null,
      ),
    );
    _openViewerRoute = route;
    Navigator.of(context).push<void>(route).whenComplete(() {
      if (identical(_openViewerRoute, route)) _openViewerRoute = null;
    });
  }

  void _toggleSelected(NodeRow row) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.add(row.id)) _selected.remove(row.id);
    });
  }

  void _toggleSection(_SafeFolderGroup group) {
    HapticFeedback.selectionClick();
    setState(() {
      final ids = [for (final node in group.nodes) node.id];
      if (ids.every(_selected.contains)) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  void _endSelection() {
    if (_selectionActionInFlight || _selected.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selected.clear();
      _selectionBusyKey = null;
    });
  }

  void _toggleSelectAll() {
    final allSelected = _nodes.isNotEmpty &&
        _nodes.every((node) => _selected.contains(node.id));
    HapticFeedback.selectionClick();
    setState(() {
      if (allSelected) {
        _selected.clear();
      } else {
        _selected.addAll([for (final node in _nodes) node.id]);
      }
    });
  }

  List<SelectionAction> _selectionActions(BuildContext context) {
    if (!_atSafeRoot) return const [];
    final l10n = context.l10n;
    return [
      SelectionAction(
        key: const ValueKey('selection-remove'),
        icon: Icons.lock_open_outlined,
        glyph: OrbitGlyph.lockOpen,
        label: l10n.safeFolderRemoveAction,
        onTap: _removeSelected,
      ),
    ];
  }

  Future<void> _removeSelected() async {
    if (_selectionActionInFlight || _selected.isEmpty) return;
    final l10n = context.l10n;
    final ids = [..._selected];
    final names = [
      for (final row in _nodes)
        if (ids.contains(row.id)) row.name,
    ];
    _selectionActionInFlight = true;
    if (mounted) {
      setState(() => _selectionBusyKey = const ValueKey('selection-remove'));
    }
    try {
      await SafeFolderStore(ref.read(databaseProvider)).removeAll(ids);
      if (!mounted) return;
      OrbitToast.show(
        context,
        names.length == 1
            ? l10n.safeFolderRemoved(names.single)
            : l10n.safeFolderRemovedMany(names.length),
      );
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.safeFolderRemoveFailed);
    } finally {
      _selectionActionInFlight = false;
      if (mounted) {
        setState(() {
          _selected.clear();
          _selectionBusyKey = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final loaded = _gate == _SafeGateState.unlocked && _nodesLoaded;
    final showContent = loaded && _nodes.isNotEmpty;
    final groups = showContent
        ? _groupNodes(_sortedNodes(), l10n)
        : const <_SafeFolderGroup>[];
    final sections = [
      for (final group in groups)
        TimelineSection(
          _headerKeyFor(group.label),
          DateTime.fromMillisecondsSinceEpoch(
            group.nodes.first.updatedPhysical,
          ),
        ),
    ];
    final titleText = _selecting
        ? l10n.selectionCount(_selected.length)
        : (_atSafeRoot ? l10n.homeSafeFolder : _folderPath.last.name);
    final allSelected = _nodes.isNotEmpty &&
        _nodes.every((node) => _selected.contains(node.id));
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    const pinnedExtent = 60.0;
    return PopScope(
      canPop: !_selecting && _atSafeRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selecting) {
          _endSelection();
        } else if (!_atSafeRoot) {
          _popNestedFolder();
        }
      },
      child: ColoredBox(
        color: OrbitColors.settingsBackground,
        child: Scaffold(
          key: const ValueKey('safe-folder-screen'),
          backgroundColor: Colors.transparent,
          bottomNavigationBar: _selecting && _atSafeRoot
              ? FileSelectionBar(
                  actions: _selectionActions(context),
                  busyKey: _selectionBusyKey,
                )
              : null,
          body: SafeArea(
            top: false,
            child: OrbitTimelineScroll(
              controller: _scrollController,
              sections: sections,
              topOffset: pinnedExtent + timelineDateHeaderExtent(context),
              labelFor: (date) =>
                  '${monthShort(l10n, date.month)} ${date.year}',
              child: OrbitExpandableHeaderSnap(
                controller: _scrollController,
                collapseExtent: _heroExtent,
                child: LayoutBuilder(
                  builder: (context, constraints) => CustomScrollView(
                    key: _gate == _SafeGateState.unlocked
                        ? const ValueKey('safe-folder-content')
                        : null,
                    controller: _scrollController,
                    slivers: [
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: _heroExtent,
                          child: Center(
                            child: ValueListenableBuilder<bool>(
                              valueListenable: _collapsed,
                              builder: (context, collapsed, _) => Semantics(
                                header: true,
                                child: Text(
                                  titleText,
                                  key: collapsed
                                      ? null
                                      : const ValueKey('safe-folder-title'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: cleanTitleStyle(context)
                                      ?.copyWith(fontSize: 42),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _appBar(
                        context,
                        l10n,
                        titleText: titleText,
                        showContent: showContent,
                        allSelected: allSelected,
                      ),
                      ..._bodySlivers(
                        context,
                        l10n,
                        loaded: loaded,
                        groups: groups,
                        loadThumbnail: loadThumbnail,
                        width: constraints.maxWidth,
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 124)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  SliverAppBar _appBar(
    BuildContext context,
    AppLocalizations l10n, {
    required String titleText,
    required bool showContent,
    required bool allSelected,
  }) {
    const pinnedExtent = 60.0;
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      toolbarHeight: pinnedExtent,
      titleSpacing: 0,
      backgroundColor: OrbitColors.settingsBackground,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      leading: IconButton(
        key: _selecting
            ? const ValueKey('selection-close')
            : const ValueKey('safe-folder-back'),
        tooltip: _selecting ? l10n.actionCloseSelection : l10n.actionBack,
        icon: OrbitIcon(
          _selecting ? OrbitGlyph.close : OrbitGlyph.chevronLeft,
          size: 26,
          color: OrbitColors.textPrimary,
        ),
        onPressed: _selecting
            ? _endSelection
            : (_atSafeRoot
                ? () => Navigator.of(context).maybePop()
                : _popNestedFolder),
      ),
      title: ValueListenableBuilder<bool>(
        valueListenable: _collapsed,
        builder: (context, collapsed, _) {
          if (!collapsed) return const SizedBox.shrink();
          return Semantics(
            header: true,
            child: Text(
              titleText,
              key: const ValueKey('safe-folder-title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: cleanTitleStyle(context),
            ),
          );
        },
      ),
      actions: [
        if (_selecting)
          TextButton(
            key: const ValueKey('selection-select-all'),
            onPressed: _toggleSelectAll,
            child: Text(
              allSelected ? l10n.actionClearAll : l10n.actionSelectAll,
              style: TextStyle(
                color: OrbitColors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else if (showContent)
          _viewToggle(),
      ],
    );
  }

  Widget _viewToggle() {
    final l10n = context.l10n;
    return IconButton(
      key: const ValueKey('safe-folder-view-toggle'),
      tooltip:
          _grid ? l10n.libraryShowListTooltip : l10n.libraryShowGridTooltip,
      icon: OrbitIcon(
        _grid ? OrbitGlyph.list : OrbitGlyph.library,
        size: 22,
        color: OrbitColors.textPrimary,
      ),
      onPressed: () => setState(() => _grid = !_grid),
    );
  }

  List<Widget> _bodySlivers(
    BuildContext context,
    AppLocalizations l10n, {
    required bool loaded,
    required List<_SafeFolderGroup> groups,
    required ThumbnailLoader loadThumbnail,
    required double width,
  }) {
    if (_gate == _SafeGateState.checking) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: OrbitLoadingBlock(key: ValueKey('safe-folder-loading')),
        ),
      ];
    }
    if (_gate == _SafeGateState.noDeviceLock) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: CleanEmptyCard(
            key: const ValueKey('safe-folder-no-lock'),
            glyph: OrbitGlyph.lock,
            title: l10n.safeFolderNoLockTitle,
            body: l10n.safeFolderNoLockBody,
            primaryKey: const ValueKey('safe-folder-retry'),
            primaryLabel: l10n.actionTryAgain,
            onPrimary: _authenticate,
          ),
        ),
      ];
    }
    if (_gate == _SafeGateState.locked) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: CleanEmptyCard(
            key: const ValueKey('safe-folder-locked'),
            glyph: OrbitGlyph.lock,
            title: l10n.safeFolderLockedTitle,
            body: l10n.safeFolderLockedBody,
            primaryKey: const ValueKey('safe-folder-unlock'),
            primaryLabel: l10n.safeFolderUnlock,
            onPrimary: _authenticate,
          ),
        ),
      ];
    }
    if (!loaded) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: OrbitLoadingBlock(key: ValueKey('safe-folder-loading')),
        ),
      ];
    }
    if (groups.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: CleanEmptyCard(
            key: const ValueKey('safe-folder-empty'),
            glyph: OrbitGlyph.lock,
            title: l10n.safeFolderEmptyTitle,
            body: l10n.safeFolderEmptyBody,
          ),
        ),
      ];
    }
    return _grid
        ? _gridSlivers(context, groups, loadThumbnail, width)
        : _listSlivers(context, groups, loadThumbnail);
  }

  List<Widget> _gridSlivers(
    BuildContext context,
    List<_SafeFolderGroup> groups,
    ThumbnailLoader loadThumbnail,
    double width,
  ) {
    final columns = width >= 900
        ? 6
        : width >= 640
            ? 5
            : width >= 340
                ? 4
                : 3;
    const spacing = 1.0;
    final tileSize = (width - (columns - 1) * spacing) / columns;
    return [
      for (final group in groups) ...[
        _sectionHeader(context, group),
        SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) => _gridTile(
              context,
              group.nodes[index],
              tileSize,
              loadThumbnail,
            ),
            childCount: group.nodes.length,
          ),
        ),
      ],
    ];
  }

  Widget _sectionHeader(BuildContext context, _SafeFolderGroup group) {
    final allSelected = group.nodes.isNotEmpty &&
        group.nodes.every((node) => _selected.contains(node.id));
    return buildTimelineDateHeader(
      headerKey: _headerKeyFor(group.label),
      label: group.label,
      textKey: ValueKey('safe-folder-date-${group.label}'),
      allSelected: allSelected,
      selecting: _selecting,
      onToggle: () => _toggleSection(group),
      extent: timelineDateHeaderExtent(context),
    );
  }

  Widget _gridTile(
    BuildContext context,
    NodeRow row,
    double tileSize,
    ThumbnailLoader loadThumbnail,
  ) {
    final isFolder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    if (isFolder) {
      return Semantics(
        selected: selected,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Material(
              key: ValueKey('safe-folder-row-${row.id}'),
              color: OrbitColors.settingsCard,
              child: InkWell(
                onTap: () {
                  if (_selecting) {
                    _toggleSelected(row);
                    return;
                  }
                  _openRow(row);
                },
                onLongPress: () => _toggleSelected(row),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TypeTile(name: row.name, folder: true, size: 56),
                      const SizedBox(height: OrbitSpacing.two),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: OrbitColors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (selected)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: OrbitColors.accent, width: 2),
                    ),
                  ),
                ),
              ),
            if (_selecting)
              Positioned(
                top: 6,
                left: 6,
                child: IgnorePointer(
                  child: TimelineSelectionCheck(
                    key: ValueKey('select-check-${row.id}'),
                    selected: selected,
                    size: 21,
                    overMedia: true,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    final isImage = matchesFileFilter(row.name, FileFilter.images);
    return CleanPhotoTile(
      key: ValueKey('safe-folder-row-${row.id}'),
      nodeId: row.id,
      name: row.name,
      tileSize: tileSize,
      isVideo: matchesFileFilter(row.name, FileFilter.videos),
      loadThumbnail: loadThumbnail,
      selecting: _selecting,
      selected: selected,
      heroTag: isImage ? 'safe-folder-${row.id}' : null,
      onTap: () {
        if (_selecting) {
          _toggleSelected(row);
          return;
        }
        _openRow(row);
      },
      onLongPress: () => _toggleSelected(row),
    );
  }

  List<Widget> _listSlivers(
    BuildContext context,
    List<_SafeFolderGroup> groups,
    ThumbnailLoader loadThumbnail,
  ) {
    return [
      for (final group in groups) ...[
        _sectionHeader(context, group),
        CleanSliverList(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.page,
            0,
            OrbitSpacing.page,
            OrbitSpacing.three,
          ),
          dividerIndent: 74,
          itemCount: group.nodes.length,
          itemBuilder: (context, index) =>
              _row(context, group.nodes[index], loadThumbnail),
        ),
      ],
    ];
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    ThumbnailLoader loadThumbnail,
  ) {
    final l10n = context.l10n;
    final isFolder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    return Semantics(
      selected: selected,
      child: Material(
        key: ValueKey('safe-folder-row-${row.id}'),
        color: selected ? OrbitColors.accentSoft : Colors.transparent,
        child: InkWell(
          onTap: () {
            if (_selecting) {
              _toggleSelected(row);
              return;
            }
            _openRow(row);
          },
          onLongPress: () => _toggleSelected(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: CleanMetrics.rowMinHeight + 2,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                CleanMetrics.rowHorizontalPadding - 2,
                10,
                OrbitSpacing.two,
                10,
              ),
              child: Row(
                children: [
                  if (_selecting) ...[
                    TimelineSelectionCheck(
                      key: ValueKey('select-check-${row.id}'),
                      selected: selected,
                      size: 22,
                    ),
                    const SizedBox(width: OrbitSpacing.two),
                  ],
                  if (isFolder)
                    TypeTile(name: row.name, folder: true, size: 44)
                  else
                    FileTile(
                      nodeId: row.id,
                      name: row.name,
                      size: 44,
                      loadThumbnail: loadThumbnail,
                    ),
                  const SizedBox(width: 14),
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
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: OrbitColors.textPrimary,
                                    height: 1.3,
                                  ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFolder ? l10n.commonFolder : l10n.homeSafeFolder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: OrbitColors.textSecondary,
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
      ),
    );
  }

  List<NodeRow> _sortedNodes() {
    final sorted = [..._nodes];
    sorted.sort((a, b) {
      final byUpdated = b.updatedPhysical.compareTo(a.updatedPhysical);
      if (byUpdated != 0) return byUpdated;
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return sorted;
  }

  List<_SafeFolderGroup> _groupNodes(
    List<NodeRow> nodes,
    AppLocalizations l10n,
  ) {
    final groups = <_SafeFolderGroup>[];
    String? label;
    for (final node in nodes) {
      final next = formatTimelineDate(node.updatedPhysical, l10n: l10n);
      if (next != label) {
        label = next;
        groups.add(_SafeFolderGroup(next, [node]));
      } else {
        groups.last.nodes.add(node);
      }
    }
    return groups;
  }
}
