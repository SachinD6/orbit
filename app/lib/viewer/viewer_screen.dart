import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

import '../l10n/l10n.dart';
import '../main.dart';
import '../sharing/share_service.dart';
import '../ui/format.dart';
import '../ui/liquid_glass.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';
import 'document_preview.dart';
import 'document_reader.dart';
import 'gallery_entry.dart';
import 'image_details.dart';
import 'media_view.dart';
import 'ocr_sheet.dart';
import 'pdf_view.dart';
import 'viewer_actions.dart';

const _imageExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
  '.heic',
  '.heif',
};

const int _isolateThresholdBytes = 512 * 1024;
const double _zoomLockScale = 1.02;

bool _isPdfName(String name) => p.extension(name).toLowerCase() == '.pdf';

class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({
    super.key,
    required this.nodeId,
    required this.name,
    this.gallery,
    this.initialIndex = 0,
    this.shareService,
  });

  final String nodeId;
  final String name;

  /// Optional ordered image list for left and right swipe navigation.
  final List<GalleryEntry>? gallery;
  final int initialIndex;

  /// Overrides the native outbound share bridge in tests.
  final ShareService? shareService;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen>
    with SingleTickerProviderStateMixin {
  late final Future<Uint8List>? _bytes;
  late final TransformationController _transform;
  late final AnimationController _zoomController;
  late final ShareService _shareService;
  late String _name;
  Animation<Matrix4>? _zoom;
  TransformationController? _zoomTarget;
  Offset _doubleTapPosition = Offset.zero;
  var _deleting = false;
  var _controlsVisible = true;
  late final List<GalleryEntry> _entries;
  var _galleryActive = false;
  var _currentIndex = 0;
  PageController? _pageController;
  final Map<String, Future<Uint8List>> _bytesCache = {};
  final Map<String, TransformationController> _galleryTransforms = {};
  var _zoomed = false;
  var _suppressZoomSync = false;
  var _quarterTurns = 0;
  var _mediaChromeVisible = true;

  bool get _isImage =>
      _imageExtensions.contains(p.extension(widget.name).toLowerCase());

  bool get _isVideo =>
      mediaContentTypeFor(widget.name)?.startsWith('video/') ?? false;

  bool get _isAudio =>
      mediaContentTypeFor(widget.name)?.startsWith('audio/') ?? false;

  bool get _darkChrome => _isImage || _isVideo || _isAudio;

  GalleryEntry get _currentEntry => _entries.isEmpty
      ? GalleryEntry(nodeId: widget.nodeId, name: _name)
      : _entries[_currentIndex.clamp(0, _entries.length - 1)];

  String get _currentName => _galleryActive ? _currentEntry.name : _name;

  @visibleForTesting
  int get debugBytesCacheSize => _bytesCache.length;

  @visibleForTesting
  Set<String> get debugCachedNodeIds => _bytesCache.keys.toSet();

  TransformationController get _currentTransform =>
      _galleryActive ? _transformFor(_currentEntry.nodeId) : _transform;

  bool get _showPageIndicator => _galleryActive && _entries.length > 1;

  @override
  void initState() {
    super.initState();
    _name = widget.name;
    _shareService = widget.shareService ?? ShareService();
    final source = widget.gallery;
    _entries = _isImage && source != null && source.isNotEmpty
        ? source.toList()
        : <GalleryEntry>[];
    _galleryActive = _entries.isNotEmpty;
    if (_galleryActive) {
      final match =
          _entries.indexWhere((entry) => entry.nodeId == widget.nodeId);
      final requested = match >= 0 ? match : widget.initialIndex;
      _currentIndex = requested.clamp(0, _entries.length - 1);
      _pageController = PageController(initialPage: _currentIndex);
      _preloadAround(_currentIndex);
    }
    _bytes = !_galleryActive &&
            mediaContentTypeFor(widget.name) == null &&
            !_isPdfName(widget.name)
        ? ref.read(vaultServiceProvider).readFileBytes(widget.nodeId)
        : null;
    _transform = TransformationController();
    _zoomController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(() {
        final zoom = _zoom;
        final target = _zoomTarget;
        if (zoom != null && target != null) target.value = zoom.value;
      });
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _zoomController.dispose();
    for (final transform in _galleryTransforms.values) {
      transform.dispose();
    }
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final darkChrome = _darkChrome;
    final iconBrightness =
        darkChrome || OrbitColors.isDark ? Brightness.light : Brightness.dark;
    final darkSurface =
        darkChrome ? const Color(0xFF000000) : OrbitColors.background;
    final bytes = _bytes;
    final ocrEnabled = ref.watch(ocrEnabledProvider).valueOrNull ?? false;
    final canOcr = ocrEnabled && isOcrEligibleName(_currentName);
    final body = _galleryActive
        ? _galleryPreview(context, canOcr)
        : bytes == null
            ? _media(context, canOcr)
            : _preview(context, bytes, canOcr);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: iconBrightness,
        statusBarBrightness:
            OrbitColors.isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: darkSurface,
        systemNavigationBarIconBrightness: iconBrightness,
      ),
      child: Scaffold(
        backgroundColor: darkSurface,
        body: body,
      ),
    );
  }

  Widget _preview(
    BuildContext context,
    Future<Uint8List> bytes,
    bool canOcr,
  ) {
    return FutureBuilder<Uint8List>(
      future: bytes,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Stack(
          children: [
            Positioned.fill(child: _content(context, snapshot)),
            if (_isImage && data != null) _zoomControls(context),
            if (_isImage) _imageActionBar(context, canOcr),
            _topScrim(context, data?.length, canOcr),
          ],
        );
      },
    );
  }

  Widget _galleryPreview(BuildContext context, bool canOcr) {
    final entry = _currentEntry;
    return FutureBuilder<Uint8List>(
      future: _bytesFor(entry),
      builder: (context, snapshot) {
        final data = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        return Stack(
          children: [
            Positioned.fill(child: _galleryPager(context)),
            if (_galleryActive && _entries.length > 1) _galleryNav(context),
            if (data != null) _zoomControls(context),
            _imageActionBar(context, canOcr),
            _topScrim(context, data?.length, canOcr),
          ],
        );
      },
    );
  }

  Widget _galleryPager(BuildContext context) {
    return PageView.builder(
      key: const ValueKey('viewer-pager'),
      controller: _pageController,
      physics:
          _zoomed || _deleting ? const NeverScrollableScrollPhysics() : null,
      scrollBehavior: ScrollConfiguration.of(context).copyWith(
        overscroll: false,
        scrollbars: false,
      ),
      itemCount: _entries.length,
      onPageChanged: _onPageChanged,
      itemBuilder: (context, index) => _galleryPage(context, _entries[index]),
    );
  }

  Widget _galleryPage(BuildContext context, GalleryEntry entry) {
    final l10n = context.l10n;
    return FutureBuilder<Uint8List>(
      key: ValueKey('viewer-page-${entry.nodeId}'),
      future: _bytesFor(entry),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _previewMessage(
            context,
            Icons.lock_outline,
            l10n.viewerOpenFailed,
            dark: true,
          );
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return Center(
            child: Semantics(
              label: l10n.viewerOpeningFile,
              child: const CircularProgressIndicator(color: Colors.white),
            ),
          );
        }
        return _galleryImage(context, entry, bytes);
      },
    );
  }

  Widget _galleryImage(
    BuildContext context,
    GalleryEntry entry,
    Uint8List bytes,
  ) {
    final l10n = context.l10n;
    final transform = _transformFor(entry.nodeId);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _controlsVisible = !_controlsVisible),
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: () => _toggleZoom(transform),
      child: InteractiveViewer(
        transformationController: transform,
        minScale: 1,
        maxScale: 5,
        boundaryMargin: const EdgeInsets.all(80),
        clipBehavior: Clip.none,
        child: Center(
          child: RepaintBoundary(
            child: RotatedBox(
              key: const ValueKey('viewer-image-rotation'),
              quarterTurns: _quarterTurns,
              child: Image.memory(
                bytes,
                semanticLabel: entry.name,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stack) => _previewMessage(
                  context,
                  Icons.broken_image_outlined,
                  l10n.viewerShowImageFailed,
                  dark: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<Uint8List> _bytesFor(GalleryEntry entry) {
    return _bytesCache.putIfAbsent(entry.nodeId, () {
      final future = ref.read(vaultServiceProvider).readFileBytes(entry.nodeId);
      // Preloaded neighbours may fail before their page is built.
      future.ignore();
      return future;
    });
  }

  void _preloadAround(int index) {
    if (!mounted) return;
    for (var i = index - 1; i <= index + 1; i++) {
      if (i >= 0 && i < _entries.length) _bytesFor(_entries[i]);
    }
    _trimBytesCache(index);
  }

  void _trimBytesCache(int center) {
    if (_entries.isEmpty) {
      _bytesCache.clear();
      return;
    }
    final keep = <String>{
      for (var i = center - 2; i <= center + 2; i++)
        if (i >= 0 && i < _entries.length) _entries[i].nodeId,
    };
    _bytesCache.removeWhere((nodeId, _) => !keep.contains(nodeId));
  }

  void _onPageChanged(int index) {
    if (!_galleryActive || index == _currentIndex) return;
    if (index < 0 || index >= _entries.length) return;
    final previous = _currentEntry;
    _suppressZoomSync = true;
    _stopZoomAnimation();
    _galleryTransforms[previous.nodeId]?.value = Matrix4.identity();
    _currentIndex = index;
    _galleryTransforms[_currentEntry.nodeId]?.value = Matrix4.identity();
    _suppressZoomSync = false;
    _zoomed = false;
    if (!mounted) return;
    setState(() => _quarterTurns = 0);
    _preloadAround(index);
    _announcePage();
  }

  void _announcePage() {
    if (!mounted || !_galleryActive || _entries.isEmpty) return;
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    SemanticsService.announce(
      context.l10n.viewerPageSemantics(
        _currentIndex + 1,
        _entries.length,
        _currentEntry.name,
      ),
      direction,
    );
  }

  void _goToPage(int index) {
    final controller = _pageController;
    if (controller == null || !controller.hasClients) return;
    final target = index.clamp(0, _entries.length - 1);
    if (target == _currentIndex) return;
    final fade = orbitFade(context);
    if (fade == Duration.zero) {
      controller.jumpToPage(target);
    } else {
      controller.animateToPage(
        target,
        duration: fade,
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _galleryNav(BuildContext context) {
    final l10n = context.l10n;
    final canGoBack = !_zoomed && !_deleting && _currentIndex > 0;
    final canGoForward =
        !_zoomed && !_deleting && _currentIndex < _entries.length - 1;
    Widget button(
      Key key,
      IconData icon,
      String tooltip,
      VoidCallback? onPressed,
    ) {
      return Material(
        color: Colors.black.withOpacity(0.45),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          key: key,
          tooltip: tooltip,
          onPressed: onPressed,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          padding: EdgeInsets.zero,
          icon: Icon(
            icon,
            color: onPressed == null ? Colors.white38 : Colors.white,
            size: 26,
          ),
        ),
      );
    }

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: AnimatedOpacity(
          opacity: _controlsVisible ? 1 : 0,
          duration: orbitFade(context),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.two),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  button(
                    const ValueKey('viewer-prev'),
                    Icons.chevron_left_rounded,
                    l10n.viewerPreviousImage,
                    canGoBack ? () => _goToPage(_currentIndex - 1) : null,
                  ),
                  button(
                    const ValueKey('viewer-next'),
                    Icons.chevron_right_rounded,
                    l10n.viewerNextImage,
                    canGoForward ? () => _goToPage(_currentIndex + 1) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  TransformationController _transformFor(String nodeId) {
    return _galleryTransforms.putIfAbsent(nodeId, () {
      final controller = TransformationController();
      controller.addListener(() => _onTransformChanged(controller));
      return controller;
    });
  }

  void _onTransformChanged(TransformationController controller) {
    if (!mounted || !_galleryActive || _suppressZoomSync) return;
    if (controller != _currentTransform) return;
    final zoomed = controller.value.getMaxScaleOnAxis() > _zoomLockScale;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  Widget _zoomControls(BuildContext context) {
    final l10n = context.l10n;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 96,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
          child: Center(
            child: ValueListenableBuilder<Matrix4>(
              valueListenable: _currentTransform,
              builder: (context, matrix, child) {
                final scale = matrix.getMaxScaleOnAxis();
                final zoomed = scale > 1.02;
                if (!zoomed) return const SizedBox.shrink();
                return AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: orbitFade(context),
                  child: IgnorePointer(
                    ignoring: !_controlsVisible,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.62),
                        borderRadius: BorderRadius.circular(OrbitRadii.full),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.16),
                        ),
                      ),
                      padding: const EdgeInsets.only(left: 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _clampedLabel(
                            context,
                            '${(scale * 100).round()}%',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          IconButton(
                            key: const ValueKey('viewer-reset-zoom'),
                            tooltip: l10n.viewerResetZoom,
                            constraints: const BoxConstraints.tightFor(
                              width: 48,
                              height: 48,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: _resetZoom,
                            icon: const Icon(
                              Icons.center_focus_strong_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _clampedLabel(
    BuildContext context,
    String text, {
    TextStyle? style,
  }) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Text(text, maxLines: 1, style: style),
    );
  }

  Widget _media(BuildContext context, bool canOcr) {
    return Stack(
      children: [
        Positioned.fill(
          child: _isPdfName(widget.name)
              ? PdfView(nodeId: widget.nodeId, name: widget.name)
              : MediaView(
                  nodeId: widget.nodeId,
                  name: widget.name,
                  onControlsVisibilityChanged: _isVideo
                      ? (visible) {
                          if (!mounted || _mediaChromeVisible == visible) {
                            return;
                          }
                          setState(() => _mediaChromeVisible = visible);
                        }
                      : null,
                ),
        ),
        _topScrim(context, null, canOcr),
      ],
    );
  }

  Future<void> _openOcr() async {
    final entry = _currentEntry;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: OrbitColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
      builder: (context) => OcrSheet(nodeId: entry.nodeId, name: entry.name),
    );
  }

  Future<ViewerItemMetadata> _loadMetadata(GalleryEntry entry) async {
    final root = context.l10n.tabLibrary;
    try {
      final db = ref.read(databaseProvider);
      return await loadViewerItemMetadata(db, entry.nodeId, rootLabel: root);
    } on Object {
      return ViewerItemMetadata(location: root);
    }
  }

  Future<void> _openActions(int? byteCount) async {
    if (_deleting) return;
    final entry = _currentEntry;
    final metadata = _loadMetadata(entry);
    final action = await showModalBottomSheet<ViewerAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: OrbitColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
      builder: (sheetContext) => ViewerActionsSheet(
        name: entry.name,
        metadata: metadata,
        byteCount: byteCount,
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case ViewerAction.rename:
        await _renameCurrent(entry);
      case ViewerAction.details:
        await _showDetails(entry);
      case ViewerAction.saveCopy:
        await _saveCopy(entry);
      case ViewerAction.share:
        await _shareOrOpen(entry, open: false);
      case ViewerAction.openWith:
        await _shareOrOpen(entry, open: true);
      case ViewerAction.history:
        await _showHistory(entry);
      case ViewerAction.delete:
        await _delete();
    }
  }

  void _rotateImage() {
    if (!_isImage) return;
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
  }

  Future<void> _renameCurrent(GalleryEntry entry) async {
    final l10n = context.l10n;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        var edited = entry.name;
        return AlertDialog(
          title: Text(l10n.actionRename),
          content: TextFormField(
            key: const ValueKey('rename-field'),
            initialValue: entry.name,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: l10n.libraryRenameNameLabel),
            onChanged: (value) => edited = value,
            onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.actionCancel),
            ),
            FilledButton(
              key: const ValueKey('rename-save'),
              onPressed: () => Navigator.of(dialogContext).pop(edited),
              child: Text(l10n.actionRename),
            ),
          ],
        );
      },
    );
    final newName = name?.trim() ?? '';
    if (newName.isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).rename(entry.nodeId, newName);
      if (!mounted) return;
      setState(() {
        if (_galleryActive) {
          final index =
              _entries.indexWhere((item) => item.nodeId == entry.nodeId);
          if (index >= 0) {
            _entries[index] = GalleryEntry(
              nodeId: entry.nodeId,
              name: newName,
            );
          }
        } else {
          _name = newName;
        }
      });
      messenger.showSnackBar(SnackBar(content: Text(l10n.libraryRenamed)));
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRenameFailed)),
      );
    }
  }

  Future<ImageDimensions?> _dimensionsFor(GalleryEntry entry) async {
    try {
      final bytesFuture = _galleryActive ? _bytesFor(entry) : _bytes;
      if (bytesFuture == null) return null;
      return await decodeImageDimensions(await bytesFuture);
    } on Object {
      return null;
    }
  }

  Future<void> _showDetails(GalleryEntry entry) async {
    final metadata = _loadMetadata(entry);
    final dimensions = _isImage ? _dimensionsFor(entry) : null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: OrbitColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
      builder: (sheetContext) => ViewerDetailsSheet(
        name: entry.name,
        metadata: metadata,
        isImage: _isImage,
        dimensions: dimensions,
      ),
    );
  }

  Future<void> _saveCopy(GalleryEntry entry) async {
    final l10n = context.l10n;
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath(
        dialogTitle: l10n.librarySaveCopyDialogTitle,
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.folderPickerFailed)),
        );
      }
      return;
    }
    if (target == null || target.trim().isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = ref.read(vaultServiceProvider);
      final safeName = p.basename(entry.name);
      var destination = File(p.join(target, safeName));
      var suffix = 1;
      while (await destination.exists()) {
        final stem = p.basenameWithoutExtension(safeName);
        final ext = p.extension(safeName);
        destination = File(p.join(target, '$stem ($suffix)$ext'));
        suffix++;
      }
      await service.exportNodeToFile(entry.nodeId, destination);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.librarySaved(p.basename(destination.path))),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.librarySaveFailed)),
      );
    }
  }

  Future<void> _shareOrOpen(
    GalleryEntry entry, {
    required bool open,
  }) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          open
              ? l10n.viewerOpenAsPlaintextTitle
              : l10n.viewerShareAsPlaintextTitle,
        ),
        content: Text(l10n.viewerPlaintextDialogBody(entry.name)),
        actions: [
          TextButton(
            key: ValueKey(open ? 'viewer-open-cancel' : 'viewer-share-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key:
                ValueKey(open ? 'viewer-open-confirm' : 'viewer-share-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(open ? l10n.actionOpen : l10n.actionShare),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    File? decrypted;
    try {
      final appDir = ref.read(appDirectoryProvider);
      final tempDir = Directory(p.join(appDir.path, shareTempDirectoryName));
      await _clearShareTempDirectory(tempDir);
      decrypted = await ref.read(vaultServiceProvider).decryptToTempFile(
            entry.nodeId,
            directory: tempDir,
            fileName: entry.name,
          );
      final file = ShareFile(
        path: decrypted.path,
        mimeType: mimeTypeForName(entry.name),
      );
      final ok = open
          ? await _shareService.openFile(file)
          : await _shareService.shareFiles([file], title: entry.name);
      if (!ok) {
        await _cleanupTempFile(decrypted);
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                open ? l10n.openFileFailed : l10n.shareFileFailed,
              ),
            ),
          );
        }
      }
    } on VaultServiceException catch (error) {
      await _cleanupTempFile(decrypted);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on ShareException catch (error) {
      await _cleanupTempFile(decrypted);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      await _cleanupTempFile(decrypted);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            open ? l10n.openFileFailed : l10n.shareFileFailed,
          ),
        ),
      );
    }
  }

  Future<void> _clearShareTempDirectory(Directory directory) async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
    await directory.create(recursive: true);
  }

  Future<void> _cleanupTempFile(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // Native cleanup sweeps orbit-tmp on the next startup.
    }
  }

  Future<void> _showHistory(GalleryEntry entry) async {
    final history = ref.read(vaultServiceProvider).nodeHistory(entry.nodeId);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: OrbitColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
      builder: (sheetContext) => ViewerHistorySheet(
        name: entry.name,
        history: history,
      ),
    );
  }

  Widget _topScrim(BuildContext context, int? byteCount, bool canOcr) {
    final l10n = context.l10n;
    final darkChrome = _darkChrome;
    final chrome = darkChrome ? Colors.white : OrbitColors.textPrimary;
    final scrim = darkChrome ? const Color(0xFF000000) : OrbitColors.background;
    final chromeVisible = _isVideo ? _mediaChromeVisible : _controlsVisible;
    final compact =
        _isVideo && MediaQuery.orientationOf(context) == Orientation.landscape;
    final buttonConstraints =
        compact ? const BoxConstraints.tightFor(width: 40, height: 40) : null;
    final titleStyle = (compact
            ? Theme.of(context).textTheme.titleSmall
            : Theme.of(context).textTheme.titleMedium)
        ?.copyWith(
      color: chrome,
      fontWeight: FontWeight.w600,
    );
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !chromeVisible,
        child: AnimatedOpacity(
          opacity: chromeVisible ? 1 : 0,
          duration: orbitFade(context),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scrim.withOpacity(darkChrome ? 0.82 : 0.92),
                  scrim.withOpacity(0),
                ],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: compact
                    ? const EdgeInsets.fromLTRB(4, 0, 4, OrbitSpacing.two)
                    : const EdgeInsets.fromLTRB(
                        4,
                        4,
                        4,
                        OrbitSpacing.six,
                      ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: l10n.actionBack,
                      onPressed: () => Navigator.of(context).maybePop(),
                      constraints: buttonConstraints,
                      padding: compact ? EdgeInsets.zero : null,
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: chrome,
                        size: compact ? 18 : 22,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              _isAudio ? l10n.filterAudio : _currentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: titleStyle,
                            ),
                          ),
                          if (byteCount != null && !_showPageIndicator) ...[
                            const SizedBox(height: 1),
                            Text(
                              formatBytes(byteCount),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: darkChrome
                                        ? Colors.white70
                                        : OrbitColors.textSecondary,
                                  ),
                            ),
                          ],
                          if (_showPageIndicator) ...[
                            const SizedBox(height: OrbitSpacing.one),
                            _pageIndicator(context),
                          ],
                        ],
                      ),
                    ),
                    if (!_isImage && canOcr)
                      IconButton(
                        key: const ValueKey('viewer-ocr'),
                        tooltip: l10n.viewerOcrTooltip,
                        onPressed: _deleting ? null : _openOcr,
                        constraints: buttonConstraints,
                        padding: compact ? EdgeInsets.zero : null,
                        iconSize: compact ? 20 : null,
                        icon: Icon(
                          Icons.document_scanner_outlined,
                          color: chrome,
                        ),
                      ),
                    if (!_isImage && !_isVideo && !_isAudio)
                      IconButton(
                        tooltip: l10n.actionDelete,
                        onPressed: _deleting ? null : _delete,
                        constraints: buttonConstraints,
                        padding: compact ? EdgeInsets.zero : null,
                        iconSize: compact ? 20 : null,
                        icon: _deleting
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: chrome,
                                ),
                              )
                            : Icon(Icons.delete_outline_rounded, color: chrome),
                      ),
                    IconButton(
                      key: const ValueKey('viewer-more'),
                      tooltip: l10n.viewerMoreTooltip,
                      onPressed:
                          _deleting ? null : () => _openActions(byteCount),
                      constraints: buttonConstraints,
                      padding: compact ? EdgeInsets.zero : null,
                      iconSize: compact ? 20 : null,
                      icon: Icon(Icons.more_horiz_rounded, color: chrome),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _imageActionBar(BuildContext context, bool canOcr) {
    final l10n = context.l10n;
    Widget action({
      Key? key,
      required IconData icon,
      required String tooltip,
      required VoidCallback onPressed,
    }) {
      return IconButton(
        key: key,
        tooltip: tooltip,
        onPressed: _deleting ? null : onPressed,
        iconSize: 25,
        style: IconButton.styleFrom(
          foregroundColor: Colors.white,
          fixedSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          shape: const CircleBorder(),
        ),
        icon: Icon(icon),
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: AnimatedOpacity(
          opacity: _controlsVisible ? 1 : 0,
          duration: orbitFade(context),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withOpacity(0.84),
                  Colors.black.withOpacity(0),
                ],
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 36, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    action(
                      key: const ValueKey('viewer-share'),
                      icon: Icons.ios_share_rounded,
                      tooltip: l10n.actionShare,
                      onPressed: () => _shareOrOpen(_currentEntry, open: false),
                    ),
                    action(
                      key: const ValueKey('viewer-rotate'),
                      icon: Icons.rotate_right_rounded,
                      tooltip: l10n.viewerRotateTooltip,
                      onPressed: _rotateImage,
                    ),
                    if (canOcr)
                      action(
                        key: const ValueKey('viewer-ocr'),
                        icon: Icons.document_scanner_outlined,
                        tooltip: l10n.viewerOcrTooltip,
                        onPressed: _openOcr,
                      ),
                    action(
                      icon: Icons.info_outline_rounded,
                      tooltip: l10n.actionDetails,
                      onPressed: () => _showDetails(_currentEntry),
                    ),
                    action(
                      key: const ValueKey('viewer-delete'),
                      icon: Icons.delete_outline_rounded,
                      tooltip: l10n.actionDelete,
                      onPressed: _delete,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageIndicator(BuildContext context) {
    final current = _currentIndex + 1;
    final total = _entries.length;
    final l10n = context.l10n;
    return Semantics(
      key: const ValueKey('viewer-page-indicator'),
      container: true,
      label: l10n.viewerPageSemantics(current, total, _currentEntry.name),
      child: ExcludeSemantics(
        child: GlassSurface(
          borderRadius: BorderRadius.circular(OrbitRadii.full),
          blur: 8,
          tint: Colors.black,
          opacity: 0.42,
          border: Border.all(color: Colors.white.withOpacity(0.16)),
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.two,
            vertical: 2,
          ),
          child: AnimatedSwitcher(
            duration: orbitFade(context),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.center,
              children: [
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.35),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: Text(
              l10n.viewerPageIndicator(current, total),
              key: ValueKey('viewer-page-$current-$total'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                  ),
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
    final l10n = context.l10n;
    if (snapshot.hasError) {
      return _previewMessage(
        context,
        Icons.lock_outline,
        l10n.viewerOpenFailed,
        dark: _isImage,
      );
    }
    final bytes = snapshot.data;
    if (bytes == null) {
      return Center(
        child: Semantics(
          label: l10n.viewerOpeningFile,
          child: CircularProgressIndicator(
            color: _isImage ? Colors.white : null,
          ),
        ),
      );
    }
    final extension = p.extension(widget.name).toLowerCase();
    if (_imageExtensions.contains(extension)) {
      return _image(context, bytes);
    }
    if (isSvgPreviewName(widget.name)) {
      return _svgPreview(context, bytes);
    }
    return _DocumentBody(name: _currentName, bytes: bytes);
  }

  Widget _svgPreview(BuildContext context, Uint8List bytes) {
    final fallback = buildDocumentPreview(widget.name, bytes);
    if (bytes.length >= maxTextPreviewBytes) {
      return DocumentPreviewView(preview: fallback);
    }
    final source = utf8.decode(bytes, allowMalformed: true);
    if (!source.toLowerCase().contains('<svg')) {
      return DocumentPreviewView(preview: fallback);
    }
    return InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      boundaryMargin: const EdgeInsets.all(80),
      clipBehavior: Clip.none,
      child: Center(
        child: SvgPicture.string(
          source,
          fit: BoxFit.contain,
          semanticsLabel: widget.name,
          errorBuilder: (context, error, stack) =>
              DocumentPreviewView(preview: fallback),
        ),
      ),
    );
  }

  Widget _image(BuildContext context, Uint8List bytes) {
    final l10n = context.l10n;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _controlsVisible = !_controlsVisible),
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: () => _toggleZoom(),
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 5,
        boundaryMargin: const EdgeInsets.all(80),
        clipBehavior: Clip.none,
        child: Center(
          child: RepaintBoundary(
            child: RotatedBox(
              key: const ValueKey('viewer-image-rotation'),
              quarterTurns: _quarterTurns,
              child: Image.memory(
                bytes,
                semanticLabel: _currentName,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stack) => _previewMessage(
                  context,
                  Icons.broken_image_outlined,
                  l10n.viewerShowImageFailed,
                  dark: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _controllerZoomed(TransformationController controller) =>
      controller.value.getMaxScaleOnAxis() > 1.01;

  void _resetZoom() {
    final controller = _currentTransform;
    if (!_controllerZoomed(controller)) return;
    _animateZoom(controller, Matrix4.identity());
  }

  void _toggleZoom([TransformationController? controller]) {
    final target = controller ?? _currentTransform;
    final zoomed = _controllerZoomed(target);
    final matrix = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translate(
            -_doubleTapPosition.dx * 1.5,
            -_doubleTapPosition.dy * 1.5,
          )
          ..scale(2.5));
    _animateZoom(target, matrix);
  }

  void _animateZoom(TransformationController controller, Matrix4 target) {
    final fade = orbitFade(context);
    if (fade == Duration.zero) {
      controller.value = target;
      return;
    }
    _zoomController.stop();
    _zoomTarget = controller;
    _zoomController.duration = fade;
    _zoom = Matrix4Tween(
      begin: controller.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _zoomController, curve: Curves.easeOutCubic),
    );
    _zoomController.forward(from: 0);
  }

  void _stopZoomAnimation() {
    _zoomController.stop();
    _zoom = null;
    _zoomTarget = null;
  }

  Future<void> _delete() async {
    final gallery = _galleryActive;
    final entry = _currentEntry;
    final l10n = context.l10n;
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(vaultServiceProvider);
    try {
      await service.delete(entry.nodeId);
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.movedToTrash),
          action: SnackBarAction(
            label: l10n.actionUndo,
            onPressed: () => _undoDelete(
              service,
              messenger,
              entry.nodeId,
              entry.name,
              l10n,
            ),
          ),
        ),
      );
      if (!mounted) return;
      if (!gallery) {
        Navigator.of(context).pop(true);
        return;
      }
      final remaining = _entries.length - 1;
      if (remaining <= 0) {
        Navigator.of(context).pop(true);
        return;
      }
      _removeGalleryEntry(entry.nodeId);
    } on Object {
      if (!mounted) return;
      setState(() => _deleting = false);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.viewerDeleteFailed)),
      );
    }
  }

  void _removeGalleryEntry(String nodeId) {
    final removedIndex = _entries.indexWhere((entry) => entry.nodeId == nodeId);
    if (removedIndex == -1) return;
    final remaining = _entries.length - 1;
    var nextIndex = _currentIndex;
    if (removedIndex < _currentIndex) {
      nextIndex = _currentIndex - 1;
    }
    if (removedIndex == _currentIndex) {
      nextIndex = removedIndex < remaining ? removedIndex : removedIndex - 1;
    }
    _suppressZoomSync = true;
    _stopZoomAnimation();
    _bytesCache.remove(nodeId);
    _galleryTransforms[nodeId]?.value = Matrix4.identity();
    setState(() {
      _entries.removeAt(removedIndex);
      _currentIndex = nextIndex;
      _zoomed = false;
      _deleting = false;
      _quarterTurns = 0;
    });
    _galleryTransforms[_currentEntry.nodeId]?.value = Matrix4.identity();
    _suppressZoomSync = false;
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      final shown = controller.page?.round() ?? _currentIndex;
      if (shown != _currentIndex) controller.jumpToPage(_currentIndex);
    }
    _preloadAround(_currentIndex);
    _announcePage();
  }

  Future<void> _undoDelete(
    VaultService service,
    ScaffoldMessengerState messenger,
    String nodeId,
    String name,
    AppLocalizations l10n,
  ) async {
    try {
      await service.restoreNode(nodeId);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.libraryRestored(name))),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.viewerRestoreFailed)),
      );
    }
  }
}

class _DocumentBody extends StatefulWidget {
  const _DocumentBody({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  @override
  State<_DocumentBody> createState() => _DocumentBodyState();
}

class _DocumentBodyState extends State<_DocumentBody> {
  DocumentPreview? _preview;
  Future<DocumentPreview>? _pending;

  @override
  void initState() {
    super.initState();
    if (widget.bytes.length > _isolateThresholdBytes) {
      final name = widget.name;
      final bytes = widget.bytes;
      _pending = Isolate.run(() => buildDocumentPreview(name, bytes));
    } else {
      _preview = buildDocumentPreview(widget.name, widget.bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final preview = _preview;
    if (preview != null) {
      return DocumentPreviewView(preview: preview);
    }
    return FutureBuilder<DocumentPreview>(
      future: _pending,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _previewMessage(
            context,
            Icons.error_outline,
            l10n.viewerReadFileFailed,
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return Center(
            child: Semantics(
              label: l10n.viewerReadingDocument,
              child: const CircularProgressIndicator(),
            ),
          );
        }
        return DocumentPreviewView(preview: data);
      },
    );
  }
}

Widget _previewMessage(
  BuildContext context,
  IconData icon,
  String title, {
  String? detail,
  bool dark = false,
}) {
  final foreground = dark ? Colors.white : OrbitColors.textSecondary;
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
          Icon(icon, size: 36, color: foreground),
          const SizedBox(height: OrbitSpacing.three),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: dark ? Colors.white : null,
                ),
          ),
          if (detail != null) ...[
            const SizedBox(height: OrbitSpacing.one),
            Text(
              detail,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: dark ? Colors.white70 : null,
                  ),
            ),
          ],
        ],
      ),
    ),
  );
}
