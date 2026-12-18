import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';

class TrashScreen extends ConsumerStatefulWidget {
  const TrashScreen({super.key});

  @override
  ConsumerState<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends ConsumerState<TrashScreen> {
  late Future<List<OrbitNode>> _items;

  @override
  void initState() {
    super.initState();
    _items = ref.read(vaultServiceProvider).trash();
  }

  void _reload() {
    setState(() {
      _items = ref.read(vaultServiceProvider).trash();
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(title: Text(l10n.settingsTrashTitle)),
      body: SafeArea(
        child: FutureBuilder<List<OrbitNode>>(
          future: _items,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text(l10n.trashLoadFailed));
            }
            final items = snapshot.data;
            if (items == null) return const SizedBox.shrink();
            if (items.isEmpty) {
              return OrbitEmptyState(
                icon: Icons.delete_outline,
                title: l10n.trashEmptyTitle,
                body: l10n.trashEmptyBody,
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.four,
                OrbitSpacing.two,
                OrbitSpacing.four,
                OrbitSpacing.six,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
                child: _row(context, items[index]),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _row(BuildContext context, OrbitNode node) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.three,
          OrbitSpacing.three,
          OrbitSpacing.three,
          OrbitSpacing.one,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TypeTile(
                  name: node.name,
                  folder: node.kind == NodeKind.folder,
                  size: 46,
                ),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Text(
                    node.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: OrbitSpacing.one),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: OrbitSpacing.one,
              children: [
                TextButton.icon(
                  onPressed: () => _restore(node),
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: Text(l10n.actionRestore),
                ),
                TextButton.icon(
                  onPressed: () => _purge(node),
                  style: TextButton.styleFrom(
                    foregroundColor: OrbitColors.danger,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(l10n.trashPurge),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restore(OrbitNode node) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      await ref.read(vaultServiceProvider).restoreNode(node.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestored(node.name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestoreFailed)),
      );
    }
    if (mounted) _reload();
  }

  Future<void> _purge(OrbitNode node) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.trashDeleteConfirmTitle),
        content: Text(l10n.trashDeleteConfirmBody(node.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).purge(node.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashDeleted(node.name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashPurgeFailed)),
      );
    }
    if (mounted) _reload();
  }
}
