import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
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
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<List<NodeRow>>? _favoritesSub;
  List<NodeRow> _nodes = const [];

  @override
  void initState() {
    super.initState();
    _favoritesSub =
        ref.read(databaseProvider).watchFavoriteNodes().listen((rows) {
      if (mounted) setState(() => _nodes = rows);
    });
  }

  @override
  void dispose() {
    _favoritesSub?.cancel();
    super.dispose();
  }

  Future<void> _removeFavorite(NodeRow row) async {
    final l10n = context.l10n;
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    try {
      await FavoritesStore(ref.read(databaseProvider)).removeFavorite(row.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.favoriteRemoved)),
      );
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.favoriteUpdateFailed)),
      );
    }
  }

  void _openRow(NodeRow row) {
    if (row.kind == NodeKind.folder.index) {
      Navigator.of(context).pop(row.id);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ViewerScreen(nodeId: row.id, name: row.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = [..._nodes]..sort((a, b) {
        final byKind = a.kind.compareTo(b.kind);
        if (byKind != 0) return byKind;
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        key: const ValueKey('favorites-screen'),
        backgroundColor: OrbitColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.actionBack,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(l10n.favoritesTitle),
        ),
        body: SafeArea(
          top: false,
          child: items.isEmpty
              ? OrbitEmptyState(
                  icon: Icons.star_outline_rounded,
                  title: l10n.favoritesEmptyTitle,
                  body: l10n.favoritesEmptyBody,
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    vertical: OrbitSpacing.two,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final row = items[index];
                    final folder = row.kind == NodeKind.folder.index;
                    return ListTile(
                      key: ValueKey('favorite-item-${row.id}'),
                      leading: TypeTile(name: row.name, folder: folder),
                      title: Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        folder ? l10n.commonFolder : l10n.commonFile,
                      ),
                      trailing: MergeSemantics(
                        child: Semantics(
                          identifier: 'favorite-remove-${row.id}',
                          label: l10n.favoriteRemove,
                          button: true,
                          child: IconButton(
                            key: ValueKey('favorite-remove-${row.id}'),
                            tooltip: l10n.favoriteRemove,
                            onPressed: () => _removeFavorite(row),
                            icon: const Icon(Icons.star_rounded),
                            color: OrbitColors.accent,
                          ),
                        ),
                      ),
                      onTap: () => _openRow(row),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
