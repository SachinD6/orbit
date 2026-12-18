import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

final List<String> _recentQueries = <String>[];

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  var _focused = false;
  var _results = const <NodeRow>[];
  var _query = '';
  var _answered = true;
  var _failed = false;
  var _request = 0;

  void _rememberQuery(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    _recentQueries
      ..remove(query)
      ..insert(0, query);
    if (_recentQueries.length > 5) {
      _recentQueries.removeRange(5, _recentQueries.length);
    }
  }

  void _useQuery(String query) {
    HapticFeedback.selectionClick();
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _onChanged(query);
  }

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focused == _focusNode.hasFocus) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  void _onChanged(String value) {
    final query = value.trim();
    final request = ++_request;
    setState(() {
      _query = query;
      _results = const [];
      _answered = query.isEmpty;
      _failed = false;
    });
    if (query.isNotEmpty) _search(query, request);
  }

  Future<void> _search(String query, int request) async {
    try {
      final rows = await ref
          .read(databaseProvider)
          .searchByTextOrTags(query, limit: 200);
      if (!mounted || request != _request) return;
      setState(() {
        _results = rows;
        _answered = true;
      });
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _answered = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    return OrbitBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: OrbitSpacing.one,
          backgroundColor: Colors.transparent,
          title: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 140),
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: OrbitColors.surfaceRaised,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _focused
                    ? OrbitColors.accent.withOpacity(0.55)
                    : OrbitColors.hairline,
                width: _focused ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 20,
                  color:
                      _focused ? OrbitColors.accent : OrbitColors.textSecondary,
                ),
                const SizedBox(width: OrbitSpacing.two),
                Expanded(
                  child: TextField(
                    key: const ValueKey('search-field'),
                    controller: _controller,
                    focusNode: _focusNode,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15.5),
                    decoration: InputDecoration(
                      hintText: l10n.searchHint,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: _onChanged,
                    onSubmitted: (value) {
                      _rememberQuery(value);
                      HapticFeedback.selectionClick();
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (_query.isNotEmpty)
              IconButton(
                key: const ValueKey('search-clear'),
                tooltip: l10n.searchClearTooltip,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  _controller.clear();
                  _onChanged('');
                },
                icon: const Icon(Icons.close_rounded),
              ),
            const SizedBox(width: OrbitSpacing.two),
          ],
        ),
        body: SafeArea(child: _body(context, loadThumbnail)),
      ),
    );
  }

  Widget _body(BuildContext context, ThumbnailLoader loadThumbnail) {
    final l10n = context.l10n;
    if (_query.isEmpty) {
      final theme = Theme.of(context);
      return Column(
        children: [
          Expanded(
            child: OrbitEmptyState(
              icon: Icons.search,
              title: l10n.searchEmptyTitle,
              body: l10n.searchEmptyBody,
            ),
          ),
          if (_recentQueries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.six,
                0,
                OrbitSpacing.six,
                OrbitSpacing.six,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.searchRecent,
                    style: theme.textTheme.labelSmall,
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
        ],
      );
    }
    if (_failed) {
      return OrbitEmptyState(
        icon: Icons.search_off,
        title: l10n.searchFailedTitle,
        body: l10n.searchFailedBody,
      );
    }
    if (_results.isEmpty) {
      return _answered
          ? OrbitEmptyState(
              icon: Icons.search_off,
              title: l10n.searchNoMatchesTitle,
              body: l10n.searchNoMatchesBody,
            )
          : const SizedBox.shrink();
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.two,
        OrbitSpacing.four,
        OrbitSpacing.six,
      ),
      itemCount: _results.length,
      itemBuilder: (context, index) =>
          _row(context, _results[index], loadThumbnail),
    );
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    ThumbnailLoader loadThumbnail,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final folder = row.kind == NodeKind.folder.index;
    final isImage = !folder && isThumbnailImageName(row.name);
    return Padding(
      key: ValueKey('search-result-${row.id}'),
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: OrbitCard(
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            _rememberQuery(_query);
            if (folder) {
              Navigator.of(context).pop(row);
            } else {
              _openFile(row);
            }
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 70),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              child: Row(
                children: [
                  if (isImage)
                    ThumbnailImage(
                      nodeId: row.id,
                      name: row.name,
                      size: 50,
                      loadThumbnail: loadThumbnail,
                    )
                  else
                    TypeTile(name: row.name, folder: folder, size: 50),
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
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          folder ? l10n.commonFolder : l10n.commonFile,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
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
    );
  }

  void _openFile(NodeRow row) {
    final images = <GalleryEntry>[
      for (final result in _results)
        if (result.kind != NodeKind.folder.index &&
            isThumbnailImageName(result.name))
          GalleryEntry(nodeId: result.id, name: result.name),
    ];
    final index = images.indexWhere((entry) => entry.nodeId == row.id);
    final isImage = index >= 0;
    Navigator.of(context).push(
      OrbitPageRoute<void>(
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          gallery: isImage ? images : null,
          initialIndex: isImage ? index : 0,
        ),
      ),
    );
  }
}
