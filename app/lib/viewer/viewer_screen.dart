import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../main.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';
import 'media_view.dart';
import 'pdf_view.dart';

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

bool _isPdfName(String name) => p.extension(name).toLowerCase() == '.pdf';

class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({super.key, required this.nodeId, required this.name});

  final String nodeId;
  final String name;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen>
    with SingleTickerProviderStateMixin {
  late final Future<Uint8List>? _bytes;
  late final TransformationController _transform;
  late final AnimationController _zoomController;
  Animation<Matrix4>? _zoom;
  Offset _doubleTapPosition = Offset.zero;
  var _deleting = false;

  @override
  void initState() {
    super.initState();
    _bytes =
        mediaContentTypeFor(widget.name) == null && !_isPdfName(widget.name)
            ? ref.read(vaultServiceProvider).readFileBytes(widget.nodeId)
            : null;
    _transform = TransformationController();
    _zoomController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(() {
        final zoom = _zoom;
        if (zoom != null) _transform.value = zoom.value;
      });
  }

  @override
  void dispose() {
    _zoomController.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: OrbitColors.background,
      ),
      child: Scaffold(
        backgroundColor: OrbitColors.background,
        body: _bytes == null ? _media(context) : _preview(context, _bytes),
      ),
    );
  }

  Widget _preview(BuildContext context, Future<Uint8List> bytes) {
    return FutureBuilder<Uint8List>(
      future: bytes,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Stack(
          children: [
            Positioned.fill(child: _content(context, snapshot)),
            _topScrim(context, data?.length),
          ],
        );
      },
    );
  }

  Widget _media(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: _isPdfName(widget.name)
              ? PdfView(nodeId: widget.nodeId, name: widget.name)
              : MediaView(nodeId: widget.nodeId, name: widget.name),
        ),
        _topScrim(context, null),
      ],
    );
  }

  Widget _topScrim(BuildContext context, int? byteCount) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              OrbitColors.background.withOpacity(0.92),
              OrbitColors.background.withOpacity(0),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.one,
              OrbitSpacing.one,
              OrbitSpacing.two,
              OrbitSpacing.six,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: OrbitSpacing.one),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (byteCount != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          formatBytes(byteCount),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Delete',
                  onPressed: _deleting ? null : _delete,
                  icon: _deleting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    AsyncSnapshot<Uint8List> snapshot,
  ) {
    if (snapshot.hasError) {
      return _message(
        context,
        Icons.lock_outline,
        'Could not open this file.',
      );
    }
    final bytes = snapshot.data;
    if (bytes == null) {
      return Center(
        child: Semantics(
          label: 'Opening file',
          child: const CircularProgressIndicator(),
        ),
      );
    }
    final extension = p.extension(widget.name).toLowerCase();
    if (_imageExtensions.contains(extension)) {
      return _image(context, bytes);
    }
    if (_textExtensions.contains(extension) &&
        bytes.length < _textPreviewLimit) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.six,
          108,
          OrbitSpacing.six,
          OrbitSpacing.eight,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SelectableText(
              utf8.decode(bytes, allowMalformed: true),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    height: 1.65,
                  ),
            ),
          ),
        ),
      );
    }
    return _message(
      context,
      Icons.insert_drive_file_outlined,
      'No preview for this file type yet',
      detail: formatBytes(bytes.length),
    );
  }

  Widget _image(BuildContext context, Uint8List bytes) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: Image.memory(
            bytes,
            semanticLabel: widget.name,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => _message(
              context,
              Icons.broken_image_outlined,
              'Could not show this image.',
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(
    BuildContext context,
    IconData icon,
    String title, {
    String? detail,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.six,
          108,
          OrbitSpacing.six,
          OrbitSpacing.six,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: OrbitColors.textSecondary),
            const SizedBox(height: OrbitSpacing.three),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (detail != null) ...[
              const SizedBox(height: OrbitSpacing.one),
              Text(detail, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  bool get _isZoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  void _toggleZoom() {
    final zoomed = _isZoomed;
    final target = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translate(
            -_doubleTapPosition.dx * 1.5,
            -_doubleTapPosition.dy * 1.5,
          )
          ..scale(2.5));
    final fade = orbitFade(context);
    if (fade == Duration.zero) {
      _transform.value = target;
      return;
    }
    _zoomController.duration = fade;
    _zoom = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _zoomController, curve: Curves.easeOutCubic),
    );
    _zoomController.forward(from: 0);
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
}
