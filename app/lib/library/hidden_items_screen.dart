import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'favorites_store.dart';

/// Lists nodes hidden from the library with a one-tap Unhide action.
class HiddenItemsScreen extends ConsumerStatefulWidget {
  const HiddenItemsScreen({super.key});

  @override
  ConsumerState<HiddenItemsScreen> createState() => _HiddenItemsScreenState();
}

class _HiddenItemsScreenState extends ConsumerState<HiddenItemsScreen> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<Set<String>>? _hiddenSub;
  StreamSubscription<List<NodeRow>>? _nodesSub;
  Set<String> _hiddenIds = const {};
  List<NodeRow> _nodes = const [];

  @override
  void initState() {
    super.initState();
    final db = ref.read(databaseProvider);
    _hiddenSub = db.watchHiddenIds().listen((ids) {
      if (mounted) setState(() => _hiddenIds = ids);
    });
    _nodesSub = db.select(db.nodes).watch().listen((rows) {
      if (mounted) setState(() => _nodes = rows);
    });
  }

  @override
  void dispose() {
    _hiddenSub?.cancel();
    _nodesSub?.cancel();
    super.dispose();
  }

  Future<void> _unhide(NodeRow row) async {
    final l10n = context.l10n;
    final messenger = _messengerKey.currentState!;
    try {
      await HiddenStore(ref.read(databaseProvider)).show(row.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.hiddenItemShown(row.name))),
      );
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.hiddenUnhideFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = [
      for (final node in _nodes)
        if (_hiddenIds.contains(node.id) && node.deletedPhysical == null) node,
    ]..sort((a, b) {
        final byKind = a.kind.compareTo(b.kind);
        return byKind != 0 ? byKind : a.name.compareTo(b.name);
      });
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        key: const ValueKey('hidden-items-screen'),
        backgroundColor: OrbitColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.actionBack,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(l10n.hiddenItemsTitle),
        ),
        body: SafeArea(
          top: false,
          child: items.isEmpty
              ? OrbitEmptyState(
                  icon: Icons.visibility_off_outlined,
                  title: l10n.hiddenEmptyTitle,
                  body: l10n.hiddenEmptyBody,
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    vertical: OrbitSpacing.two,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final row = items[index];
                    final folder = row.kind == 0;
                    return ListTile(
                      key: ValueKey('hidden-item-${row.id}'),
                      leading: TypeTile(name: row.name, folder: folder),
                      title: Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        folder ? l10n.commonFolder : l10n.hiddenItemSubtitle,
                      ),
                      trailing: TextButton(
                        key: ValueKey('unhide-${row.id}'),
                        onPressed: () => _unhide(row),
                        child: Text(l10n.hiddenUnhideButton),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
