import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/clean_surfaces.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'library_file_actions.dart';
import 'library_view_store.dart';
import 'move_copy_picker.dart';
import 'search_screen.dart';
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

/// File-type pages in swipe order.
const _photoFilters = [
  FileFilter.images,
  FileFilter.videos,
  FileFilter.documents,
  FileFilter.audio,
  FileFilter.other,
];

int _photoPageFor(FileFilter filter) {
  final i = _photoFilters.indexOf(filter);
  return i < 0 ? 0 : i;
}

/// Photos pager: swipe, or tap the bottom pill, to move between file types.
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, required this.filter});

  final FileFilter filter;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  late final PageController _controller =
      PageController(initialPage: _photoPageFor(widget.filter));
  var _page = 0;
  var _selecting = false;

  @override
  void initState() {
    super.initState();
    _page = _photoPageFor(widget.filter);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _goTo(int i) {
    if (i == _page || i < 0 || i >= _photoFilters.length) return;
    HapticFeedback.selectionClick();
    _controller.animateToPage(
      i,
      duration: OrbitMotion.duration(
        context,
        const Duration(milliseconds: 320),
      ),
      curve: OrbitMotion.emphasizedDecelerate,
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Scaffold(
      key: const ValueKey('category-page'),
      backgroundColor: OrbitColors.settingsBackground,
      body: SafeArea(
        top: false,
        child: PageView.builder(
          controller: _controller,
          itemCount: _photoFilters.length,
          onPageChanged: (i) {
            HapticFeedback.selectionClick();
            setState(() {
              _page = i;
              _selecting = false;
            });
          },
          itemBuilder: (context, i) {
            final filter = _photoFilters[i];
            final child = _CategoryFilterPage(
              key: ValueKey('category-filter-${filter.name}'),
              filter: filter,
              onSelectionChanged: (selecting) {
                if (!mounted || i != _page) return;
                if (_selecting != selecting) {
                  setState(() => _selecting = selecting);
                }
              },
            );
            return AnimatedBuilder(
              animation: _controller,
              builder: (context, pageChild) {
                if (MediaQuery.of(context).disableAnimations) {
                  return pageChild!;
                }
                final pos = _controller.hasClients &&
                        _controller.position.hasContentDimensions
                    ? (_controller.page ?? _page.toDouble())
                    : _page.toDouble();
                final delta = (i - pos).abs().clamp(0.0, 1.0);
                final scale = 1.0 - delta * 0.035;
                final opacity = 1.0 - delta * 0.16;
                return Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.center,
                    child: pageChild,
                  ),
                );
              },
              child: child,
            );
          },
        ),
      ),
      bottomNavigationBar: _selecting
          ? null
          : _PhotoFilterPill(
              controller: _controller,
              page: _page,
              onSelect: _goTo,
            ),
    );
  }
}

/// Pill segments in display order. Audio stays reachable by swipe and
/// through the menu segment, so the long labels keep readable widths.
const _pillFilters = [
  FileFilter.images,
  FileFilter.videos,
  FileFilter.documents,
  FileFilter.other,
];

/// Page index each pill segment highlights.
const _pillTargets = [0, 1, 2, 4];

/// Bottom pill for the photos pager, synced to the swipe position.
class _PhotoFilterPill extends StatelessWidget {
  const _PhotoFilterPill({
    required this.controller,
    required this.page,
    required this.onSelect,
  });

  final PageController controller;
  final int page;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final pos = controller.hasClients
            ? (controller.page ?? page.toDouble())
            : page.toDouble();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Container(
            decoration: BoxDecoration(
              color: OrbitColors.settingsCard,
              borderRadius: BorderRadius.circular(OrbitRadii.nav),
              border: Border.all(color: OrbitColors.settingsCardBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black
                      .withOpacity(OrbitColors.isDark ? 0.45 : 0.06),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: 72,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const weights = [2, 2, 3, 2, 2];
                    const totalWeight = 11.0;
                    const targets = [0, 1, 2, 4, 3];
                    final fullW = constraints.maxWidth;

                    final segLeft = <double>[];
                    final segWidth = <double>[];
                    var cursor = 0.0;
                    for (final w in weights) {
                      final width = fullW * (w / totalWeight);
                      segLeft.add(cursor);
                      segWidth.add(width);
                      cursor += width;
                    }

                    var wSum = 0.0;
                    var left = 0.0;
                    var width = 0.0;
                    for (var i = 0; i < targets.length; i++) {
                      final weight =
                          (1 - (pos - targets[i]).abs()).clamp(0.0, 1.0);
                      if (weight <= 0) continue;
                      left += segLeft[i] * weight;
                      width += segWidth[i] * weight;
                      wSum += weight;
                    }
                    final hasPill = wSum > 0;
                    if (hasPill) {
                      left /= wSum;
                      width /= wSum;
                    }

                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        if (hasPill)
                          Positioned(
                            left: left,
                            width: width,
                            top: 8,
                            bottom: 8,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: OrbitColors.accentSoft
                                      .withOpacity(wSum.clamp(0.0, 1.0)),
                                  borderRadius:
                                      BorderRadius.circular(OrbitRadii.full),
                                ),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            for (var i = 0; i < _pillFilters.length; i++)
                              Flexible(
                                flex: weights[i],
                                child: _segment(
                                  context,
                                  l10n,
                                  filter: _pillFilters[i],
                                  target: _pillTargets[i],
                                  pos: pos,
                                ),
                              ),
                            Flexible(
                              flex: weights[4],
                              child: _menuSegment(context, l10n, pos),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _segment(
    BuildContext context,
    AppLocalizations l10n, {
    required FileFilter filter,
    required int target,
    required double pos,
  }) {
    final label = localizedFilterLabel(filter, l10n);
    return _chip(
      context,
      label: label,
      glyph: filterGlyph(filter),
      target: target,
      pos: pos,
      semanticsKey: ValueKey('timeline-tab-${filter.name}'),
      onTap: () => onSelect(target),
    );
  }

  Widget _menuSegment(BuildContext context, AppLocalizations l10n, double pos) {
    return _chip(
      context,
      label: l10n.viewerMoreTooltip,
      glyph: OrbitGlyph.menu,
      target: _photoFilters.indexOf(FileFilter.audio),
      pos: pos,
      semanticsKey: const ValueKey('photo-filter-menu'),
      onTap: () => _openMenu(context),
    );
  }

  Widget _chip(
    BuildContext context, {
    required String label,
    required OrbitGlyph glyph,
    required int target,
    required double pos,
    required Key semanticsKey,
    required VoidCallback onTap,
  }) {
    final t = (1 - (pos - target).abs()).clamp(0.0, 1.0).toDouble();
    final color = Color.lerp(OrbitColors.textSecondary, OrbitColors.accent, t);
    return Semantics(
      button: true,
      selected: t > 0.5,
      label: label,
      child: InkWell(
        key: semanticsKey,
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  scale: 1.0 + 0.08 * t,
                  child: OrbitIcon(
                    glyph,
                    size: 24,
                    filled: t > 0.5,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.linear(
                    MediaQuery.textScalerOf(context)
                        .scale(1.0)
                        .clamp(1.0, 1.3)
                        .toDouble(),
                  ),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openMenu(BuildContext context) {
    HapticFeedback.selectionClick();
    final l10n = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      backgroundColor: OrbitColors.settingsBackground,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
        side: BorderSide(color: OrbitColors.settingsCardBorder),
      ),
      builder: (sheetContext) {
        Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: OrbitColors.settingsDivider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                CleanGroupCard(
                  dividers: false,
                  children: [
                    InkWell(
                      key: const ValueKey('photo-menu-audio'),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        onSelect(_photoFilters.indexOf(FileFilter.audio));
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: CleanMetrics.rowMinHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: CleanMetrics.rowHorizontalPadding,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              OrbitIcon(
                                OrbitGlyph.musicNote,
                                size: CleanMetrics.glyphSize,
                                color: OrbitColors.textPrimary,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  localizedFilterLabel(FileFilter.audio, l10n),
                                  style: Theme.of(sheetContext)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontSize: 15.5,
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
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CategoryFilterPage extends ConsumerStatefulWidget {
  const _CategoryFilterPage({
    super.key,
    required this.filter,
    required this.onSelectionChanged,
  });

  final FileFilter filter;
  final ValueChanged<bool> onSelectionChanged;

  @override
  ConsumerState<_CategoryFilterPage> createState() =>
      _CategoryFilterPageState();
}

class _CategoryFilterPageState extends ConsumerState<_CategoryFilterPage> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _scrollController = ScrollController();
  final _headerKeys = <String, GlobalKey>{};
  static const _heroExtent = 230.0;
  var _snapping = false;
  var _grid = true;
  StreamSubscription<Set<String>>? _hiddenSub;
  StreamSubscription<Set<String>>? _favoriteSub;
  Set<String> _hiddenIds = const {};
  Set<String> _favoriteIds = const {};
  final Set<String> _selected = {};
  Key? _selectionBusyKey;
  var _selectionActionInFlight = false;
  var _selecting = false;
  var _isDragging = false;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  GlobalKey _headerKeyFor(String label) =>
      _headerKeys.putIfAbsent(label, GlobalKey.new);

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
    widget.onSelectionChanged(_selecting);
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
    if (_selecting) widget.onSelectionChanged(false);
    super.dispose();
  }

  void _enterSelection(NodeRow row) {
    HapticFeedback.mediumImpact();
    setState(() {
      _selecting = true;
      _selected.add(row.id);
    });
    widget.onSelectionChanged(true);
  }

  void _endSelection() {
    if (!mounted) return;
    if (_selecting || _selected.isNotEmpty) {
      setState(() {
        _selecting = false;
        _selected.clear();
        _selectionBusyKey = null;
        _selectionActionInFlight = false;
      });
      widget.onSelectionChanged(false);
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
    const pinnedExtent = 60.0;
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
        child: ColoredBox(
          color: OrbitColors.settingsBackground,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            bottomNavigationBar: _selecting
                ? OrbitScrollVisibility(
                    visible: !_isDragging,
                    child: FileSelectionBar(
                      actions: _selectionActions(context),
                      busyKey: _selectionBusyKey,
                    ),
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
                child: OrbitScrollActivityTracker(
                  onDraggingChanged: (dragging) {
                    if (_isDragging == dragging || !mounted) return;
                    if (_selecting) {
                      setState(() => _isDragging = dragging);
                    } else {
                      _isDragging = dragging;
                    }
                  },
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        NotificationListener<ScrollEndNotification>(
                      onNotification: (notification) {
                        if (_snapping ||
                            !_scrollController.hasClients ||
                            MediaQuery.of(context).disableAnimations) {
                          return false;
                        }
                        if (notification.depth != 0) return false;
                        final offset = _scrollController.offset;
                        if (offset <= 0 || offset >= _heroExtent) return false;
                        final target = offset >= 48 ? _heroExtent : 0.0;
                        _snapping = true;
                        _scrollController
                            .animateTo(
                              target,
                              duration: const Duration(milliseconds: 240),
                              curve: orbitSamsungCurve,
                            )
                            .whenComplete(() => _snapping = false);
                        return false;
                      },
                      child: CustomScrollView(
                        controller: _scrollController,
                        slivers: [
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: _heroExtent,
                              child: Center(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    _selecting
                                        ? l10n.selectionCount(
                                            _selected.length,
                                          )
                                        : localizedFilterLabel(
                                            widget.filter,
                                            l10n,
                                          ),
                                    key: const ValueKey('category-title'),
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
                          if (_selecting) ...[
                            SliverAppBar(
                              pinned: true,
                              automaticallyImplyLeading: false,
                              toolbarHeight: 60,
                              titleSpacing: 0,
                              backgroundColor: OrbitColors.settingsBackground,
                              surfaceTintColor: Colors.transparent,
                              scrolledUnderElevation: 0,
                              leading: IconButton(
                                key: const ValueKey('selection-close'),
                                tooltip: l10n.actionCloseSelection,
                                icon: OrbitIcon(
                                  OrbitGlyph.close,
                                  size: 24,
                                  color: OrbitColors.textPrimary,
                                ),
                                onPressed: _endSelection,
                              ),
                              actions: [
                                TextButton(
                                  key: const ValueKey('selection-select-all'),
                                  onPressed: _toggleSelectAll,
                                  child: Text(
                                    allSelected
                                        ? l10n.actionClearAll
                                        : l10n.actionSelectAll,
                                    style: TextStyle(
                                      color: OrbitColors.accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            SliverAppBar(
                              pinned: true,
                              automaticallyImplyLeading: false,
                              toolbarHeight: 60,
                              titleSpacing: 0,
                              backgroundColor: OrbitColors.settingsBackground,
                              surfaceTintColor: Colors.transparent,
                              scrolledUnderElevation: 0,
                              leading: IconButton(
                                tooltip: l10n.actionBack,
                                icon: OrbitIcon(
                                  OrbitGlyph.chevronLeft,
                                  size: 26,
                                  color: OrbitColors.textPrimary,
                                ),
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              ),
                              actions: [
                                IconButton(
                                  key: const ValueKey('category-search'),
                                  tooltip: l10n.searchHint,
                                  icon: OrbitIcon(
                                    OrbitGlyph.search,
                                    size: 24,
                                    color: OrbitColors.textPrimary,
                                  ),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    Navigator.of(context).push<NodeRow>(
                                      OrbitPageRoute<NodeRow>(
                                        builder: (_) => const SearchScreen(),
                                      ),
                                    );
                                  },
                                ),
                                if (entries != null && entries.isNotEmpty)
                                  _viewToggle(),
                              ],
                            ),
                          ],
                          ..._body(
                            context,
                            files,
                            entries,
                            groups,
                            loadThumbnail,
                            constraints.maxWidth,
                          ),
                          const SliverToBoxAdapter(
                            child: SizedBox(height: 124),
                          ),
                        ],
                      ),
                    ),
                  ),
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
        glyph: OrbitGlyph.folder,
        label: l10n.actionMove,
        onTap: () => _moveSelection(entries, moving: true),
      ),
      SelectionAction(
        key: const ValueKey('selection-copy'),
        icon: Icons.copy_outlined,
        glyph: OrbitGlyph.copy,
        label: l10n.actionCopy,
        onTap: () => _moveSelection(entries, moving: false),
      ),
      SelectionAction(
        key: const ValueKey('selection-rename'),
        icon: Icons.edit_outlined,
        glyph: OrbitGlyph.edit,
        label: l10n.actionRename,
        onTap: () => _renameSelection(entries),
      ),
      SelectionAction(
        key: const ValueKey('selection-share'),
        icon: Icons.ios_share_rounded,
        glyph: OrbitGlyph.share,
        label: l10n.actionShare,
        onTap: () => _shareSelection(entries),
      ),
      SelectionAction(
        key: const ValueKey('selection-favorite'),
        icon: allFavorite ? Icons.star_rounded : Icons.star_border_rounded,
        glyph: OrbitGlyph.heart,
        filledGlyph: allFavorite,
        label: l10n.actionFavorite,
        onTap: () => _favoriteSelection(rows, allFavorite),
      ),
      SelectionAction(
        key: const ValueKey('selection-hide'),
        icon: Icons.visibility_off_outlined,
        glyph: OrbitGlyph.visibilityOff,
        label: l10n.actionHide,
        onTap: () => _hideSelection(rows),
      ),
      SelectionAction(
        key: const ValueKey('selection-compress'),
        icon: Icons.archive_outlined,
        glyph: OrbitGlyph.archive,
        label: l10n.actionCompress,
        onTap: () => _compressSelection(rows),
      ),
      SelectionAction(
        key: const ValueKey('selection-delete'),
        icon: Icons.delete_outline,
        glyph: OrbitGlyph.trash,
        label: l10n.actionDelete,
        danger: true,
        onTap: () => _deleteSelection(rows),
      ),
    ];
  }

  void _setSelectionBusy(Key key, bool busy) {
    if (!mounted) return;
    setState(() => _selectionBusyKey = busy ? key : null);
  }

  Future<void> _moveSelection(
    List<CategoryFileEntry> entries, {
    required bool moving,
  }) async {
    if (_selectionActionInFlight ||
        _selectionBusyKey != null ||
        entries.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    try {
      final outcome = await Navigator.of(context).push<MoveCopyOutcome>(
        OrbitPageRoute(
          builder: (_) => MoveCopyPicker(
            nodeIds: [for (final entry in entries) entry.row.id],
            moving: moving,
          ),
        ),
      );
      if (!mounted || outcome == null) return;
      OrbitToast.showOn(_messenger, outcome.message);
      if (outcome.success) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _renameSelection(List<CategoryFileEntry> entries) async {
    if (_selectionActionInFlight ||
        _selectionBusyKey != null ||
        entries.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    const key = ValueKey('selection-rename');
    try {
      final rows = [for (final entry in entries) entry.row];
      if (rows.length == 1) {
        await renameNodeWithDialog(
          context,
          ref,
          _messenger,
          rows.single,
          onBusy: (busy) => _setSelectionBusy(key, busy),
          onRenamed: () {
            if (mounted) _endSelection();
          },
        );
        return;
      }
      final ok = await batchRenameNodes(
        context,
        ref,
        _messenger,
        rows,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _shareSelection(List<CategoryFileEntry> entries) async {
    if (_selectionActionInFlight ||
        _selectionBusyKey != null ||
        entries.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    const key = ValueKey('selection-share');
    try {
      final ok = await shareNodes(
        context,
        ref,
        _messenger,
        [for (final entry in entries) entry.row],
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _favoriteSelection(
    List<NodeRow> rows,
    bool allFavorite,
  ) async {
    if (_selectionActionInFlight || _selectionBusyKey != null || rows.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    const key = ValueKey('selection-favorite');
    try {
      final ok = await setFavoriteNodes(
        ref,
        _messenger,
        [for (final row in rows) row.id],
        !allFavorite,
        context.l10n,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _hideSelection(List<NodeRow> rows) async {
    if (_selectionActionInFlight || _selectionBusyKey != null || rows.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    const key = ValueKey('selection-hide');
    try {
      final ok = await hideNodes(
        ref,
        _messenger,
        rows,
        context.l10n,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _compressSelection(List<NodeRow> rows) async {
    if (_selectionActionInFlight || _selectionBusyKey != null || rows.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    const key = ValueKey('selection-compress');
    try {
      final ok = await compressNodes(
        ref,
        _messenger,
        rows,
        context.l10n,
        parentId: null,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _deleteSelection(List<NodeRow> rows) async {
    if (_selectionActionInFlight || _selectionBusyKey != null || rows.isEmpty) {
      return;
    }
    _selectionActionInFlight = true;
    const key = ValueKey('selection-delete');
    try {
      final ok = await deleteNodes(
        context,
        ref,
        _messenger,
        rows,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) _endSelection();
    } finally {
      _selectionActionInFlight = false;
    }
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

  Widget _viewToggle() {
    return IconButton(
      key: const ValueKey('category-view-toggle'),
      icon: OrbitIcon(
        _grid ? OrbitGlyph.list : OrbitGlyph.library,
        size: 22,
        color: OrbitColors.textPrimary,
      ),
      tooltip: _grid
          ? context.l10n.libraryShowListTooltip
          : context.l10n.libraryShowGridTooltip,
      onPressed: () => setState(() => _grid = !_grid),
    );
  }

  List<Widget> _body(
    BuildContext context,
    AsyncValue<List<CategoryFileEntry>> files,
    List<CategoryFileEntry>? entries,
    List<CategoryDateGroup> groups,
    ThumbnailLoader loadThumbnail,
    double width,
  ) {
    final l10n = context.l10n;
    if (files.hasError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: CleanEmptyCard(
            glyph: OrbitGlyph.alert,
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
          child: CleanEmptyCard(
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
    return _grid
        ? _gridSlivers(context, groups, loadThumbnail, width)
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
    return buildTimelineDateHeader(
      headerKey: _headerKeyFor(group.label),
      label: group.label,
      textKey: ValueKey('category-date-${group.label}'),
      allSelected:
          group.entries.every((entry) => _selected.contains(entry.row.id)),
      selecting: _selecting,
      onToggle: () => _toggleSection(group.entries),
      extent: timelineDateHeaderExtent(context),
    );
  }

  List<Widget> _gridSlivers(
    BuildContext context,
    List<CategoryDateGroup> groups,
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
    return [
      for (final group in groups) ...[
        _sectionHeader(context, group),
        _gridSliver(group, columns, loadThumbnail),
      ],
    ];
  }

  Widget _gridSliver(
    CategoryDateGroup group,
    int columns,
    ThumbnailLoader loadThumbnail,
  ) {
    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 1,
        crossAxisSpacing: 1,
        childAspectRatio: 1,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final entry = group.entries[index];
          return CleanPhotoTile(
            key: ValueKey('category-item-${entry.row.id}'),
            nodeId: entry.row.id,
            name: entry.row.name,
            bytes: entry.size,
            isVideo: matchesFileFilter(entry.row.name, FileFilter.videos),
            loadThumbnail: loadThumbnail,
            heroTag: 'category-${entry.row.id}',
            onTap: () => _onEntryTap(entry),
            onLongPress: () => _enterSelection(entry.row),
            selecting: _selecting,
            selected: _selected.contains(entry.row.id),
          );
        },
        childCount: group.entries.length,
      ),
    );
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

  Widget _rowMenuButton(CategoryFileEntry entry) {
    return IconButton(
      key: ValueKey('menu-${entry.row.id}'),
      tooltip: context.l10n.libraryMoreActionsTooltip(entry.row.name),
      icon: OrbitIcon(
        OrbitGlyph.more,
        size: 19,
        color: OrbitColors.textSecondary,
      ),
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
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.page,
            0,
            OrbitSpacing.page,
            OrbitSpacing.three,
          ),
          sliver: CleanSliverCard(
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (index.isOdd) {
                    return const CleanDivider(indent: 74);
                  }
                  return _listRow(
                    context,
                    group.entries[index ~/ 2],
                    loadThumbnail,
                  );
                },
                childCount: group.entries.length * 2 - 1,
              ),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _listRow(
    BuildContext context,
    CategoryFileEntry entry,
    ThumbnailLoader loadThumbnail,
  ) {
    final row = entry.row;
    final selected = _selected.contains(row.id);
    final isVideo = matchesFileFilter(row.name, FileFilter.videos);
    final isAudio = matchesFileFilter(row.name, FileFilter.audio);
    Widget thumb = ThumbnailImage(
      nodeId: row.id,
      name: row.name,
      size: 44,
      borderRadius: OrbitRadii.small,
      loadThumbnail: loadThumbnail,
    );
    if (isVideo) {
      thumb = Stack(
        alignment: Alignment.center,
        children: [
          thumb,
          ExcludeSemantics(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: OrbitViewerColors.chrome.withOpacity(0.55),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const OrbitIcon(
                OrbitGlyph.play,
                size: 13,
                color: OrbitViewerColors.text,
              ),
            ),
          ),
        ],
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        color: selected ? OrbitColors.accentSoft : Colors.transparent,
        child: InkWell(
          key: ValueKey('category-item-${row.id}'),
          onTap: () => _onEntryTap(entry),
          onLongPress: () => _enterSelection(row),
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
                    ),
                    const SizedBox(width: OrbitSpacing.two),
                  ],
                  thumb,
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
                          _meta(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: orbitTabularStyle(
                            Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: OrbitColors.textSecondary,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isAudio) ...[
                    const SizedBox(width: OrbitSpacing.two),
                    ExcludeSemantics(
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: OrbitColors.settingsSubtleButton,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: OrbitColors.settingsCardBorder,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: OrbitIcon(
                          OrbitGlyph.play,
                          size: 16,
                          color: OrbitColors.textPrimary,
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
    final time = timelineTimeLabel(entry.row.updatedPhysical, context.l10n);
    final size = entry.size;
    return size == null ? time : '${formatBytes(size)} · $time';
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
      OrbitPageRoute(
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: gallery,
          initialIndex: initialIndex,
          heroTag: tapped >= 0 ? 'category-${row.id}' : null,
        ),
      ),
    );
  }
}

/// Time label for a row under a dated section heading.
String timelineTimeLabel(int millis, AppLocalizations l10n) {
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final sameDay =
      time.year == now.year && time.month == now.month && time.day == now.day;
  return sameDay ? formatClock(time) : relativeDate(millis, l10n: l10n);
}

/// Height for the compact pinned date header, growing with text scale.
double timelineDateHeaderExtent(BuildContext context) {
  final scaled = MediaQuery.textScalerOf(context).scale(20);
  return (scaled * 1.35 + 20).clamp(60.0, 120.0).toDouble();
}

/// Pinned, compact date heading shared by the Recent and Category timelines.
SliverPersistentHeader buildTimelineDateHeader({
  required GlobalKey headerKey,
  required String label,
  required Key textKey,
  required bool allSelected,
  required bool selecting,
  required VoidCallback onToggle,
  required double extent,
}) {
  return SliverPersistentHeader(
    pinned: true,
    delegate: _TimelineDateHeaderDelegate(
      headerKey: headerKey,
      label: label,
      textKey: textKey,
      allSelected: allSelected,
      selecting: selecting,
      onToggle: onToggle,
      extent: extent,
    ),
  );
}

class _TimelineDateHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _TimelineDateHeaderDelegate({
    required this.headerKey,
    required this.label,
    required this.textKey,
    required this.allSelected,
    required this.selecting,
    required this.onToggle,
    required this.extent,
  });

  final GlobalKey headerKey;
  final String label;
  final Key textKey;
  final bool allSelected;
  final bool selecting;
  final VoidCallback onToggle;
  final double extent;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return SizedBox.expand(
      key: headerKey,
      child: Semantics(
        header: true,
        child: ColoredBox(
          color: OrbitColors.settingsBackground,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: overlapsContent
                  ? Border(
                      bottom: BorderSide(color: OrbitColors.settingsDivider),
                    )
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: OrbitSpacing.page,
                end: OrbitSpacing.one,
              ),
              child: Row(
                children: [
                  if (selecting)
                    IconButton(
                      key: ValueKey('section-select-$label'),
                      tooltip: l10n.actionSelectAll,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      onPressed: onToggle,
                      icon: TimelineSelectionCheck(
                        selected: allSelected,
                        overMedia: true,
                        size: 22,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      label,
                      key: textKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 15.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: OrbitColors.textSecondary,
                      ),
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

  @override
  bool shouldRebuild(covariant _TimelineDateHeaderDelegate oldDelegate) =>
      oldDelegate.headerKey != headerKey ||
      oldDelegate.label != label ||
      oldDelegate.textKey != textKey ||
      oldDelegate.allSelected != allSelected ||
      oldDelegate.selecting != selecting ||
      oldDelegate.onToggle != onToggle ||
      oldDelegate.extent != extent;
}

/// Circle check indicator used for section, row and tile selection.
class TimelineSelectionCheck extends StatelessWidget {
  const TimelineSelectionCheck({
    super.key,
    required this.selected,
    this.size = 22,
    this.overMedia = false,
  });

  final bool selected;
  final double size;
  final bool overMedia;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final bg = selected
        ? OrbitColors.accent
        : overMedia
            ? Colors.transparent
            : OrbitColors.settingsCard;
    final border = selected
        ? OrbitColors.accent
        : overMedia
            ? Colors.white.withOpacity(0.85)
            : OrbitColors.textSecondary.withOpacity(0.45);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(
          color: border,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? OrbitIcon(
              OrbitGlyph.check,
              size: size * 0.65,
              color: OrbitColors.onAccent,
            )
          : null,
    );
  }
}

/// Calm focus-block sliver matching [CleanGroupCard] for lazy list timelines.
class CleanSliverCard extends StatelessWidget {
  const CleanSliverCard({super.key, required this.sliver});

  final Widget sliver;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final radius = BorderRadius.circular(CleanMetrics.cardRadius);
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: OrbitColors.settingsCard,
        borderRadius: radius,
      ),
      sliver: DecoratedSliver(
        decoration: ShapeDecoration(
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: OrbitColors.settingsCardBorder),
          ),
        ),
        sliver: sliver,
      ),
    );
  }
}

/// Calm horizontal filter chip bar matching the Settings segmented look.
/// Restrained masonry grid tile with 10dp corners, subtle bottom-right size
/// scrim, and crisp selection checkmark.
class CleanPhotoTile extends StatelessWidget {
  const CleanPhotoTile({
    super.key,
    required this.nodeId,
    required this.name,
    required this.loadThumbnail,
    required this.onTap,
    required this.onLongPress,
    this.bytes,
    this.isVideo = false,
    this.selecting = false,
    this.selected = false,
    this.aspectRatio = 1.0,
    this.cellWidth,
    this.cellHeight,
    this.onAspectRatio,
    this.heroTag,
  });

  final String nodeId;
  final String name;
  final ThumbnailLoader loadThumbnail;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final int? bytes;
  final bool isVideo;
  final bool selecting;
  final bool selected;
  final double aspectRatio;
  final double? cellWidth;
  final double? cellHeight;
  final ValueChanged<double>? onAspectRatio;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    const radius = BorderRadius.zero;
    final animDuration = OrbitMotion.duration(context, OrbitMotion.fast);
    final width = cellWidth;
    final height = cellHeight;
    if (width != null && height != null) {
      return _tile(context, radius, animDuration, width, height);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth;
        final clamped = aspectRatio.clamp(0.5, 2.0).toDouble();
        return _tile(context, radius, animDuration, size, size / clamped);
      },
    );
  }

  Widget _tile(
    BuildContext context,
    BorderRadius radius,
    Duration animDuration,
    double size,
    double height,
  ) {
    Widget child = SizedBox(
      width: size,
      height: height,
      child: ExcludeSemantics(
        child: ThumbnailImage(
          nodeId: nodeId,
          name: name,
          size: size,
          height: height,
          borderRadius: 0,
          loadThumbnail: loadThumbnail,
          onAspectRatio: onAspectRatio,
          heroTag: heroTag,
        ),
      ),
    );
    if (selecting || selected) {
      child = AnimatedPadding(
        duration: animDuration,
        curve: OrbitMotion.emphasizedDecelerate,
        padding: EdgeInsets.all(selected ? 4 : 0),
        child: AnimatedScale(
          scale: selected ? 0.93 : 1.0,
          duration: animDuration,
          curve: OrbitMotion.emphasizedDecelerate,
          child: child,
        ),
      );
    }
    return Stack(
      children: [
        GestureDetector(
          onLongPress: onLongPress,
          child: OrbitPressable(
            borderRadius: radius,
            scale: 0.96,
            haptic: false,
            semanticLabel: name,
            onTap: onTap,
            child: child,
          ),
        ),
        if (selected)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: OrbitColors.accent, width: 2),
                ),
              ),
            ),
          ),
        if (selecting)
          Positioned(
            top: 6,
            left: 6,
            child: IgnorePointer(
              child: TimelineSelectionCheck(
                key: ValueKey('select-check-$nodeId'),
                selected: selected,
                size: 21,
                overMedia: true,
              ),
            ),
          ),
        if (isVideo)
          const Positioned(
            left: 6,
            bottom: 6,
            child: IgnorePointer(
              child: Stack(
                children: [
                  Positioned(
                    left: 1,
                    top: 1,
                    child: OrbitIcon(
                      OrbitGlyph.play,
                      color: Colors.black54,
                      size: 15,
                    ),
                  ),
                  OrbitIcon(
                    OrbitGlyph.play,
                    color: Colors.white,
                    size: 15,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Quiet empty state inside a [CleanGroupCard] with a monochrome 21dp glyph
/// instead of a large tinted circle blob.
class CleanEmptyCard extends StatelessWidget {
  const CleanEmptyCard({
    super.key,
    this.glyph,
    this.icon,
    required this.title,
    required this.body,
    this.primaryLabel,
    this.onPrimary,
    this.primaryKey,
    this.secondaryLabel,
    this.onSecondary,
    this.iconColor,
  }) : assert(glyph != null || icon != null);

  final OrbitGlyph? glyph;
  final IconData? icon;
  final String title;
  final String body;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final Key? primaryKey;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = iconColor ?? OrbitColors.textSecondary;
    return Center(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.page,
          vertical: OrbitSpacing.three,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: CleanGroupCard(
            dividers: false,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            children: [
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: OrbitColors.settingsSubtleButton,
                    shape: BoxShape.circle,
                    border: Border.all(color: OrbitColors.settingsCardBorder),
                  ),
                  alignment: Alignment.center,
                  child: glyph != null
                      ? OrbitIcon(
                          glyph!,
                          size: CleanMetrics.glyphSize,
                          color: fg,
                        )
                      : Icon(
                          icon,
                          size: CleanMetrics.glyphSize,
                          color: fg,
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: OrbitColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  color: OrbitColors.textSecondary,
                  height: 1.45,
                ),
              ),
              if (primaryLabel != null || secondaryLabel != null) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: OrbitSpacing.two,
                  runSpacing: OrbitSpacing.two,
                  alignment: WrapAlignment.center,
                  children: [
                    if (primaryLabel != null)
                      FilledButton(
                        key: primaryKey,
                        style: FilledButton.styleFrom(
                          backgroundColor: OrbitColors.settingsCta,
                          foregroundColor: OrbitColors.settingsCtaForeground,
                          disabledBackgroundColor:
                              OrbitColors.settingsSubtleButton,
                          disabledForegroundColor: OrbitColors.textSecondary,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 11,
                          ),
                        ),
                        onPressed: onPrimary,
                        child: Text(primaryLabel!),
                      ),
                    if (secondaryLabel != null)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: OrbitColors.settingsSubtleButton,
                          foregroundColor: OrbitColors.textPrimary,
                          disabledForegroundColor: OrbitColors.textSecondary,
                          side: BorderSide(
                            color: OrbitColors.settingsCardBorder,
                          ),
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 11,
                          ),
                        ),
                        onPressed: onSecondary,
                        child: Text(secondaryLabel!),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Consistent calm pill search field matching [CleanGroupCard] surfaces.
class CleanSearchField extends StatelessWidget {
  const CleanSearchField({
    super.key,
    this.fieldKey,
    this.clearKey,
    required this.controller,
    this.focusNode,
    this.autofocus = false,
    required this.hintText,
    required this.hasQuery,
    this.focused = false,
    this.gradient,
    required this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.clearTooltip,
  });

  final Key? fieldKey;
  final Key? clearKey;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final String hintText;
  final bool hasQuery;
  final bool focused;
  final Gradient? gradient;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final String? clearTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedContainer(
      duration: OrbitMotion.duration(context, OrbitMotion.fast),
      constraints: const BoxConstraints(minHeight: 44),
      padding: EdgeInsets.only(
        left: 14,
        right: hasQuery && onClear != null ? 4 : 14,
      ),
      decoration: BoxDecoration(
        color: gradient == null ? OrbitColors.settingsCard : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(OrbitRadii.full),
        border: Border.all(
          color: focused
              ? OrbitColors.settingsSegmentBorder
              : gradient != null
                  ? OrbitColors.accent.withOpacity(0.35)
                  : OrbitColors.settingsCardBorder,
        ),
      ),
      child: Row(
        children: [
          OrbitIcon(
            OrbitGlyph.search,
            size: 19,
            color: OrbitColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              textInputAction: TextInputAction.search,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 15,
                color: OrbitColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 15,
                  color: OrbitColors.textSecondary,
                ),
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
              ),
              onChanged: onChanged,
              onSubmitted: onSubmitted,
            ),
          ),
          if (hasQuery && onClear != null)
            IconButton(
              key: clearKey,
              tooltip: clearTooltip ?? context.l10n.searchClearTooltip,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              padding: EdgeInsets.zero,
              onPressed: () {
                HapticFeedback.selectionClick();
                onClear!();
              },
              icon: OrbitIcon(
                OrbitGlyph.close,
                size: 17,
                color: OrbitColors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
