import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'library_file_actions.dart';
import 'library_view_store.dart';
import 'move_copy_picker.dart';
import 'search_screen.dart';
import 'selection_bar.dart';

int _compareCategoryEntries(CategoryFileEntry a, CategoryFileEntry b) {
  final ra = a.row;
  final rb = b.row;
  final byPhysical = rb.updatedPhysical.compareTo(ra.updatedPhysical);
  if (byPhysical != 0) return byPhysical;
  final byCounter = rb.updatedCounter.compareTo(ra.updatedCounter);
  if (byCounter != 0) return byCounter;
  final byDevice = ra.updatedDevice.compareTo(rb.updatedDevice);
  if (byDevice != 0) return byDevice;
  return ra.id.compareTo(rb.id);
}

String _thumbnailFingerprintOf(NodeRow row) =>
    '${row.kind}:${row.name}:${row.updatedPhysical}:${row.updatedCounter}';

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
    final duration = OrbitMotion.duration(
      context,
      const Duration(milliseconds: 320),
    );
    if (duration == Duration.zero) {
      _controller.jumpToPage(i);
    } else {
      _controller.animateToPage(
        i,
        duration: duration,
        curve: OrbitMotion.emphasizedDecelerate,
      );
    }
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
          physics: _selecting ? const NeverScrollableScrollPhysics() : null,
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
    final labels = <String>[
      for (final filter in _pillFilters) localizedFilterLabel(filter, l10n),
      l10n.viewerMoreTooltip,
    ];
    final glyphs = <OrbitGlyph>[
      for (final filter in _pillFilters) filterGlyph(filter),
      OrbitGlyph.menu,
    ];
    final keys = <Key>[
      for (final filter in _pillFilters)
        ValueKey('timeline-tab-${filter.name}'),
      const ValueKey('photo-filter-menu'),
    ];
    final audioIndex = _photoFilters.indexOf(FileFilter.audio);
    final targets = <int>[..._pillTargets, audioIndex];
    const weights = [2, 2, 3, 2, 2];
    const totalWeight = 11.0;
    final boxDecoration = BoxDecoration(
      color: OrbitColors.settingsCard,
      borderRadius: BorderRadius.circular(OrbitRadii.nav),
      border: Border.all(color: OrbitColors.settingsCardBorder),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(OrbitColors.isDark ? 0.45 : 0.06),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Container(
        decoration: boxDecoration,
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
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
                final highlightTargets = [0, 1, 2, 4, 3];
                return AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    final pos = controller.hasClients &&
                            controller.position.hasContentDimensions
                        ? (controller.page ?? page.toDouble())
                        : page.toDouble();
                    var wSum = 0.0;
                    var left = 0.0;
                    var width = 0.0;
                    for (var i = 0; i < highlightTargets.length; i++) {
                      final weight = (1 - (pos - highlightTargets[i]).abs())
                          .clamp(0.0, 1.0);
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
                            for (var i = 0; i < labels.length; i++)
                              Flexible(
                                flex: weights[i],
                                child: _chip(
                                  context,
                                  label: labels[i],
                                  glyph: glyphs[i],
                                  target: targets[i],
                                  pos: pos,
                                  semanticsKey: keys[i],
                                  onTap: i < _pillFilters.length
                                      ? () => onSelect(_pillTargets[i])
                                      : () => _openMenu(context),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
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
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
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
  final _collapsed = ValueNotifier<bool>(false);
  static const _heroExtent = 230.0;
  static const _categoryPageSize = 200;
  static const _maxWindowItems = 800;
  static const _prefetchPixels = 800.0;
  static const _bucketDebounceDuration = Duration(milliseconds: 150);

  var _grid = true;
  StreamSubscription<List<CategoryFileEntry>>? _firstPageSub;
  StreamSubscription<Set<String>>? _hiddenSub;
  StreamSubscription<Set<String>>? _favoriteSub;
  Set<String> _hiddenIds = const {};
  Set<String> _favoriteIds = const {};
  List<CategoryFileEntry> _entries = const [];
  Set<String> _firstPageIds = const {};
  List<TimelineMonthBucket> _monthBuckets = const [];
  String? _afterCursorOverride;
  String? _beforeCursorOverride;
  var _hasMoreAfter = false;
  var _hasMoreBefore = false;
  var _loadingAfter = false;
  var _loadingBefore = false;
  var _firstLoaded = false;
  var _loadError = false;
  var _jumped = false;
  var _suppressBeforeUntilScroll = false;
  var _windowGeneration = 0;
  var _firstPageSubGeneration = 0;
  var _revalidationGeneration = 0;
  var _pageLoadScheduled = false;
  Timer? _bucketsDebounce;
  var _bucketsRefreshInFlight = false;
  var _bucketsRefreshPending = false;
  var _bucketsGeneration = 0;
  double _lastViewportWidth = 390.0;

  final Set<String> _selected = {};
  final Map<String, CategoryFileEntry> _selectedEntriesById = {};
  Key? _selectionBusyKey;
  var _selectionActionInFlight = false;
  var _actionMenuInFlight = false;
  String? _busyNodeId;
  var _selecting = false;
  var _isDragging = false;

  @visibleForTesting
  int get debugLoadedCount => _entries.length;

  @visibleForTesting
  bool get debugHasMoreAfter => _hasMoreAfter;

  @visibleForTesting
  bool get debugHasMoreBefore => _hasMoreBefore;

  @visibleForTesting
  List<TimelineMonthBucket> get debugMonthBuckets => _monthBuckets;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  GlobalKey _headerKeyFor(String label) =>
      _headerKeys.putIfAbsent(label, GlobalKey.new);

  void _pruneHeaderKeys(Iterable<CategoryDateGroup> groups) {
    final active = {for (final group in groups) group.label};
    _headerKeys.removeWhere((label, _) => !active.contains(label));
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final collapsed = _scrollController.offset >= _heroExtent - 24;
    if (_collapsed.value != collapsed) {
      _collapsed.value = collapsed;
    }
    if (_suppressBeforeUntilScroll &&
        _scrollController.offset > _prefetchPixels) {
      _suppressBeforeUntilScroll = false;
    }
    _maybeTriggerPaging();
  }

  void _maybeTriggerPaging() {
    if (!_firstLoaded ||
        _loadError ||
        _entries.isEmpty ||
        !_scrollController.hasClients ||
        _pageLoadScheduled ||
        _loadingAfter ||
        _loadingBefore) {
      return;
    }
    final position = _scrollController.position;
    if (position.extentAfter <= _prefetchPixels && _hasMoreAfter) {
      _pageLoadScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pageLoadScheduled = false;
        if (mounted) unawaited(_loadMoreAfter());
      });
    } else if (!_suppressBeforeUntilScroll &&
        _scrollController.offset <= _prefetchPixels &&
        _hasMoreBefore) {
      _pageLoadScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pageLoadScheduled = false;
        if (mounted) unawaited(_loadMoreBefore());
      });
    }
  }

  void _subscribeFirstPage() {
    _firstPageSub?.cancel();
    final subGen = ++_firstPageSubGeneration;
    final db = ref.read(databaseProvider);
    _firstPageSub = db
        .watchCategoryFilesFirstPage(widget.filter, limit: _categoryPageSize)
        .listen(
      (page) {
        if (!mounted || subGen != _firstPageSubGeneration) return;
        _applyFirstPage(page);
      },
      onError: (Object _) {
        if (!mounted || subGen != _firstPageSubGeneration) return;
        setState(() => _loadError = true);
      },
    );
  }

  void _applyFirstPage(List<CategoryFileEntry> page) {
    final pageIds = {for (final entry in page) entry.row.id};
    final hasMorePage = page.length >= _categoryPageSize;
    if (!_firstLoaded) {
      setState(() {
        _entries = page;
        _firstPageIds = pageIds;
        _afterCursorOverride = null;
        _beforeCursorOverride = null;
        _hasMoreAfter = hasMorePage;
        _hasMoreBefore = false;
        _jumped = false;
        _firstLoaded = true;
        _loadError = false;
      });
      unawaited(_refreshBuckets());
      return;
    }
    if (_hasMoreBefore || _jumped) {
      _refreshSelectedEntriesFrom(page);
      if (_entries.isNotEmpty) {
        _scheduleWindowRevalidation(
          [for (final entry in _entries) entry.row.id],
          dropMissingFromEntries: true,
        );
      } else if (_selected.isNotEmpty) {
        _scheduleWindowRevalidation(_selected.toList(growable: false));
      }
      _scheduleRefreshBuckets();
      return;
    }
    final previousFirstPageIds = _firstPageIds;
    final preserved = <CategoryFileEntry>[];
    if (hasMorePage && page.isNotEmpty) {
      final seen = <String>{...pageIds};
      final lastEntry = page.last;
      for (final entry in _entries) {
        if (!seen.add(entry.row.id)) continue;
        if (previousFirstPageIds.contains(entry.row.id) &&
            _compareCategoryEntries(entry, lastEntry) <= 0) {
          continue;
        }
        preserved.add(entry);
      }
    }
    var combined = [...page, ...preserved];
    if (preserved.isNotEmpty) combined.sort(_compareCategoryEntries);
    var hasMoreAfter = preserved.isNotEmpty ? _hasMoreAfter : hasMorePage;
    if (combined.length > _maxWindowItems) {
      combined = combined.sublist(0, _maxWindowItems);
      hasMoreAfter = true;
    }
    final liveIds = {for (final entry in combined) entry.row.id};
    _refreshSelectedEntriesFrom(combined);
    setState(() {
      _entries = combined;
      _firstPageIds = pageIds;
      if (!hasMoreAfter) _afterCursorOverride = null;
      _hasMoreAfter = hasMoreAfter;
      _loadError = false;
      if (!_hasMoreAfter && _selected.isNotEmpty) {
        _selected.removeWhere((id) => !liveIds.contains(id));
        _selectedEntriesById.removeWhere((id, _) => !_selected.contains(id));
      }
    });
    if (preserved.isNotEmpty || _selected.isNotEmpty) {
      final revalidateIds = <String>{
        for (final entry in preserved) entry.row.id,
        ..._selected,
      };
      _scheduleWindowRevalidation(
        revalidateIds.toList(growable: false),
        dropMissingFromEntries: preserved.isNotEmpty,
      );
    }
    _scheduleRefreshBuckets();
  }

  void _refreshSelectedEntriesFrom(Iterable<CategoryFileEntry> entries) {
    if (_selected.isEmpty) return;
    for (final entry in entries) {
      if (_selected.contains(entry.row.id)) {
        _selectedEntriesById[entry.row.id] = entry;
      }
    }
  }

  void _scheduleWindowRevalidation(
    List<String> ids, {
    bool dropMissingFromEntries = false,
  }) {
    if (ids.isEmpty) return;
    final windowGen = _windowGeneration;
    final revalGen = ++_revalidationGeneration;
    final queriedSet = ids.toSet();
    unawaited(
      ref
          .read(databaseProvider)
          .categoryEntriesByIds(queriedSet, filter: widget.filter)
          .then((fresh) {
        if (!mounted ||
            windowGen != _windowGeneration ||
            revalGen != _revalidationGeneration) {
          return;
        }
        final freshById = {for (final entry in fresh) entry.row.id: entry};
        var changed = false;
        final nextEntries = <CategoryFileEntry>[];
        for (final entry in _entries) {
          final id = entry.row.id;
          if (!queriedSet.contains(id)) {
            nextEntries.add(entry);
            continue;
          }
          final updated = freshById[id];
          if (updated == null) {
            if (dropMissingFromEntries) {
              changed = true;
              continue;
            }
            nextEntries.add(entry);
            continue;
          }
          if (updated.row.name != entry.row.name ||
              updated.row.parentId != entry.row.parentId ||
              updated.row.updatedPhysical != entry.row.updatedPhysical ||
              updated.row.updatedCounter != entry.row.updatedCounter ||
              updated.size != entry.size) {
            changed = true;
          }
          nextEntries.add(updated);
        }
        var selectionChanged = false;
        for (final id in queriedSet) {
          if (!_selected.contains(id)) continue;
          final updated = freshById[id];
          if (updated == null) {
            _selected.remove(id);
            _selectedEntriesById.remove(id);
            selectionChanged = true;
          } else {
            _selectedEntriesById[id] = updated;
          }
        }
        if (changed) {
          nextEntries.sort(_compareCategoryEntries);
        }
        if (changed || selectionChanged) {
          setState(() {
            if (changed) _entries = nextEntries;
            if (selectionChanged && _selected.isEmpty) _selecting = false;
          });
          if (selectionChanged && _selected.isEmpty) {
            widget.onSelectionChanged(false);
          }
        }
      }).catchError((Object _) {}),
    );
  }

  void _scheduleRefreshBuckets() {
    _bucketsDebounce?.cancel();
    _bucketsDebounce = Timer(_bucketDebounceDuration, () {
      _bucketsDebounce = null;
      if (mounted) unawaited(_refreshBuckets());
    });
  }

  Future<void> _refreshBuckets() async {
    if (_bucketsRefreshInFlight) {
      _bucketsRefreshPending = true;
      return;
    }
    _bucketsRefreshInFlight = true;
    _bucketsRefreshPending = false;
    try {
      while (mounted) {
        final gen = ++_bucketsGeneration;
        try {
          final buckets = await ref.read(databaseProvider).categoryMonthBuckets(
                widget.filter,
                tzOffsetMillis: DateTime.now().timeZoneOffset.inMilliseconds,
              );
          if (!mounted || gen != _bucketsGeneration) return;
          setState(() => _monthBuckets = buckets);
        } on Object {
          // Scrubber buckets are optional navigation metadata; keep prior list.
        }
        if (!_bucketsRefreshPending) return;
        _bucketsRefreshPending = false;
      }
    } finally {
      _bucketsRefreshInFlight = false;
    }
  }

  double _estimateEntriesHeight(
    List<CategoryFileEntry> slice,
    CategoryFileEntry? boundaryEntry,
  ) {
    if (slice.isEmpty || !mounted) return 0.0;
    final headerExtent = timelineDateHeaderExtent(context);
    final width = _lastViewportWidth;
    final columns = width >= 900
        ? 6
        : width >= 640
            ? 5
            : width >= 340
                ? 4
                : 3;
    const spacing = 1.0;
    final tileSize = (width - (columns - 1) * spacing) / columns;
    final groups = groupCategoryEntriesByDate(slice);
    var total = groups.length * headerExtent;
    if (boundaryEntry != null &&
        groups.last.label ==
            categoryDateHeading(boundaryEntry.row.updatedPhysical)) {
      total -= headerExtent;
    }
    if (_grid) {
      for (final group in groups) {
        final rows = (group.entries.length / columns).ceil();
        if (rows > 0) {
          total += rows * tileSize + (rows - 1) * spacing;
        }
      }
    } else {
      for (final group in groups) {
        total += group.entries.length * (CleanMetrics.rowMinHeight + 2);
        total += OrbitSpacing.three;
      }
    }
    return total > 0 ? total : 0.0;
  }

  Future<void> _loadMoreAfter() async {
    if (_loadingAfter || _loadingBefore || !_hasMoreAfter || _entries.isEmpty) {
      return;
    }
    final gen = _windowGeneration;
    final cursor =
        _afterCursorOverride ?? categoryPageCursorOf(_entries.last.row);
    setState(() => _loadingAfter = true);
    try {
      final result = await ref.read(databaseProvider).categoryFilesPageResult(
            widget.filter,
            limit: _categoryPageSize,
            afterCursor: cursor,
            excludeIds: _hiddenIds,
          );
      if (!mounted || gen != _windowGeneration) return;
      final page = result.entries;
      final existingIds = {for (final entry in _entries) entry.row.id};
      final unique = [
        for (final entry in page)
          if (existingIds.add(entry.row.id)) entry,
      ];
      _refreshSelectedEntriesFrom(unique);
      var nextEntries = [..._entries, ...unique];
      var hasMoreBefore = _hasMoreBefore;
      var jumped = _jumped;
      var evictedDelta = 0.0;
      if (nextEntries.length > _maxWindowItems) {
        final evictedCount = nextEntries.length - _maxWindowItems;
        final evicted = nextEntries.sublist(0, evictedCount);
        nextEntries = nextEntries.sublist(evictedCount);
        evictedDelta = _estimateEntriesHeight(evicted, nextEntries.first);
        hasMoreBefore = true;
        jumped = true;
      }
      final nextOverride =
          unique.isEmpty && result.hasMore ? result.nextCursor : null;
      setState(() {
        _entries = nextEntries;
        _afterCursorOverride = nextOverride;
        _hasMoreAfter = result.hasMore;
        _hasMoreBefore = hasMoreBefore;
        _jumped = jumped;
        _loadingAfter = false;
      });
      if (unique.isEmpty &&
          result.hasMore &&
          nextOverride != null &&
          nextOverride != cursor) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _windowGeneration) unawaited(_loadMoreAfter());
        });
      } else if (evictedDelta > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _windowGeneration) return;
          if (!_scrollController.hasClients) return;
          final target = (_scrollController.offset - evictedDelta)
              .clamp(0.0, _scrollController.position.maxScrollExtent)
              .toDouble();
          if ((_scrollController.offset - target).abs() > 0.5) {
            _scrollController.jumpTo(target);
          }
        });
      }
    } on Object {
      if (!mounted || gen != _windowGeneration) return;
      setState(() => _loadingAfter = false);
    }
  }

  Future<void> _loadMoreBefore() async {
    if (_loadingBefore ||
        _loadingAfter ||
        !_hasMoreBefore ||
        _entries.isEmpty) {
      return;
    }
    final gen = _windowGeneration;
    final cursor =
        _beforeCursorOverride ?? categoryPageCursorOf(_entries.first.row);
    setState(() => _loadingBefore = true);
    try {
      final result = await ref.read(databaseProvider).categoryFilesPageResult(
            widget.filter,
            limit: _categoryPageSize,
            beforeCursor: cursor,
            excludeIds: _hiddenIds,
          );
      if (!mounted || gen != _windowGeneration) return;
      final page = result.entries;
      final existingIds = {for (final entry in _entries) entry.row.id};
      final unique = [
        for (final entry in page)
          if (existingIds.add(entry.row.id)) entry,
      ];
      if (unique.isEmpty) {
        final nextOverride = result.hasMore ? result.nextCursor : null;
        setState(() {
          _beforeCursorOverride = nextOverride;
          _hasMoreBefore = result.hasMore;
          _jumped = result.hasMore;
          _loadingBefore = false;
        });
        if (result.hasMore && nextOverride != null && nextOverride != cursor) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && gen == _windowGeneration) {
              unawaited(_loadMoreBefore());
            }
          });
        }
        return;
      }
      _refreshSelectedEntriesFrom(unique);
      final addedDelta = _estimateEntriesHeight(unique, _entries.first);
      var nextEntries = [...unique, ..._entries];
      var hasMoreAfter = _hasMoreAfter;
      if (nextEntries.length > _maxWindowItems) {
        nextEntries = nextEntries.sublist(0, _maxWindowItems);
        hasMoreAfter = true;
      }
      setState(() {
        _entries = nextEntries;
        _beforeCursorOverride = null;
        _hasMoreBefore = result.hasMore;
        _hasMoreAfter = hasMoreAfter;
        _jumped = result.hasMore;
        _loadingBefore = false;
      });
      if (addedDelta > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _windowGeneration) return;
          if (!_scrollController.hasClients) return;
          final target = (_scrollController.offset + addedDelta)
              .clamp(0.0, _scrollController.position.maxScrollExtent)
              .toDouble();
          if ((_scrollController.offset - target).abs() > 0.5) {
            _scrollController.jumpTo(target);
          }
        });
      }
    } on Object {
      if (!mounted || gen != _windowGeneration) return;
      setState(() => _loadingBefore = false);
    }
  }

  Future<void> _jumpToMonth(TimelineMonthBucket bucket) async {
    final gen = ++_windowGeneration;
    _loadingAfter = false;
    _loadingBefore = false;
    _pageLoadScheduled = false;
    _afterCursorOverride = null;
    _beforeCursorOverride = null;
    _jumped = true;
    _suppressBeforeUntilScroll = true;
    try {
      final result = await ref.read(databaseProvider).categoryFilesPageResult(
            widget.filter,
            limit: _categoryPageSize,
            atOrBeforePhysicalMillis: bucket.maxUpdatedPhysical,
            excludeIds: _hiddenIds,
          );
      if (!mounted || gen != _windowGeneration) return;
      _refreshSelectedEntriesFrom(result.entries);
      setState(() {
        _entries = result.entries;
        _hasMoreBefore = bucket.cumulativeOffset > 0;
        _hasMoreAfter = result.hasMore;
        _firstLoaded = true;
        _loadError = false;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } on Object {
      if (!mounted || gen != _windowGeneration) return;
      setState(() => _loadError = true);
    }
  }

  void _toggleSection(List<CategoryFileEntry> entries) {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = true;
      final ids = [for (final entry in entries) entry.row.id];
      if (ids.every(_selected.contains)) {
        _selected.removeAll(ids);
        for (final id in ids) {
          _selectedEntriesById.remove(id);
        }
      } else {
        for (final entry in entries) {
          _selected.add(entry.row.id);
          _selectedEntriesById[entry.row.id] = entry;
        }
      }
    });
    widget.onSelectionChanged(_selecting);
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    final db = ref.read(databaseProvider);
    _hiddenSub = db.watchHiddenIds().listen((ids) {
      if (!mounted) return;
      setState(() {
        _hiddenIds = ids;
        _selected.removeWhere(ids.contains);
        _selectedEntriesById.removeWhere((id, _) => ids.contains(id));
      });
      _scheduleRefreshBuckets();
    });
    _favoriteSub = db.watchFavoriteIds().listen((ids) {
      if (!mounted) return;
      if (_selecting) {
        setState(() => _favoriteIds = ids);
      } else {
        _favoriteIds = ids;
      }
    });
    _subscribeFirstPage();
  }

  @override
  void dispose() {
    _bucketsDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _collapsed.dispose();
    _firstPageSub?.cancel();
    _hiddenSub?.cancel();
    _favoriteSub?.cancel();
    super.dispose();
  }

  CategoryFileEntry? _findEntry(String id) {
    for (final entry in _entries) {
      if (entry.row.id == id) return entry;
    }
    return _selectedEntriesById[id];
  }

  void _enterSelection(NodeRow row) {
    HapticFeedback.mediumImpact();
    final entry = _findEntry(row.id) ?? CategoryFileEntry(row: row);
    setState(() {
      _selecting = true;
      _selected.add(row.id);
      _selectedEntriesById[row.id] = entry;
    });
    widget.onSelectionChanged(true);
  }

  void _endSelection() {
    if (!mounted) return;
    if (_selecting || _selected.isNotEmpty) {
      setState(() {
        _selecting = false;
        _selected.clear();
        _selectedEntriesById.clear();
        _selectionBusyKey = null;
        _selectionActionInFlight = false;
      });
      widget.onSelectionChanged(false);
    }
  }

  void _toggleSelected(NodeRow row) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selected.add(row.id)) {
        _selectedEntriesById[row.id] =
            _findEntry(row.id) ?? CategoryFileEntry(row: row);
      } else {
        _selected.remove(row.id);
        _selectedEntriesById.remove(row.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final sortPrefs = ref.watch(
      libraryViewProvider.select(
        (s) => (s.sortField, s.ascending, s.foldersFirst),
      ),
    );
    final settings = LibraryViewSettings(
      sortField: sortPrefs.$1,
      ascending: sortPrefs.$2,
      foldersFirst: sortPrefs.$3,
    );
    final vault = ref.read(vaultServiceProvider);
    final loadThumbnail = vault.thumbnailEntryFor;
    final loadThumbnailHandle = vault.thumbnailHandleFor;
    final thumbnailUpdates = vault.thumbnailUpdates;
    final entries = !_firstLoaded || _loadError
        ? null
        : sortCategoryEntries(
            [
              for (final entry in _entries)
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
    _pruneHeaderKeys(groups);
    final sections = [
      for (final group in groups)
        TimelineSection(
          _headerKeyFor(group.label),
          DateTime.fromMillisecondsSinceEpoch(
            group.entries.first.row.updatedPhysical,
          ),
        ),
    ];
    final titleText = _selecting
        ? l10n.selectionCount(_selected.length)
        : localizedFilterLabel(widget.filter, l10n);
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
                monthBuckets: _monthBuckets,
                onJumpToMonth: (bucket) => unawaited(_jumpToMonth(bucket)),
                topOffset: pinnedExtent + timelineDateHeaderExtent(context),
                labelFor: (date) =>
                    '${monthShort(l10n, date.month)} ${date.year}',
                child: NotificationListener<UserScrollNotification>(
                  onNotification: (notification) {
                    if (notification.direction != ScrollDirection.idle &&
                        _suppressBeforeUntilScroll) {
                      _suppressBeforeUntilScroll = false;
                    }
                    return false;
                  },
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
                      builder: (context, constraints) {
                        _lastViewportWidth = constraints.maxWidth;
                        return OrbitExpandableHeaderSnap(
                          controller: _scrollController,
                          collapseExtent: _heroExtent,
                          child: CustomScrollView(
                            controller: _scrollController,
                            slivers: [
                              SliverToBoxAdapter(
                                child: SizedBox(
                                  height: _heroExtent,
                                  child: Center(
                                    child: ValueListenableBuilder<bool>(
                                      valueListenable: _collapsed,
                                      builder: (context, collapsed, _) =>
                                          Semantics(
                                        header: true,
                                        child: Text(
                                          titleText,
                                          key: collapsed
                                              ? null
                                              : const ValueKey(
                                                  'category-title',
                                                ),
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
                              if (_selecting) ...[
                                SliverAppBar(
                                  pinned: true,
                                  automaticallyImplyLeading: false,
                                  toolbarHeight: 60,
                                  titleSpacing: 0,
                                  backgroundColor:
                                      OrbitColors.settingsBackground,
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
                                  title: ValueListenableBuilder<bool>(
                                    valueListenable: _collapsed,
                                    builder: (context, collapsed, _) {
                                      if (!collapsed) {
                                        return const SizedBox.shrink();
                                      }
                                      return Semantics(
                                        header: true,
                                        child: Text(
                                          titleText,
                                          key: const ValueKey('category-title'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: orbitTabularStyle(
                                            cleanTitleStyle(context),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  actions: [
                                    TextButton(
                                      key: const ValueKey(
                                        'selection-select-all',
                                      ),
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
                                  backgroundColor:
                                      OrbitColors.settingsBackground,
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
                                  title: ValueListenableBuilder<bool>(
                                    valueListenable: _collapsed,
                                    builder: (context, collapsed, _) {
                                      if (!collapsed) {
                                        return const SizedBox.shrink();
                                      }
                                      return Semantics(
                                        header: true,
                                        child: Text(
                                          titleText,
                                          key: const ValueKey('category-title'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: cleanTitleStyle(context),
                                        ),
                                      );
                                    },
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
                                            builder: (_) =>
                                                const SearchScreen(),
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
                                entries,
                                groups,
                                loadThumbnail,
                                loadThumbnailHandle,
                                thumbnailUpdates,
                                constraints.maxWidth,
                              ),
                              const SliverToBoxAdapter(
                                child: SizedBox(height: 124),
                              ),
                            ],
                          ),
                        );
                      },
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
    if (!_firstLoaded) return;
    final settings = ref.read(libraryViewProvider);
    final visible = sortCategoryEntries(
      [
        for (final entry in _entries)
          if (!_hiddenIds.contains(entry.row.id)) entry,
      ],
      settings,
    );
    final allSelected = visible.isNotEmpty &&
        visible.every((entry) => _selected.contains(entry.row.id));
    setState(() {
      if (allSelected) {
        _selected.clear();
        _selectedEntriesById.clear();
      } else {
        for (final entry in visible) {
          _selected.add(entry.row.id);
          _selectedEntriesById[entry.row.id] = entry;
        }
      }
    });
  }

  List<CategoryFileEntry> _selectedEntries() {
    if (!_firstLoaded) return const [];
    final byId = <String, CategoryFileEntry>{
      ..._selectedEntriesById,
      for (final entry in _entries) entry.row.id: entry,
    };
    return [
      for (final id in _selected)
        if (!_hiddenIds.contains(id) && byId.containsKey(id)) byId[id]!,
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
        glyph: OrbitGlyph.star,
        filledGlyph: allFavorite,
        label: l10n.actionFavorite,
        onTap: () => _favoriteSelection(rows, allFavorite),
      ),
      SelectionAction(
        key: const ValueKey('selection-hide'),
        icon: Icons.archive_outlined,
        glyph: OrbitGlyph.archive,
        label: l10n.actionHide,
        onTap: () => _hideSelection(rows),
      ),
      SelectionAction(
        key: const ValueKey('selection-compress'),
        icon: Icons.create_new_folder_outlined,
        glyph: OrbitGlyph.folderPlus,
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
    if (_actionMenuInFlight) return;
    _actionMenuInFlight = true;
    final row = entry.row;
    try {
      await openNodeActionSheet(
        context: context,
        ref: ref,
        messenger: _messenger,
        row: row,
        size: entry.size,
        archiveParentId: row.parentId,
        loadThumbnail: ref.read(vaultServiceProvider).thumbnailEntryFor,
        onBusy: (busy) {
          if (!mounted) return;
          setState(() => _busyNodeId = busy ? row.id : null);
        },
      );
    } finally {
      _actionMenuInFlight = false;
    }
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
    List<CategoryFileEntry>? entries,
    List<CategoryDateGroup> groups,
    ThumbnailLoader loadThumbnail,
    ThumbnailHandleLoader loadThumbnailHandle,
    Stream<String> thumbnailUpdates,
    double width,
  ) {
    final l10n = context.l10n;
    if (_loadError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: CleanEmptyCard(
            key: const ValueKey('category-error'),
            glyph: OrbitGlyph.alert,
            iconColor: OrbitColors.danger,
            title: l10n.categoryLoadFailedTitle,
            body: l10n.categoryLoadFailedBody,
            primaryLabel: l10n.actionTryAgain,
            onPrimary: () {
              setState(() {
                _loadError = false;
                _firstLoaded = false;
                _entries = const [];
                _hasMoreAfter = false;
                _hasMoreBefore = false;
                _loadingAfter = false;
                _loadingBefore = false;
                _jumped = false;
                _suppressBeforeUntilScroll = false;
                _windowGeneration++;
              });
              _subscribeFirstPage();
            },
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
        ? _gridSlivers(
            context,
            groups,
            loadThumbnail,
            loadThumbnailHandle,
            thumbnailUpdates,
            width,
          )
        : _listSlivers(
            context,
            groups,
            loadThumbnail,
            loadThumbnailHandle,
            thumbnailUpdates,
          );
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
    ThumbnailHandleLoader loadThumbnailHandle,
    Stream<String> thumbnailUpdates,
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
        _gridSliver(
          group,
          columns,
          tileSize,
          spacing,
          loadThumbnail,
          loadThumbnailHandle,
          thumbnailUpdates,
        ),
      ],
    ];
  }

  Widget _gridSliver(
    CategoryDateGroup group,
    int columns,
    double tileSize,
    double spacing,
    ThumbnailLoader loadThumbnail,
    ThumbnailHandleLoader loadThumbnailHandle,
    Stream<String> thumbnailUpdates,
  ) {
    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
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
            tileSize: tileSize,
            isVideo: matchesFileFilter(entry.row.name, FileFilter.videos),
            loadThumbnail: loadThumbnail,
            loadThumbnailHandle: loadThumbnailHandle,
            thumbnailFingerprint:
                '${entry.row.kind}:${entry.row.name}:${entry.row.updatedPhysical}:${entry.row.updatedCounter}',
            thumbnailUpdates: thumbnailUpdates,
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
    final settings = ref.read(libraryViewProvider);
    final entries = sortCategoryEntries(
      [
        for (final item in _entries)
          if (!_hiddenIds.contains(item.row.id)) item,
      ],
      settings,
    );
    _openEntry(entries, entry);
  }

  Widget _rowMenuButton(CategoryFileEntry entry) {
    final busy = _busyNodeId == entry.row.id;
    return IconButton(
      key: ValueKey('menu-${entry.row.id}'),
      tooltip: context.l10n.libraryMoreActionsTooltip(entry.row.name),
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : OrbitIcon(
              OrbitGlyph.more,
              size: 19,
              color: OrbitColors.textSecondary,
            ),
      onPressed: busy ? null : () => _openActions(entry),
    );
  }

  List<Widget> _listSlivers(
    BuildContext context,
    List<CategoryDateGroup> groups,
    ThumbnailLoader loadThumbnail,
    ThumbnailHandleLoader loadThumbnailHandle,
    Stream<String> thumbnailUpdates,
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
          itemCount: group.entries.length,
          itemBuilder: (context, index) => _listRow(
            context,
            group.entries[index],
            loadThumbnail,
            loadThumbnailHandle,
            thumbnailUpdates,
          ),
        ),
      ],
    ];
  }

  Widget _listRow(
    BuildContext context,
    CategoryFileEntry entry,
    ThumbnailLoader loadThumbnail,
    ThumbnailHandleLoader loadThumbnailHandle,
    Stream<String> thumbnailUpdates,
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
      loadThumbnailHandle: loadThumbnailHandle,
      thumbnailFingerprint: _thumbnailFingerprintOf(row),
      thumbnailUpdates: thumbnailUpdates,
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
    return Semantics(
      key: ValueKey('category-item-${row.id}'),
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          color: selected ? OrbitColors.accentSoft : Colors.transparent,
          child: InkWell(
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
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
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
