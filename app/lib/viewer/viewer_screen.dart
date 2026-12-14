import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../main.dart';
import '../vault/vault_service.dart';

const _imageExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
};

const _textExtensions = {
  '.txt',
  '.md',
  '.markdown',
  '.log',
  '.csv',
  '.json',
  '.yaml',
  '.yml',
  '.xml',
};

const int _textPreviewLimit = 1024 * 1024;

class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({super.key, required this.nodeId, required this.name});

  final String nodeId;
  final String name;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  late final Future<Uint8List> _bytes;
  var _deleting = false;

  @override
  void initState() {
    super.initState();
    _bytes = ref.read(vaultServiceProvider).readFileBytes(widget.nodeId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Delete',
            onPressed: _deleting ? null : _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<Uint8List>(
          future: _bytes,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Could not open this file.'));
            }
            final bytes = snapshot.data;
            if (bytes == null) {
              return const Center(child: Text('Opening...'));
            }
            return _preview(context, bytes);
          },
        ),
      ),
    );
  }

  Widget _preview(BuildContext context, Uint8List bytes) {
    final extension = p.extension(widget.name).toLowerCase();
    if (_imageExtensions.contains(extension)) {
      return Center(
        child: InteractiveViewer(
          child: Image.memory(
            bytes,
            semanticLabel: widget.name,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) =>
                const Text('Could not show this image.'),
          ),
        ),
      );
    }
    if (_textExtensions.contains(extension) &&
        bytes.length < _textPreviewLimit) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(utf8.decode(bytes, allowMalformed: true)),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _formatSize(bytes.length),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text('Preview not available yet'),
        ],
      ),
    );
  }

  Future<void> _delete() async {
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(vaultServiceProvider);
    final nodeId = widget.nodeId;
    final name = widget.name;
    try {
      await service.delete(nodeId);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Moved to Trash.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undoDelete(service, messenger, nodeId, name),
          ),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on Object {
      if (!mounted) return;
      setState(() => _deleting = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete that file.')),
      );
    }
  }

  Future<void> _undoDelete(
    VaultService service,
    ScaffoldMessengerState messenger,
    String nodeId,
    String name,
  ) async {
    try {
      await service.restoreNode(nodeId);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored $name.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not restore that file.')),
      );
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
