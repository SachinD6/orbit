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
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../viewer/viewer_screen.dart';
import 'favorites_store.dart';

/// Lists live favorites with a one-tap unfavorite action. Folder rows pop
/// with the folder id so the Library can open it.
class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  StreamSubscription<List<NodeRow>>? _favoritesSub;
  List<NodeRow> _nodes = const [];
  var _loaded = false;
  final Set<String> _removing = <String>{};

  @override
  void initState() {
    super.initState();
    _favoritesSub =
        ref.read(databaseProvider).watchFavoriteNodes().listen((rows) {
      if (!mounted) return;
      setState(() {
        _nodes = rows;
        _loaded = true;
      });
    });
  }

  @override
  void dispose() {
    _favoritesSub?.cancel();
    super.dispose();
  }

  Future<void> _removeFavorite(NodeRow row) async {
    if (_removing.contains(row.id)) return;
    HapticFeedback.selectionClick();
    final l10n = context.l10n;
    setState(() => _removing.add(row.id));
    try {
      await FavoritesStore(ref.read(databaseProvider)).removeFavorite(row.id);
      if (!mounted) return;
      OrbitToast.show(context, l10n.favoriteRemoved);
    } on Object {
      if (mounted) OrbitToast.show(context, l10n.favoriteUpdateFailed);
    } finally {
      if (mounted) setState(() => _removing.remove(row.id));
    }
  }

  void _openRow(NodeRow row) {
    if (row.kind == NodeKind.folder.index) {
      Navigator.of(context).pop(row.id);
      return;
    }
    final isImage = matchesFileFilter(row.name, FileFilter.images);
    Navigator.of(context).push(
      OrbitPageRoute<void>(
        fadeThrough: true,
        builder: (context) => ViewerScreen(
          nodeId: row.id,
          name: row.name,
          heroTag: isImage ? 'favorite-${row.id}' : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final items = [..._nodes]..sort((a, b) {
        final byKind = a.kind.compareTo(b.kind);
        if (byKind != 0) return byKind;
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });
    return Scaffold(
      key: const ValueKey('favorites-screen'),
      backgroundColor: OrbitColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.actionBack,
          icon: const OrbitIcon(OrbitGlyph.back),
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).maybePop();
          },
        ),
        title: Text(l10n.favoritesTitle),
      ),
      body: SafeArea(
        top: false,
        child: OrbitContentSwitcher(
          child: !_loaded
              ? const Center(
                  key: ValueKey('favorites-loading'),
                  child: OrbitLoadingBlock(),
                )
              : items.isEmpty
                  ? OrbitEmptyState(
                      key: const ValueKey('favorites-empty'),
                      glyph: OrbitGlyph.star,
                      title: l10n.favoritesEmptyTitle,
                      body: l10n.favoritesEmptyBody,
                    )
                  : ListView.builder(
                      key: const ValueKey('favorites-content'),
                      padding: const EdgeInsets.fromLTRB(
                        OrbitSpacing.page,
                        OrbitSpacing.two,
                        OrbitSpacing.page,
                        OrbitSpacing.six,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final row = items[index];
                        final folder = row.kind == NodeKind.folder.index;
                        final removing = _removing.contains(row.id);
                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: OrbitSpacing.two,
                          ),
                          child: OrbitCard(
                            child: OrbitPressable(
                              key: ValueKey('favorite-item-${row.id}'),
                              borderRadius:
                                  BorderRadius.circular(OrbitRadii.large),
                              includeSemantics: false,
                              scale: 1,
                              onTap: () => _openRow(row),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 60),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: OrbitSpacing.three,
                                    vertical: OrbitSpacing.two,
                                  ),
                                  child: Row(
                                    children: [
                                      if (folder)
                                        TypeTile(
                                          name: row.name,
                                          folder: true,
                                          size: 44,
                                        )
                                      else
                                        FileTile(
                                          nodeId: row.id,
                                          name: row.name,
                                          size: 44,
                                          loadThumbnail: loadThumbnail,
                                          heroTag: matchesFileFilter(
                                                  row.name, FileFilter.images)
                                              ? 'favorite-${row.id}'
                                              : null,
                                        ),
                                      const SizedBox(width: OrbitSpacing.three),
                                      Expanded(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              row.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyLarge
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              folder
                                                  ? l10n.commonFolder
                                                  : l10n.commonFile,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      MergeSemantics(
                                        child: Semantics(
                                          identifier:
                                              'favorite-remove-${row.id}',
                                          label: l10n.favoriteRemove,
                                          button: true,
                                          child: IconButton(
                                            key: ValueKey(
                                              'favorite-remove-${row.id}',
                                            ),
                                            tooltip: l10n.favoriteRemove,
                                            onPressed: removing
                                                ? null
                                                : () => _removeFavorite(row),
                                            icon: removing
                                                ? const SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                                  )
                                                : const OrbitIcon(
                                                    OrbitGlyph.star,
                                                    size: 22,
                                                    filled: true,
                                                  ),
                                            color: OrbitColors.accent,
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
                      },
                    ),
        ),
      ),
    );
  }
}
