import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import 'favorites_store.dart';

/// Lists nodes hidden from the library with a one-tap Unhide action.
class HiddenItemsScreen extends ConsumerStatefulWidget {
  const HiddenItemsScreen({super.key});

  @override
  ConsumerState<HiddenItemsScreen> createState() => _HiddenItemsScreenState();
}

class _HiddenItemsScreenState extends ConsumerState<HiddenItemsScreen> {
  StreamSubscription<List<NodeRow>>? _nodesSub;
  List<NodeRow> _nodes = const [];
  var _nodesLoaded = false;
  final Set<String> _unhiding = <String>{};

  bool get _loaded => _nodesLoaded;

  @override
  void initState() {
    super.initState();
    final db = ref.read(databaseProvider);
    _nodesSub = db.watchHiddenNodes().listen((rows) {
      if (!mounted) return;
      setState(() {
        _nodes = rows;
        _nodesLoaded = true;
      });
    });
  }

  @override
  void dispose() {
    _nodesSub?.cancel();
    super.dispose();
  }

  Future<void> _unhide(NodeRow row) async {
    if (_unhiding.contains(row.id)) return;
    HapticFeedback.selectionClick();
    final l10n = context.l10n;
    setState(() => _unhiding.add(row.id));
    try {
      await HiddenStore(ref.read(databaseProvider)).show(row.id);
      if (!mounted) return;
      OrbitToast.show(context, l10n.hiddenItemShown(row.name));
    } on Object {
      if (mounted) OrbitToast.show(context, l10n.hiddenUnhideFailed);
    } finally {
      if (mounted) setState(() => _unhiding.remove(row.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final items = [..._nodes]..sort((a, b) {
        final byKind = a.kind.compareTo(b.kind);
        return byKind != 0 ? byKind : a.name.compareTo(b.name);
      });
    return Scaffold(
      key: const ValueKey('hidden-items-screen'),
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
        title: Text(l10n.hiddenItemsTitle),
      ),
      body: SafeArea(
        top: false,
        child: OrbitContentSwitcher(
          child: !_loaded
              ? const Center(
                  key: ValueKey('hidden-loading'),
                  child: OrbitLoadingBlock(),
                )
              : items.isEmpty
                  ? OrbitEmptyState(
                      key: const ValueKey('hidden-empty'),
                      glyph: OrbitGlyph.visibilityOff,
                      title: l10n.hiddenEmptyTitle,
                      body: l10n.hiddenEmptyBody,
                    )
                  : ListView.builder(
                      key: const ValueKey('hidden-content'),
                      padding: const EdgeInsets.fromLTRB(
                        OrbitSpacing.two,
                        OrbitSpacing.two,
                        OrbitSpacing.two,
                        OrbitSpacing.six,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final row = items[index];
                        final folder = row.kind == 0;
                        final unhiding = _unhiding.contains(row.id);
                        return ConstrainedBox(
                          key: ValueKey('hidden-item-${row.id}'),
                          constraints: const BoxConstraints(minHeight: 60),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: OrbitSpacing.two,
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
                                            : l10n.hiddenItemSubtitle,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: OrbitSpacing.two),
                                TextButton(
                                  key: ValueKey('unhide-${row.id}'),
                                  onPressed:
                                      unhiding ? null : () => _unhide(row),
                                  child: unhiding
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(l10n.hiddenUnhideButton),
                                ),
                              ],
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
