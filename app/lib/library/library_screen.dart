import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../main.dart';
import '../viewer/viewer_screen.dart';
import '../vault/vault_service.dart';
import 'rewind_screen.dart';
import 'search_screen.dart';
import 'trash_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  var _importing = false;
  var _importingName = '';

  @override
  Widget build(BuildContext context) {
    final path = ref.watch(libraryPathProvider);
    final children = ref.watch(libraryChildrenProvider);
    final ready = ref.watch(vaultReadyProvider);
    final breadcrumb = ['Library', ...path.map((crumb) => crumb.name)].join(
      ' / ',
    );
    return Scaffold(
      appBar: AppBar(
        leading: path.isEmpty
            ? null
            : IconButton(
                tooltip: 'Back',
                onPressed: () => ref.read(libraryPathProvider.notifier).state =
                    path.sublist(0, path.length - 1),
                icon: const Icon(Icons.arrow_back),
              ),
        title: const Text('Orbit'),
        actions: [
          IconButton(
            tooltip: 'Import file',
            onPressed: _importing ? null : _importFile,
            icon: const Icon(Icons.upload_file_outlined),
          ),
          IconButton(
            tooltip: 'New folder',
            onPressed: _newFolder,
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          IconButton(
            tooltip: 'Search',
            onPressed: _openSearch,
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: 'Rewind',
            onPressed: _openRewind,
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: 'Trash',
            onPressed: _openTrash,
            icon: const Icon(Icons.delete_outline),
          ),
          IconButton(
            tooltip: 'Export all',
            onPressed: _exportAll,
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                breadcrumb,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (_importing)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 72,
                      child: LinearProgressIndicator(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Importing $_importingName...',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ready.when(
                loading: () => const SizedBox.shrink(),
                error: (error, stack) => const Center(
                  child: Text('Could not open the saved vault.'),
                ),
                data: (_) => children.when(
                  data: (rows) => rows.isEmpty
                      ? _emptyState()
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, index) =>
                              _row(context, path, rows[index]),
                        ),
                  loading: () => const SizedBox.shrink(),
                  error: (error, stack) => const Center(
                    child: Text('Could not load the library.'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_upload_outlined, size: 40),
            const SizedBox(height: 12),
            const Text('Import a file to get started.'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _importing ? null : _importFile,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Import'),
            ),
          ],
        ),
      );

  Widget _row(BuildContext context, List<FolderCrumb> path, NodeRow row) {
    final isFolder = row.kind == NodeKind.folder.index;
    return ListTile(
      leading: Icon(
        isFolder ? Icons.folder_outlined : Icons.description_outlined,
      ),
      title: Text(row.name),
      trailing: PopupMenuButton<String>(
        tooltip: 'More actions',
        onSelected: (_) => _delete(row),
        itemBuilder: (context) => const [
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
      onTap: isFolder
          ? () => ref.read(libraryPathProvider.notifier).state = [
                ...path,
                FolderCrumb(id: row.id, name: row.name),
              ]
          : () => _openFile(row),
    );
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

  void _openTrash() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const TrashScreen()),
    );
  }

  Future<void> _importFile() async {
    if (_importing) return;
    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(withData: true);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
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
    final messenger = ScaffoldMessenger.of(context);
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
    final messenger = ScaffoldMessenger.of(context);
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
    final messenger = ScaffoldMessenger.of(context);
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

  Future<void> _exportAll() async {
    final target = await FilePicker.platform.getDirectoryPath();
    if (target == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final manifest =
          await ref.read(vaultServiceProvider).exportAll(Directory(target));
      final failed = manifest.failed.length;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            failed == 0
                ? 'Exported ${manifest.exported.length} files to $target.'
                : 'Exported ${manifest.exported.length} files. '
                    '$failed could not be written.',
          ),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export the vault.')),
      );
    }
  }
}
