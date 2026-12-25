import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';
import 'recent_screen.dart';
import 'search_history_store.dart';

enum _DateFilter { any, today, week }

enum _SizeFilter { any, small, large }

const int _searchLimit = 200;
const int _largeFileBytes = 1024 * 1024;

String _locationFor(
  String? folderId,
  Map<String, NodeRow> nodesById,
  AppLocalizations l10n,
) {
  final parts = <String>[];
  var current = folderId;
  final seen = <String>{};
  while (current != null && seen.add(current)) {
    final node = nodesById[current];
    if (node == null) break;
    parts.insert(0, node.name);
    current = node.parentId;
  }
  return parts.isEmpty
      ? l10n.settingsVaultSection
      : l10n.commonVaultPath(parts.join(' / '));
}

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({
    super.key,
    this.scopeFolderId,
    this.scopeName,
  });

  /// When set, the "This folder" scope limits results to this folder subtree.
  final String? scopeFolderId;
  final String? scopeName;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  late final AnimationController _debounce;
  var _focused = false;
  var _results = const <NodeRow>[];
  var _nodesById = const <String, NodeRow>{};
  var _sizes = const <String, int>{};
  var _truncated = false;
  var _query = '';
  var _answered = true;
  var _failed = false;
  var _request = 0;
  var _pendingRequest = 0;
  var _recentQueries = <String>[];
  var _clearingRecent = false;
  var _lastUsedAt = 0;
  var _folderScoped = false;
  var _filter = FileFilter.all;
  var _dateFilter = _DateFilter.any;
  var _sizeFilter = _SizeFilter.any;
  final Set<String> _selected = <String>{};
  Key? _selectionBusyKey;
  var _selectionActionInFlight = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    _debounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    )..addStatusListener(_onDebounceStatus);
    _loadRecent();
  }

  @override
  void dispose() {
    _debounce.removeStatusListener(_onDebounceStatus);
    _debounce.dispose();
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final queries = await SearchHistoryStore(
        ref.read(databaseProvider),
      ).recentQueries(limit: 5);
      if (!mounted) return;
      setState(() {
        _recentQueries = queries;
      });
    } on Object {
      // Keep whatever recent list is already in memory.
    }
  }

  void _rememberQuery(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    final updated = <String>[
      query,
      ..._recentQueries.where((item) => item != query),
    ];
    if (updated.length > 5) {
      updated.removeRange(5, updated.length);
    }
    setState(() => _recentQueries = updated);
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastUsedAt = now > _lastUsedAt ? now : _lastUsedAt + 1;
    unawaited(
      SearchHistoryStore(ref.read(databaseProvider)).add(
        query,
        usedAt: _lastUsedAt,
      ),
    );
  }

  Future<void> _clearRecent() async {
    if (_clearingRecent) return;
    setState(() => _clearingRecent = true);
    try {
      await SearchHistoryStore(ref.read(databaseProvider)).clear();
    } on Object {
      // Clearing the visible list is enough for this session.
    }
    if (!mounted) return;
    setState(() {
      _recentQueries = <String>[];
      _clearingRecent = false;
    });
  }

  void _useQuery(String query) {
    HapticFeedback.selectionClick();
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _onChanged(query);
  }

  void _onFocusChanged() {
    if (_focused == _focusNode.hasFocus) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  void _onChanged(String value) {
    final query = value.trim();
    final request = ++_request;
    _pendingRequest = request;
    _debounce.stop();
    setState(() {
      _query = query;
      _results = const [];
      _nodesById = const {};
      _sizes = const {};
      _truncated = false;
      _answered = query.isEmpty;
      _failed = false;
    });
    if (query.isEmpty) {
      _debounce.value = 0;
      return;
    }
    _debounce.forward(from: 0);
  }

  void _onDebounceStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_query.isEmpty) return;
    final request = _pendingRequest;
    if (request != _request) return;
    _search(_query, request);
  }

  void _submit(String value) {
    _rememberQuery(value);
    HapticFeedback.selectionClick();
    if (_query.isEmpty) return;
    _debounce.stop();
    final request = ++_request;
    _pendingRequest = request;
    setState(() {
      _answered = false;
      _failed = false;
    });
    _search(_query, request);
  }

  Future<void> _search(String query, int request) async {
    try {
      final db = ref.read(databaseProvider);
      final rows = await db.searchByTextOrTags(query, limit: _searchLimit);
      final nodesById = await db.ancestorNodesFor(
        rows.map((row) => row.parentId),
      );
      final ids = [
        for (final row in rows)
          if (row.kind == NodeKind.fileNode.index) row.id,
      ];
      final sizes = ids.isEmpty
          ? const <String, int>{}
          : await db.watchLatestSizesOf(ids).first;
      if (!mounted || request != _request) return;
      setState(() {
        _results = rows;
        _nodesById = nodesById;
        _sizes = sizes;
        _truncated = rows.length >= _searchLimit;
        _answered = true;
        _failed = false;
        _selected.removeWhere(
          (id) => !rows.any((row) => row.id == id),
        );
      });
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _answered = true;
      });
    }
  }

  Future<void> _reloadResults() async {
    final query = _query;
    if (query.isEmpty) return;
    final request = ++_request;
    _pendingRequest = request;
    await _search(query, request);
  }

  List<NodeRow> _filteredResults(Set<String> hidden) {
    final scopeId = _folderScoped ? widget.scopeFolderId : null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (final row in _results)
        if (!hidden.contains(row.id) &&
            _matchesScope(row, scopeId) &&
            _matchesType(row) &&
            _matchesDate(row, today) &&
            _matchesSize(row))
          row,
    ];
  }

  List<NodeRow> _currentVisible() {
    final hidden =
        ref.read(nodeHiddenIdsProvider).valueOrNull ?? const <String>{};
    return _filteredResults(hidden);
  }

  bool _matchesScope(NodeRow row, String? folderId) {
    if (folderId == null) return true;
    var parentId = row.parentId;
    final seen = <String>{};
    while (parentId != null && seen.add(parentId)) {
      if (parentId == folderId) return true;
      parentId = _nodesById[parentId]?.parentId;
    }
    return false;
  }

  bool _matchesType(NodeRow row) {
    if (_filter == FileFilter.all) return true;
    if (row.kind == NodeKind.folder.index) return false;
    return matchesFileFilter(row.name, _filter);
  }

  bool _matchesDate(NodeRow row, DateTime today) {
    if (_dateFilter == _DateFilter.any) return true;
    final time = DateTime.fromMillisecondsSinceEpoch(row.updatedPhysical);
    final day = DateTime(time.year, time.month, time.day);
    final days = today.difference(day).inDays;
    return switch (_dateFilter) {
      _DateFilter.any => true,
      _DateFilter.today => days == 0,
      _DateFilter.week => days >= 0 && days <= 6,
    };
  }

  bool _matchesSize(NodeRow row) {
    if (_sizeFilter == _SizeFilter.any) return true;
    if (row.kind == NodeKind.folder.index) return false;
    final size = _sizes[row.id];
    if (size == null) return false;
    return switch (_sizeFilter) {
      _SizeFilter.any => true,
      _SizeFilter.small => size < _largeFileBytes,
      _SizeFilter.large => size >= _largeFileBytes,
    };
  }

  void _toggleSelected(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _toggleSelectAll() {
    final visible = _currentVisible();
    final ids = [for (final row in visible) row.id];
    final allSelected =
        ids.isNotEmpty && ids.every((id) => _selected.contains(id));
    HapticFeedback.selectionClick();
    setState(() {
      if (allSelected) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(ids);
      }
    });
  }

  List<NodeRow> _selectedRows() {
    final visible = _currentVisible();
    return [
      for (final row in visible)
        if (_selected.contains(row.id)) row,
    ];
  }

  void _setSelectionBusy(Key key, bool busy) {
    if (!mounted) return;
    setState(() => _selectionBusyKey = busy ? key : null);
  }

  Future<void> _batchDelete() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('search-batch-delete');
    try {
      final ok = await deleteNodeRows(
        context,
        ref,
        rows,
        onChanged: _reloadResults,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _batchShare() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('search-batch-share');
    try {
      final ok = await shareNodeRows(
        context,
        ref,
        rows,
        onBusy: (busy) => _setSelectionBusy(key, busy),
      );
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
    }
  }

  Future<void> _batchFavorite() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('search-batch-favorite');
    setState(() => _selectionBusyKey = key);
    try {
      final ok = await toggleFavoriteNodeRows(context, ref, rows);
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
      if (mounted) setState(() => _selectionBusyKey = null);
    }
  }

  Future<void> _batchHide() async {
    if (_selectionActionInFlight || _selectionBusyKey != null) return;
    final rows = _selectedRows();
    if (rows.isEmpty) return;
    _selectionActionInFlight = true;
    const key = ValueKey('search-batch-hide');
    setState(() => _selectionBusyKey = key);
    try {
      final ok = await hideNodeRows(
        context,
        ref,
        rows,
        onChanged: _reloadResults,
      );
      if (ok && mounted) setState(_selected.clear);
    } finally {
      _selectionActionInFlight = false;
      if (mounted) setState(() => _selectionBusyKey = null);
    }
  }

  Future<void> _openMenu(NodeRow row) async {
    final location = _locationFor(row.parentId, _nodesById, context.l10n);
    final size = row.kind == NodeKind.fileNode.index ? _sizes[row.id] : null;
    await showNodeActions(
      context,
      ref,
      row: row,
      location: location,
      size: size,
      loadThumbnail: ref.read(vaultServiceProvider).thumbnailEntryFor,
      onChanged: _reloadResults,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final selecting = _selected.isNotEmpty;
    final visible = _currentVisible();
    final allSelected = selecting &&
        visible.isNotEmpty &&
        visible.every((row) => _selected.contains(row.id));
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected.isNotEmpty) {
          setState(_selected.clear);
        }
      },
      child: OrbitBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            titleSpacing: OrbitSpacing.one,
            backgroundColor: Colors.transparent,
            leading: selecting
                ? IconButton(
                    key: const ValueKey('selection-close'),
                    tooltip: l10n.actionCloseSelection,
                    onPressed: () => setState(_selected.clear),
                    icon: const OrbitIcon(OrbitGlyph.close),
                  )
                : IconButton(
                    tooltip: l10n.actionBack,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).maybePop();
                    },
                    icon: const OrbitIcon(OrbitGlyph.back),
                  ),
            title: selecting
                ? Text(
                    l10n.selectionCount(_selected.length),
                    key: const ValueKey('search-selection-count'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: orbitTabularStyle(
                      theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : AnimatedContainer(
                    duration: OrbitMotion.duration(context, OrbitMotion.fast),
                    height: 46,
                    padding: const EdgeInsets.symmetric(
                      horizontal: OrbitSpacing.three,
                    ),
                    decoration: BoxDecoration(
                      color: OrbitColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(OrbitRadii.medium),
                      border: Border.all(
                        color: _focused
                            ? OrbitColors.accent.withOpacity(0.55)
                            : OrbitColors.hairline,
                        width: _focused ? 1.4 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        OrbitIcon(
                          OrbitGlyph.search,
                          size: 20,
                          color: _focused
                              ? OrbitColors.accent
                              : OrbitColors.textSecondary,
                        ),
                        const SizedBox(width: OrbitSpacing.two),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('search-field'),
                            controller: _controller,
                            focusNode: _focusNode,
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            style: theme.textTheme.bodyLarge,
                            decoration: InputDecoration(
                              hintText: l10n.searchHint,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: _onChanged,
                            onSubmitted: _submit,
                          ),
                        ),
                      ],
                    ),
                  ),
            actions: selecting
                ? [
                    TextButton(
                      key: const ValueKey('selection-select-all'),
                      onPressed: visible.isEmpty ? null : _toggleSelectAll,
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
                  ]
                : [
                    if (_query.isNotEmpty)
                      IconButton(
                        key: const ValueKey('search-clear'),
                        tooltip: l10n.searchClearTooltip,
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          _controller.clear();
                          _onChanged('');
                        },
                        icon: const OrbitIcon(OrbitGlyph.close),
                      ),
                    const SizedBox(width: OrbitSpacing.two),
                  ],
          ),
          bottomNavigationBar: selecting ? _selectionBar(context) : null,
          body: SafeArea(
            child: _body(context, loadThumbnail, selecting),
          ),
        ),
      ),
    );
  }

  Widget _selectionBar(BuildContext context) {
    final l10n = context.l10n;
    final busy = _selectionBusyKey != null;
    Widget actionButton(
      Key key,
      OrbitGlyph glyph,
      String label,
      VoidCallback onPressed,
    ) {
      final isBusy = _selectionBusyKey == key;
      return TextButton.icon(
        key: key,
        onPressed: busy ? null : onPressed,
        icon: isBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : OrbitIcon(glyph),
        label: Text(label),
      );
    }

    return Container(
      key: const ValueKey('selection-bar'),
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        border: Border(top: BorderSide(color: OrbitColors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.three,
            vertical: OrbitSpacing.two,
          ),
          child: Row(
            children: [
              actionButton(
                const ValueKey('search-batch-delete'),
                OrbitGlyph.trash,
                l10n.actionDelete,
                _batchDelete,
              ),
              actionButton(
                const ValueKey('search-batch-share'),
                OrbitGlyph.share,
                l10n.actionShare,
                _batchShare,
              ),
              actionButton(
                const ValueKey('search-batch-favorite'),
                OrbitGlyph.star,
                l10n.actionFavorite,
                _batchFavorite,
              ),
              actionButton(
                const ValueKey('search-batch-hide'),
                OrbitGlyph.visibilityOff,
                l10n.actionHide,
                _batchHide,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    ThumbnailLoader loadThumbnail,
    bool selecting,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final hidden =
        ref.watch(nodeHiddenIdsProvider).valueOrNull ?? const <String>{};
    if (_query.isEmpty) {
      return Column(
        children: [
          if (widget.scopeFolderId != null) _scopeBar(context),
          Expanded(
            child: OrbitEmptyState(
              glyph: OrbitGlyph.search,
              title: l10n.searchEmptyTitle,
              body: l10n.searchEmptyBody,
            ),
          ),
          if (_recentQueries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.page,
                0,
                OrbitSpacing.page,
                OrbitSpacing.six,
              ),
              child: OrbitCard(
                padding: const EdgeInsets.fromLTRB(
                  OrbitSpacing.four,
                  OrbitSpacing.two,
                  OrbitSpacing.four,
                  OrbitSpacing.four,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.searchRecent,
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('search-recent-clear'),
                          onPressed: _clearingRecent ? null : _clearRecent,
                          child: _clearingRecent
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(l10n.actionClear),
                        ),
                      ],
                    ),
                    const SizedBox(height: OrbitSpacing.two),
                    Wrap(
                      spacing: OrbitSpacing.two,
                      runSpacing: OrbitSpacing.two,
                      children: [
                        for (final query in _recentQueries)
                          ActionChip(
                            label: Text(
                              query,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () => _useQuery(query),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    if (_failed) {
      return Column(
        children: [
          if (widget.scopeFolderId != null) _scopeBar(context),
          Expanded(
            child: OrbitEmptyState(
              glyph: OrbitGlyph.searchOff,
              title: l10n.searchFailedTitle,
              body: l10n.searchFailedBody,
            ),
          ),
        ],
      );
    }
    final filtered = _filteredResults(hidden);
    return Column(
      children: [
        if (widget.scopeFolderId != null) _scopeBar(context),
        _filterBar(context),
        if (_answered && _results.isNotEmpty)
          _resultInfo(context, filtered.length),
        Expanded(
          child: OrbitContentSwitcher(
            child: !_answered
                ? const Center(
                    key: ValueKey('search-loading'),
                    child: OrbitLoadingBlock(),
                  )
                : filtered.isEmpty
                    ? OrbitEmptyState(
                        key: const ValueKey('search-empty'),
                        glyph: OrbitGlyph.searchOff,
                        title: l10n.searchNoMatchesTitle,
                        body: l10n.searchNoMatchesBody,
                      )
                    : ListView.builder(
                        key: const ValueKey('search-content'),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(
                          OrbitSpacing.page,
                          OrbitSpacing.two,
                          OrbitSpacing.page,
                          OrbitSpacing.six,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) => _row(
                          context,
                          filtered[index],
                          loadThumbnail,
                          selecting,
                          filtered,
                        ),
                      ),
          ),
        ),
      ],
    );
  }

  Widget _scopeBar(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.two,
        OrbitSpacing.four,
        0,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Wrap(
          spacing: OrbitSpacing.two,
          runSpacing: OrbitSpacing.one,
          children: [
            ChoiceChip(
              key: const ValueKey('search-scope-vault'),
              label: Text(l10n.settingsVaultSection),
              selected: !_folderScoped,
              onSelected: (_) => setState(() => _folderScoped = false),
              visualDensity: VisualDensity.compact,
            ),
            Tooltip(
              message: widget.scopeName ?? l10n.searchThisFolder,
              child: ChoiceChip(
                key: const ValueKey('search-scope-folder'),
                label: Text(l10n.searchThisFolder),
                selected: _folderScoped,
                onSelected: (_) => setState(() => _folderScoped = true),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterBar(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: OrbitSpacing.one,
            runSpacing: 2,
            children: [
              for (final filter in FileFilter.values)
                ChoiceChip(
                  key: ValueKey('search-filter-${filter.name}'),
                  label: Text(localizedFilterLabel(filter, l10n)),
                  selected: _filter == filter,
                  onSelected: (_) => setState(() => _filter = filter),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          Wrap(
            spacing: OrbitSpacing.one,
            runSpacing: 2,
            children: [
              for (final date in _DateFilter.values)
                ChoiceChip(
                  key: ValueKey('search-date-${date.name}'),
                  label: Text(_dateFilterLabel(date, l10n)),
                  selected: _dateFilter == date,
                  onSelected: (_) => setState(() => _dateFilter = date),
                  visualDensity: VisualDensity.compact,
                ),
              for (final size in _SizeFilter.values)
                ChoiceChip(
                  key: ValueKey('search-size-${size.name}'),
                  label: Text(_sizeFilterLabel(size, l10n)),
                  selected: _sizeFilter == size,
                  onSelected: (_) => setState(() => _sizeFilter = size),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _dateFilterLabel(_DateFilter filter, AppLocalizations l10n) =>
      switch (filter) {
        _DateFilter.any => l10n.searchDateAny,
        _DateFilter.today => l10n.categoryToday,
        _DateFilter.week => l10n.searchDateWeek,
      };

  String _sizeFilterLabel(_SizeFilter filter, AppLocalizations l10n) =>
      switch (filter) {
        _SizeFilter.any => l10n.searchSizeAny,
        _SizeFilter.small => l10n.searchSizeSmall,
        _SizeFilter.large => l10n.searchSizeLarge,
      };

  Widget _resultInfo(BuildContext context, int count) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.one,
        OrbitSpacing.four,
        OrbitSpacing.one,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: OrbitSpacing.two,
        runSpacing: OrbitSpacing.one,
        children: [
          Text(
            l10n.searchResultsCount(count),
            key: const ValueKey('search-count'),
            style: orbitTabularStyle(
              theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (_truncated)
            Text(
              l10n.searchFirstResultsHint,
              key: const ValueKey('search-limit-hint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: OrbitColors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    ThumbnailLoader loadThumbnail,
    bool selecting,
    List<NodeRow> visible,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final folder = row.kind == NodeKind.folder.index;
    final selected = _selected.contains(row.id);
    final location = _locationFor(row.parentId, _nodesById, l10n);
    final size = folder ? null : _sizes[row.id];
    final meta = folder
        ? relativeDate(row.updatedPhysical, l10n: l10n)
        : '${size == null ? '—' : formatBytes(size)} · '
            '${relativeDate(row.updatedPhysical, l10n: l10n)}';
    Widget tile = folder
        ? TypeTile(name: row.name, folder: true, size: 44)
        : FileTile(
            nodeId: row.id,
            name: row.name,
            size: 44,
            loadThumbnail: loadThumbnail,
            heroTag: matchesFileFilter(row.name, FileFilter.images)
                ? 'search-${row.id}'
                : null,
          );
    if (selecting) {
      tile = Stack(
        clipBehavior: Clip.none,
        children: [
          tile,
          Positioned(
            right: -5,
            bottom: -5,
            child: Container(
              key: ValueKey('search-check-${row.id}'),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color:
                    selected ? OrbitColors.accent : OrbitColors.surfaceRaised,
                shape: BoxShape.circle,
                border: Border.all(
                  color:
                      selected ? OrbitColors.accent : OrbitColors.textSecondary,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? OrbitIcon(
                      OrbitGlyph.check,
                      size: 15,
                      color: OrbitColors.onAccent,
                    )
                  : null,
            ),
          ),
        ],
      );
    }
    return Padding(
      key: ValueKey('search-result-${row.id}'),
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: OrbitCard(
        color: selected ? OrbitColors.accentSoft : OrbitColors.surfaceRaised,
        child: InkWell(
          onTap: () {
            if (selecting) {
              _toggleSelected(row.id);
              return;
            }
            HapticFeedback.selectionClick();
            _rememberQuery(_query);
            if (folder) {
              Navigator.of(context).pop(row);
            } else {
              _openFile(row, visible);
            }
          },
          onLongPress: () => _toggleSelected(row.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.two,
              ),
              child: Row(
                children: [
                  tile,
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
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                location,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            const SizedBox(width: OrbitSpacing.two),
                            Flexible(
                              child: Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: orbitTabularStyle(
                                  theme.textTheme.bodySmall,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!selecting && folder)
                    OrbitIcon(
                      OrbitGlyph.chevronRight,
                      size: 22,
                      color: OrbitColors.textSecondary,
                    ),
                  if (!selecting)
                    IconButton(
                      key: ValueKey('search-menu-${row.id}'),
                      tooltip: l10n.libraryMoreActionsTooltip(row.name),
                      onPressed: () => _openMenu(row),
                      icon: const OrbitIcon(OrbitGlyph.more, size: 20),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openFile(NodeRow row, List<NodeRow> visible) {
    final images = <GalleryEntry>[
      for (final result in visible)
        if (result.kind != NodeKind.folder.index &&
            matchesFileFilter(result.name, FileFilter.images))
          GalleryEntry(nodeId: result.id, name: result.name),
    ];
    final index = images.indexWhere((entry) => entry.nodeId == row.id);
    final isImage = index >= 0;
    Navigator.of(context).push(
      OrbitPageRoute<void>(
        fadeThrough: true,
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: isImage ? images : null,
          initialIndex: isImage ? index : 0,
          heroTag: isImage ? 'search-${row.id}' : null,
        ),
      ),
    );
  }
}
