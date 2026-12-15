import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import '../viewer/viewer_screen.dart';
import '../vault/vault_service.dart';
import 'rewind_screen.dart';
import 'search_screen.dart';

enum _LibraryAction { newFolder, rewind }

enum _RowAction { delete }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  var _importing = false;
  var _importingName = '';
  var _filter = FileFilter.all;
  var _grid = false;
  String? _menuRowId;

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  @override
  Widget build(BuildContext context) {
    final path = ref.watch(libraryPathProvider);
    final children = ref.watch(libraryChildrenProvider);
    final ready = ref.watch(vaultReadyProvider);
    final counts =
        ref.watch(libraryFolderCountsProvider).valueOrNull ?? const {};
    final sizes = ref.watch(librarySizesProvider).valueOrNull ?? const {};
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        backgroundColor: OrbitColors.background,
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('import-fab'),
          tooltip: 'Import file',
          onPressed: _importing ? null : _importFile,
          icon: const Icon(Icons.add),
          label: const Text('Import'),
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            slivers: [
              _header(context),
              SliverToBoxAdapter(child: _breadcrumbs(context, path)),
              SliverToBoxAdapter(child: _filters(context)),
              if (_importing) SliverToBoxAdapter(child: _progress(context)),
              ..._content(
                context,
                ready: ready,
                children: children,
                counts: counts,
                sizes: sizes,
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return SliverAppBar(
      pinned: true,
      expandedHeight: 126,
      backgroundColor: OrbitColors.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      actions: [
        IconButton(
          key: const ValueKey('library-search'),
          tooltip: 'Search',
          onPressed: _openSearch,
          icon: const Icon(Icons.search),
        ),
        PopupMenuButton<_LibraryAction>(
          key: const ValueKey('library-more'),
          tooltip: 'Library options',
          icon: const Icon(Icons.more_horiz),
          onSelected: (action) {
            switch (action) {
              case _LibraryAction.newFolder:
                _newFolder();
              case _LibraryAction.rewind:
                _openRewind();
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              key: ValueKey('library-menu-new-folder'),
              value: _LibraryAction.newFolder,
              child: Row(
                children: [
                  Icon(Icons.create_new_folder_outlined, size: 20),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'New folder',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              key: ValueKey('library-menu-rewind'),
              value: _LibraryAction.rewind,
              child: Row(
                children: [
                  Icon(Icons.history, size: 20),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'Rewind this folder',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(width: 4),
      ],
      flexibleSpace: const FlexibleSpaceBar(
        expandedTitleScale: 1.5,
        titlePadding: EdgeInsetsDirectional.only(
          start: OrbitSpacing.four,
          bottom: OrbitSpacing.three,
        ),
        title: Text(
          'Library',
          key: ValueKey('library-title'),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: OrbitColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _breadcrumbs(BuildContext context, List<FolderCrumb> path) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
        itemCount: path.length + 1,
        separatorBuilder: (context, index) => const Icon(
          Icons.chevron_right,
          size: 16,
          color: OrbitColors.textSecondary,
        ),
        itemBuilder: (context, index) {
          final label = index == 0 ? 'Library' : path[index - 1].name;
          final selected = index == path.length;
          return Center(
            child: SizedBox(
              height: 48,
              child: InkWell(
                key: ValueKey('crumb-$index'),
                borderRadius: BorderRadius.circular(OrbitRadii.small),
                onTap: selected ? null : () => _jumpTo(path, index),
                child: Center(
                  child: Container(
                    height: 32,
                    constraints: const BoxConstraints(maxWidth: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: selected
                          ? OrbitColors.accent.withOpacity(0.16)
                          : OrbitColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(OrbitRadii.small),
                      border: Border.all(
                        color: selected
                            ? Colors.transparent
                            : OrbitColors.hairline,
                      ),
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: selected
                              ? OrbitColors.accent
                              : OrbitColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _filters(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.one,
        OrbitSpacing.two,
        OrbitSpacing.one,
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final filter in FileFilter.values) ...[
                    FilterChip(
                      label: Text(filter.label),
                      selected: _filter == filter,
                      onSelected: (_) => _setFilter(filter),
                    ),
                    if (filter != FileFilter.values.last)
                      const SizedBox(width: OrbitSpacing.two),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: OrbitSpacing.one),
          IconButton(
            key: const ValueKey('library-view-toggle'),
            tooltip: _grid ? 'Show list' : 'Show grid',
            onPressed: () => setState(() => _grid = !_grid),
            icon: Icon(
              _grid ? Icons.view_list_outlined : Icons.grid_view_outlined,
            ),
          ),
        ],
      ),
    );
  }

  Widget _progress(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.one,
        OrbitSpacing.four,
        OrbitSpacing.two,
      ),
      child: OrbitCard(
        child: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.three),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Importing $_importingName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: OrbitSpacing.three),
              const SizedBox(
                width: 72,
                child: LinearProgressIndicator(minHeight: 3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context, {
    required AsyncValue<void> ready,
    required AsyncValue<List<NodeRow>> children,
    required Map<String, int> counts,
    required Map<String, int> sizes,
  }) {
    Widget message(String text) => SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.six),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: OrbitColors.textSecondary),
            ),
          ),
        );

    if (ready.hasError) {
      return [message('Could not open the saved vault.')];
    }
    if (ready.isLoading) {
      return const [SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    if (children.hasError) {
      return [message('Could not load the library.')];
    }
    if (children.isLoading) {
      return const [SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    final rows = children.valueOrNull ?? const <NodeRow>[];
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: OrbitEmptyState(
              icon: Icons.folder_open_outlined,
              title: 'Nothing here yet',
              body: 'Files you import are encrypted on this phone before they '
                  'are stored. Your folder stays private to this device.',
              primaryLabel: 'Import',
              onPrimary: _importing ? null : _importFile,
              secondaryLabel: 'New folder',
              onSecondary: _newFolder,
            ),
          ),
        ),
      ];
    }
    final visible = _filter == FileFilter.all
        ? rows
        : [
            for (final row in rows)
              if (row.kind == NodeKind.fileNode.index &&
                  matchesFileFilter(row.name, _filter))
                row,
          ];
    if (visible.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: OrbitEmptyState(
              icon: Icons.filter_alt_off_outlined,
              title: 'No files match this filter',
              body: 'Try another type, or show everything in this folder.',
              primaryLabel: 'Show all',
              onPrimary: () => _setFilter(FileFilter.all),
            ),
          ),
        ),
      ];
    }
    if (_grid) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.two,
            OrbitSpacing.four,
            OrbitSpacing.four,
          ),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 176,
              mainAxisSpacing: OrbitSpacing.three,
              crossAxisSpacing: OrbitSpacing.three,
              childAspectRatio: 0.85,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => _gridTile(
                context,
                visible[index],
                counts,
                sizes,
              ),
              childCount: visible.length,
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.two),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) => _row(
              context,
              visible[index],
              counts,
              sizes,
              last: index == visible.length - 1,
            ),
            childCount: visible.length,
          ),
        ),
      ),
    ];
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes, {
    required bool last,
  }) {
    final folder = row.kind == NodeKind.folder.index;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: OrbitColors.hairline)),
      ),
      child: Material(
        color: _menuRowId == row.id
            ? OrbitColors.accent.withOpacity(0.08)
            : Colors.transparent,
        child: InkWell(
          key: ValueKey('row-${row.id}'),
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
          onTap: () => _openRow(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.two,
                vertical: OrbitSpacing.two,
              ),
              child: Row(
                children: [
                  TypeTile(name: row.name, folder: folder),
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
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _subtitle(row, folder, counts, sizes),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  _rowMenu(row),
                  if (folder)
                    const Icon(
                      Icons.chevron_right,
                      size: 20,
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

  Widget _gridTile(
    BuildContext context,
    NodeRow row,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    final folder = row.kind == NodeKind.folder.index;
    return Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        side: const BorderSide(color: OrbitColors.hairline),
      ),
      child: InkWell(
        key: ValueKey('grid-${row.id}'),
        onTap: () => _openRow(row),
        child: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.three),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TypeTile(name: row.name, folder: folder),
                  const Spacer(),
                  if (!folder) _rowMenu(row),
                ],
              ),
              const SizedBox(height: OrbitSpacing.three),
              Text(
                row.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Spacer(),
              Text(
                _subtitle(row, folder, counts, sizes),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rowMenu(NodeRow row) {
    return PopupMenuButton<_RowAction>(
      key: ValueKey('menu-${row.id}'),
      tooltip: 'More actions for ${row.name}',
      icon: const Icon(Icons.more_vert, size: 20),
      onOpened: () => setState(() => _menuRowId = row.id),
      onCanceled: () {
        if (mounted) setState(() => _menuRowId = null);
      },
      onSelected: (action) {
        setState(() => _menuRowId = null);
        if (action == _RowAction.delete) _delete(row);
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: _RowAction.delete,
          child: Row(
            children: [
              Icon(Icons.delete_outline, size: 20),
              SizedBox(width: 12),
              Text('Delete'),
            ],
          ),
        ),
      ],
    );
  }

  String _subtitle(
    NodeRow row,
    bool folder,
    Map<String, int> counts,
    Map<String, int> sizes,
  ) {
    if (folder) {
      final count = counts[row.id];
      if (count == null) return 'Folder';
      return count == 1 ? '1 item' : '$count items';
    }
    final size = sizes[row.id];
    final date = relativeDate(row.updatedPhysical);
    return size == null ? date : '${formatBytes(size)} · $date';
  }

  void _openRow(NodeRow row) {
    if (row.kind == NodeKind.folder.index) {
      final path = ref.read(libraryPathProvider);
      ref.read(libraryPathProvider.notifier).state = [
        ...path,
        FolderCrumb(id: row.id, name: row.name),
      ];
    } else {
      _openFile(row);
    }
  }

  void _jumpTo(List<FolderCrumb> path, int index) {
    if (index >= path.length) return;
    ref.read(libraryPathProvider.notifier).state = path.sublist(0, index);
  }

  void _setFilter(FileFilter filter) {
    if (filter == _filter) return;
    HapticFeedback.selectionClick();
    setState(() => _filter = filter);
  }

  void _openFile(NodeRow row) {
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ViewerScreen(nodeId: row.id, name: row.name),
      ),
    );
  }

  Future<void> _openSearch() async {
    final folder = await Navigator.of(context).push<NodeRow>(
      MaterialPageRoute(builder: (context) => const SearchScreen()),
    );
    if (folder == null || !mounted) return;
    await revealFolder(ref, folder.id);
  }

  void _openRewind() {
    final path = ref.read(libraryPathProvider);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => RewindScreen(
          folderId: path.isEmpty ? null : path.last.id,
          folderName: path.isEmpty ? 'Library' : path.last.name,
        ),
      ),
    );
  }

  Future<void> _importFile() async {
    if (_importing) return;
    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(withData: true);
    } on Object {
      if (mounted) {
        _messenger.showSnackBar(
          const SnackBar(content: Text('Could not open the file picker.')),
        );
      }
      return;
    }
    if (result == null || result.files.isEmpty) return;
    if (!mounted) return;
    final picked = result.files.single;
    final path = ref.read(libraryPathProvider);
    final parentId = path.isEmpty ? null : path.last.id;
    final messenger = _messenger;
    setState(() {
      _importing = true;
      _importingName = picked.name;
    });
    try {
      final bytes = picked.bytes ??
          (picked.path == null ? null : File(picked.path!).readAsBytesSync());
      if (bytes == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not read that file.')),
        );
        return;
      }
      await ref
          .read(vaultServiceProvider)
          .importFile(parentId, picked.name, bytes);
      messenger.showSnackBar(
        SnackBar(content: Text('Imported ${picked.name}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not import that file.')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _newFolder() async {
    var name = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Folder name'),
          onChanged: (value) => name = value,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(name),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (entered == null || entered.trim().isEmpty || !mounted) return;
    final path = ref.read(libraryPathProvider);
    final messenger = _messenger;
    try {
      await ref.read(vaultServiceProvider).createFolder(
            path.isEmpty ? null : path.last.id,
            entered,
          );
      messenger.showSnackBar(const SnackBar(content: Text('Folder created.')));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not create the folder.')),
      );
    }
  }

  Future<void> _delete(NodeRow row) async {
    final messenger = _messenger;
    final service = ref.read(vaultServiceProvider);
    try {
      await service.delete(row.id);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Moved to Trash.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undoDelete(service, messenger, row),
          ),
        ),
      );
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete that item.')),
      );
    }
  }

  Future<void> _undoDelete(
    VaultService service,
    ScaffoldMessengerState messenger,
    NodeRow row,
  ) async {
    try {
      await service.restoreNode(row.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${row.name}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not restore that item.')),
      );
    }
  }
}
