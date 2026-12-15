import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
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
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(title: const Text('Trash')),
      body: SafeArea(
        child: FutureBuilder<List<OrbitNode>>(
          future: _items,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Could not load Trash.'));
            }
            final items = snapshot.data;
            if (items == null) return const SizedBox.shrink();
            if (items.isEmpty) {
              return const OrbitEmptyState(
                icon: Icons.delete_outline,
                title: 'Trash is empty.',
                body: 'Deleted files wait here until you restore or remove '
                    'them permanently.',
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
                  label: const Text('Restore'),
                ),
                TextButton.icon(
                  onPressed: () => _purge(node),
                  style: TextButton.styleFrom(
                    foregroundColor: OrbitColors.danger,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Purge'),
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
    try {
      await ref.read(vaultServiceProvider).restoreNode(node.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${node.name}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not restore that item.')),
      );
    }
    if (mounted) _reload();
  }

  Future<void> _purge(OrbitNode node) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete permanently?'),
        content: Text(
          '${node.name} and everything inside it will be removed. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).purge(node.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Deleted ${node.name}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not purge that item.')),
      );
    }
    if (mounted) _reload();
  }
}
