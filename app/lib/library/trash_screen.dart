import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../vault/vault_service.dart';

class TrashScreen extends ConsumerStatefulWidget {
  const TrashScreen({super.key});

  @override
  ConsumerState<TrashScreen> createState() => _TrashScreenState();
}

class _TrashEntry {
  const _TrashEntry({
    required this.node,
    required this.location,
    this.size,
  });

  final OrbitNode node;
  final String location;
  final int? size;

  String get id => node.id;
  String get name => node.name;
  int get deletedMillis => node.deletedClock?.physicalMillis ?? 0;
}

String _trashLocationFor(
  String? folderId,
  Map<String, OrbitNode> nodesById,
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

class _TrashScreenState extends ConsumerState<TrashScreen> {
  List<_TrashEntry>? _entries;
  Object? _loadError;
  var _loading = true;
  var _generation = 0;
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<List<_TrashEntry>> _loadTrash() async {
    final service = ref.read(vaultServiceProvider);
    final db = ref.read(databaseProvider);
    final items = await service.trash();
    if (items.isEmpty) return const <_TrashEntry>[];
    if (!mounted) return const <_TrashEntry>[];
    final l10n = context.l10n;
    final nodes = await db.allNodes();
    final byId = {for (final node in nodes) node.id: node};
    final fileIds = [
      for (final node in items)
        if (node.kind == NodeKind.fileNode) node.id,
    ];
    final sizes = fileIds.isEmpty
        ? const <String, int>{}
        : await db.watchLatestSizesOf(fileIds).first;
    return [
      for (final node in items)
        _TrashEntry(
          node: node,
          location: _trashLocationFor(node.parentId, byId, l10n),
          size: node.kind == NodeKind.fileNode ? sizes[node.id] : null,
        ),
    ];
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    try {
      final entries = await _loadTrash();
      if (!mounted || generation != _generation) return;
      setState(() {
        _entries = entries;
        _loading = false;
        _loadError = null;
        final ids = {for (final entry in entries) entry.id};
        _selected.removeWhere((id) => !ids.contains(id));
      });
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _entries = null;
        _loading = false;
        _loadError = error;
      });
    }
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _clearSelection() {
    if (_selected.isEmpty) return;
    setState(_selected.clear);
  }

  bool _allSelected(List<_TrashEntry> entries) =>
      entries.isNotEmpty &&
      entries.every((entry) => _selected.contains(entry.id));

  void _toggleSelectAll(List<_TrashEntry> entries) {
    setState(() {
      if (_allSelected(entries)) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll([for (final entry in entries) entry.id]);
      }
    });
  }

  List<_TrashEntry> _selectedEntries() {
    final entries = _entries ?? const <_TrashEntry>[];
    return [
      for (final entry in entries)
        if (_selected.contains(entry.id)) entry,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entries = _entries;
    final selecting = _selected.isNotEmpty;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected.isNotEmpty) _clearSelection();
      },
      child: Scaffold(
        key: const ValueKey('trash-screen'),
        backgroundColor: OrbitColors.background,
        appBar: AppBar(
          leading: selecting
              ? IconButton(
                  key: const ValueKey('selection-close'),
                  tooltip: l10n.actionCloseSelection,
                  onPressed: _clearSelection,
                  icon: const Icon(Icons.close_rounded),
                )
              : null,
          title: Text(
            selecting
                ? l10n.selectionCount(_selected.length)
                : l10n.settingsTrashTitle,
            key: selecting ? const ValueKey('trash-selection-count') : null,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (selecting)
              TextButton(
                key: const ValueKey('selection-select-all'),
                onPressed: entries == null || entries.isEmpty
                    ? null
                    : () => _toggleSelectAll(entries),
                child: Text(
                  entries != null && _allSelected(entries)
                      ? l10n.actionClearAll
                      : l10n.actionSelectAll,
                  style: TextStyle(
                    color: OrbitColors.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (!selecting && entries != null && entries.isNotEmpty)
              IconButton(
                key: const ValueKey('trash-empty'),
                tooltip: l10n.trashEmptyAction,
                onPressed: _emptyTrash,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            const SizedBox(width: OrbitSpacing.two),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadError != null
                  ? _errorBody(context)
                  : entries == null || entries.isEmpty
                      ? OrbitEmptyState(
                          key: const ValueKey('trash-empty-state'),
                          icon: Icons.delete_outline,
                          title: l10n.trashEmptyTitle,
                          body: l10n.trashEmptyBody,
                        )
                      : Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                OrbitSpacing.four,
                                OrbitSpacing.two,
                                OrbitSpacing.four,
                                OrbitSpacing.one,
                              ),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  l10n.itemsCount(entries.length),
                                  key: const ValueKey('trash-count'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ),
                            Expanded(
                              child: ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                  OrbitSpacing.four,
                                  OrbitSpacing.one,
                                  OrbitSpacing.four,
                                  OrbitSpacing.six,
                                ),
                                itemCount: entries.length,
                                itemBuilder: (context, index) => Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: OrbitSpacing.two,
                                  ),
                                  child: _row(context, entries[index]),
                                ),
                              ),
                            ),
                            if (selecting) _batchBar(context),
                          ],
                        ),
        ),
      ),
    );
  }

  Widget _errorBody(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.six),
        child: Column(
          key: const ValueKey('trash-error'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.trashLoadFailed,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: OrbitSpacing.four),
            FilledButton.icon(
              key: const ValueKey('trash-retry'),
              onPressed: () {
                setState(() {
                  _loading = true;
                  _loadError = null;
                });
                _reload();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.actionRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _batchBar(BuildContext context) {
    final l10n = context.l10n;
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
              TextButton.icon(
                key: const ValueKey('trash-batch-restore'),
                onPressed: _restoreSelected,
                icon: const Icon(Icons.restore_rounded),
                label: Text(l10n.actionRestore),
              ),
              TextButton.icon(
                key: const ValueKey('trash-batch-purge'),
                onPressed: _purgeSelected,
                style: TextButton.styleFrom(
                  foregroundColor: OrbitColors.danger,
                ),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(l10n.trashPurge),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, _TrashEntry entry) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final node = entry.node;
    final folder = node.kind == NodeKind.folder;
    final selected = _selected.contains(node.id);
    final isImage = !folder && isThumbnailImageName(node.name);
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final sizeLabel = folder
        ? l10n.commonFolder
        : (entry.size == null ? '—' : formatBytes(entry.size!));
    return Material(
      color: selected ? OrbitColors.accentSoft : OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected
              ? OrbitColors.accent.withOpacity(0.55)
              : OrbitColors.hairline,
        ),
      ),
      child: InkWell(
        onLongPress: () => _toggleSelected(node.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.two,
            OrbitSpacing.three,
            OrbitSpacing.three,
            OrbitSpacing.two,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    key: ValueKey('trash-check-${node.id}'),
                    value: selected,
                    onChanged: (_) => _toggleSelected(node.id),
                  ),
                  const SizedBox(width: OrbitSpacing.one),
                  if (isImage)
                    ThumbnailImage(
                      nodeId: node.id,
                      name: node.name,
                      size: 46,
                      loadThumbnail: loadThumbnail,
                    )
                  else
                    TypeTile(name: node.name, folder: folder, size: 46),
                  const SizedBox(width: OrbitSpacing.three),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          node.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$sizeLabel · ${l10n.trashDeletedOn(formatFullDate(entry.deletedMillis, l10n: l10n))}',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontSize: 12.5),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          entry.location,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: OrbitColors.textSecondary,
                          ),
                        ),
                      ],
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
                    key: ValueKey('trash-restore-${node.id}'),
                    onPressed: () => _restore(entry),
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: Text(l10n.actionRestore),
                  ),
                  TextButton.icon(
                    key: ValueKey('trash-purge-${node.id}'),
                    onPressed: () => _purge(entry),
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
      ),
    );
  }

  Future<void> _restore(_TrashEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      await ref.read(vaultServiceProvider).restoreNode(entry.id);
      if (!mounted) return;
      setState(() => _selected.remove(entry.id));
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestored(entry.name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestoreFailed)),
      );
    }
    if (mounted) await _reload();
  }

  Future<void> _purge(_TrashEntry entry) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.trashDeleteConfirmTitle),
        content: Text(l10n.trashDeleteConfirmBody(entry.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('trash-purge-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).purge(entry.id);
      if (mounted) setState(() => _selected.remove(entry.id));
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashDeleted(entry.name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashPurgeFailed)),
      );
    }
    if (mounted) await _reload();
  }

  Future<void> _emptyTrash() async {
    final l10n = context.l10n;
    final count = _entries?.length ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.trashEmptyConfirmTitle),
        content: Text(
          l10n.trashEmptyConfirmBody(l10n.itemsCount(count)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('trash-empty-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.trashEmptyAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).emptyTrash();
      if (mounted) setState(_selected.clear);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashEmptied)),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashEmptyFailed)),
      );
    }
    if (mounted) await _reload();
  }

  Future<void> _restoreSelected() async {
    final entries = _selectedEntries();
    if (entries.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    setState(_selected.clear);
    try {
      await ref.read(vaultServiceProvider).restoreMany([
        for (final entry in entries) entry.id,
      ]);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            entries.length == 1
                ? l10n.libraryRestored(entries.single.name)
                : l10n.restoredCountItems(entries.length),
          ),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestoreFailed)),
      );
    }
    if (mounted) await _reload();
  }

  Future<void> _purgeSelected() async {
    final entries = _selectedEntries();
    if (entries.isEmpty) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.trashDeleteConfirmTitle),
        content: Text(
          entries.length == 1
              ? l10n.trashDeleteConfirmBody(entries.single.name)
              : l10n.trashPurgeSelectedBody(entries.length),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('trash-batch-purge-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(_selected.clear);
    try {
      await ref.read(vaultServiceProvider).purgeMany([
        for (final entry in entries) entry.id,
      ]);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            entries.length == 1
                ? l10n.trashDeleted(entries.single.name)
                : l10n.trashDeletedCount(entries.length),
          ),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trashPurgeFailed)),
      );
    }
    if (mounted) await _reload();
  }
}
