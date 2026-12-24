import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/clean_surfaces.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import 'category_screen.dart';

String historyOpLabel(OrbitOp op, AppLocalizations l10n) {
  switch (op.kind) {
    case OpKind.createFolder:
      return l10n.historyOpFolderCreated;
    case OpKind.putVersion:
      return l10n.historyOpVersionAdded;
    case OpKind.rename:
      return op.name == null
          ? l10n.historyOpRenamed
          : l10n.historyOpRenamedTo(op.name!);
    case OpKind.move:
      return l10n.historyOpMoved;
    case OpKind.deleteTombstone:
      return l10n.historyOpMovedToTrashLower;
    case OpKind.restore:
      return l10n.historyOpRestored;
    case OpKind.purge:
      return l10n.historyOpPermanentlyDeleted;
  }
}

OrbitGlyph historyOpIcon(OpKind kind) => switch (kind) {
      OpKind.createFolder => OrbitGlyph.folderPlus,
      OpKind.putVersion => OrbitGlyph.upload,
      OpKind.rename => OrbitGlyph.edit,
      OpKind.move => OrbitGlyph.move,
      OpKind.deleteTombstone => OrbitGlyph.trash,
      OpKind.restore => OrbitGlyph.restore,
      OpKind.purge => OrbitGlyph.trash,
    };

/// Per-node metadata history read from the encrypted op log.
class NodeHistoryScreen extends ConsumerStatefulWidget {
  const NodeHistoryScreen({
    super.key,
    required this.nodeId,
    required this.name,
  });

  final String nodeId;
  final String name;

  @override
  ConsumerState<NodeHistoryScreen> createState() => _NodeHistoryScreenState();
}

class _NodeHistoryScreenState extends ConsumerState<NodeHistoryScreen> {
  late Future<List<OrbitOp>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(vaultServiceProvider).nodeHistory(widget.nodeId);
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    return CleanPageScaffold(
      key: const ValueKey('history-screen'),
      title: widget.name,
      body: FutureBuilder<List<OrbitOp>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: OrbitLoadingBlock());
          }
          if (snapshot.hasError) {
            return CleanEmptyCard(
              glyph: OrbitGlyph.alert,
              iconColor: OrbitColors.danger,
              title: l10n.historyLoadFailedTitle,
              body: l10n.searchFailedBody,
              primaryLabel: l10n.actionTryAgain,
              onPrimary: () => setState(() {
                _future =
                    ref.read(vaultServiceProvider).nodeHistory(widget.nodeId);
              }),
            );
          }
          final ops = [...?snapshot.data].reversed.toList();
          if (ops.isEmpty) {
            return CleanEmptyCard(
              glyph: OrbitGlyph.history,
              title: l10n.historyEmptyTitle,
              body: l10n.historyEmptyBody,
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final inset = cleanContentInset(constraints.maxWidth);
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      OrbitSpacing.page + inset,
                      4,
                      OrbitSpacing.page + inset,
                      36,
                    ),
                    sliver: CleanSliverCard(
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            if (index.isOdd) {
                              return const CleanDivider(indent: 52);
                            }
                            final opIndex = index ~/ 2;
                            final op = ops[opIndex];
                            return CleanRow(
                              key: ValueKey('history-op-$opIndex'),
                              glyph: historyOpIcon(op.kind),
                              title: historyOpLabel(op, l10n),
                              subtitle: formatFullDate(
                                op.clock.physicalMillis,
                                l10n: l10n,
                              ),
                              showChevron: false,
                            );
                          },
                          childCount: ops.length * 2 - 1,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
