import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../vault/thumbnail_cache.dart';
import 'format.dart';
import 'orbit_icons.dart';
import 'tokens.dart';

/// Rounded tonal icon badge used in cards, lists, and settings rows.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    this.icon,
    this.glyph,
    required this.color,
    this.size = 40,
    this.iconSize,
    this.filled = false,
  }) : assert(icon != null || glyph != null, 'IconBadge needs icon or glyph');

  final IconData? icon;
  final OrbitGlyph? glyph;
  final Color color;
  final double size;
  final double? iconSize;

  /// Solid accent tile instead of a quiet neutral surface.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.32);
    final background = filled
        ? OrbitColors.accent
        : color.withOpacity(OrbitColors.isDark ? 0.20 : 0.10);
    final foreground = filled ? OrbitColors.onAccent : color;
    final glyph = this.glyph;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          borderRadius: radius,
        ),
        child: glyph != null
            ? Center(
                child: OrbitIcon(
                  glyph,
                  size: iconSize ?? size * 0.5,
                  color: foreground,
                ),
              )
            : Icon(
                icon,
                size: iconSize ?? size * 0.5,
                color: foreground,
              ),
      ),
    );
  }
}

/// Compact file/folder tile used before names when no raster thumbnail exists.
class TypeTile extends StatelessWidget {
  const TypeTile({
    super.key,
    required this.name,
    this.folder = false,
    this.size = 44,
  });

  final String name;
  final bool folder;
  final double size;

  @override
  Widget build(BuildContext context) {
    final visual = fileVisual(name, folder: folder);
    final radius = BorderRadius.circular(OrbitRadii.tile);
    final tint = folder ? OrbitColors.accent : visual.tint;
    final background = folder
        ? OrbitColors.accentSoft
        : tint.withOpacity(OrbitColors.isDark ? 0.18 : 0.10);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          borderRadius: radius,
        ),
        child: OrbitIcon(
          visual.glyph,
          size: size * 0.48,
          color: tint,
        ),
      ),
    );
  }
}

/// Loads one thumbnail entry for a node id. Screens pass the vault service
/// method here, which keeps this widget free of provider lookups.
typedef ThumbnailLoader = Future<ThumbnailEntry?> Function(String nodeId);

/// A [size]dp image tile. While the loader is running, returns null, or
/// fails it shows the type tile icon. Once the entry lands the average
/// color fills the tile behind the decoded JPEG.
class ThumbnailImage extends StatefulWidget {
  const ThumbnailImage({
    super.key,
    required this.nodeId,
    required this.name,
    this.size = 48,
    this.width,
    this.height,
    this.borderRadius,
    this.loadThumbnail,
    this.onAspectRatio,
  });

  final String nodeId;
  final String name;
  final double size;
  final double? width;
  final double? height;
  final double? borderRadius;
  final ThumbnailLoader? loadThumbnail;
  final ValueChanged<double>? onAspectRatio;

  double get tileWidth => width ?? size;
  double get tileHeight => height ?? size;

  @override
  State<ThumbnailImage> createState() => _ThumbnailImageState();
}

/// File tile that shows a thumbnail or generated cover whenever available and
/// falls back to a themed [TypeTile]. Folders always use the folder tile.
class FileTile extends StatelessWidget {
  const FileTile({
    super.key,
    required this.nodeId,
    required this.name,
    this.folder = false,
    this.size = 44,
    this.width,
    this.height,
    this.loadThumbnail,
  });

  final String nodeId;
  final String name;
  final bool folder;
  final double size;
  final double? width;
  final double? height;
  final ThumbnailLoader? loadThumbnail;

  @override
  Widget build(BuildContext context) {
    final tileWidth = width ?? size;
    final tileHeight = height ?? size;
    if (folder) {
      return SizedBox(
        width: tileWidth,
        height: tileHeight,
        child: Center(child: TypeTile(name: name, folder: true, size: size)),
      );
    }
    return ThumbnailImage(
      nodeId: nodeId,
      name: name,
      size: size,
      width: tileWidth,
      height: tileHeight,
      loadThumbnail: loadThumbnail,
    );
  }
}

class _ThumbnailImageState extends State<ThumbnailImage> {
  Future<ThumbnailEntry?>? _future;
  ThumbnailEntry? _reportedEntry;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(ThumbnailImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nodeId != widget.nodeId ||
        oldWidget.name != widget.name ||
        oldWidget.loadThumbnail != widget.loadThumbnail) {
      _future = _load();
    }
  }

  Future<ThumbnailEntry?>? _load() {
    final loader = widget.loadThumbnail;
    if (loader == null) return null;
    try {
      return loader(widget.nodeId);
    } on Object {
      return Future<ThumbnailEntry?>.value(null);
    }
  }

  void _reportAspectRatio(ThumbnailEntry entry) {
    if (identical(entry, _reportedEntry)) return;
    _reportedEntry = entry;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final callback = widget.onAspectRatio;
      if (callback == null) return;
      final ratio = jpegAspectRatio(entry.jpegBytes);
      if (ratio != null) callback(ratio);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: widget.name,
      child: FutureBuilder<ThumbnailEntry?>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) return _placeholder(context);
          final entry = snapshot.data;
          if (entry == null) return _placeholder(context);
          _reportAspectRatio(entry);
          return _entryTile(context, entry);
        },
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final width = widget.tileWidth;
    final height = widget.tileHeight;
    if (width == height) return TypeTile(name: widget.name, size: width);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: OrbitColors.surface,
        borderRadius: BorderRadius.circular(OrbitRadii.tile),
      ),
      alignment: Alignment.center,
      child: TypeTile(name: widget.name, size: height),
    );
  }

  Widget _entryTile(BuildContext context, ThumbnailEntry entry) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final tileWidth = widget.width ?? widget.size;
    final tileHeight = widget.height ?? widget.size;
    final cacheWidth = (tileWidth * dpr).round();
    final cacheHeight = (tileHeight * dpr).round();
    final radius = BorderRadius.circular(
      widget.borderRadius ?? OrbitRadii.tile,
    );
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Container(
      width: tileWidth,
      height: tileHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _averageColor(entry.color),
        borderRadius: radius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: OrbitColors.hairline.withOpacity(0.5)),
      ),
      child: Image.memory(
        entry.jpegBytes,
        width: tileWidth,
        height: tileHeight,
        cacheWidth: cacheWidth > 0 ? cacheWidth : null,
        cacheHeight: cacheHeight > 0 ? cacheHeight : null,
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || reduceMotion) return child;
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: child,
          );
        },
        errorBuilder: (context, error, stackTrace) => _placeholder(context),
      ),
    );
  }

  Color? _averageColor(List<int> rgb) {
    if (rgb.length != 3) return null;
    int channel(int value) => value.clamp(0, 255).toInt();
    return Color.fromARGB(
      255,
      channel(rgb[0]),
      channel(rgb[1]),
      channel(rgb[2]),
    );
  }
}

/// Grouped surface with one hairline border and no shadow.
class OrbitCard extends StatelessWidget {
  const OrbitCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(OrbitRadii.large);
    return Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: OrbitColors.hairline),
      ),
      child: child,
    );
  }
}

/// Hairline divider for grouped rows, inset to line up with row text after a
/// leading tile.
class OrbitRowDivider extends StatelessWidget {
  const OrbitRowDivider({super.key, this.indent = 72});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: const Divider(height: 1, thickness: 1),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.section,
        OrbitSpacing.four,
        OrbitSpacing.two,
      ),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 0.7,
              fontWeight: FontWeight.w700,
              color: OrbitColors.textSecondary,
            ),
      ),
    );
  }
}

/// Large screen title with an optional trailing action and back affordance.
class PageTitle extends StatelessWidget {
  const PageTitle(
    this.title, {
    super.key,
    this.trailing,
    this.onBack,
    this.subtitle,
  });

  final String title;
  final Widget? trailing;
  final VoidCallback? onBack;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = subtitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        OrbitSpacing.four,
        OrbitSpacing.page,
        OrbitSpacing.two,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (onBack != null) ...[
            Material(
              color: OrbitColors.surfaceRaised,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                tooltip: context.l10n.actionBack,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onBack!();
                },
                icon: const OrbitIcon(OrbitGlyph.back, size: 21),
              ),
            ),
            const SizedBox(width: OrbitSpacing.three),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.displaySmall,
                ),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: OrbitColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: OrbitSpacing.three),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class OrbitEmptyState extends StatelessWidget {
  const OrbitEmptyState({
    super.key,
    this.icon,
    this.glyph,
    required this.title,
    required this.body,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.iconColor,
  }) : assert(icon != null || glyph != null,
            'OrbitEmptyState needs icon or glyph');

  final IconData? icon;
  final OrbitGlyph? glyph;
  final String title;
  final String body;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = primaryLabel;
    final secondary = secondaryLabel;
    final tint = iconColor ?? OrbitColors.accent;
    final glyph = this.glyph;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.six,
            vertical: OrbitSpacing.eight,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: tint.withOpacity(OrbitColors.isDark ? 0.18 : 0.10),
                  shape: BoxShape.circle,
                ),
                child: glyph != null
                    ? Center(
                        child: OrbitIcon(glyph, size: 28, color: tint),
                      )
                    : Icon(icon, size: 28, color: tint),
              ),
              const SizedBox(height: OrbitSpacing.four),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: OrbitSpacing.two),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  body,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: OrbitColors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ),
              if (primary != null || secondary != null) ...[
                const SizedBox(height: OrbitSpacing.five),
                Wrap(
                  spacing: OrbitSpacing.three,
                  runSpacing: OrbitSpacing.three,
                  alignment: WrapAlignment.center,
                  children: [
                    if (primary != null)
                      FilledButton(
                        onPressed: onPrimary,
                        child: Text(primary),
                      ),
                    if (secondary != null)
                      OutlinedButton(
                        onPressed: onSecondary,
                        child: Text(secondary),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Flat app background. No aurora glows or gradients.
class OrbitBackdrop extends StatelessWidget {
  const OrbitBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: OrbitColors.background, child: child);
  }
}

/// Tactile scale-in press target with light haptic feedback. Used for hero
/// and category cards where press scale gives clearer feedback than a ripple.
class OrbitPressable extends StatefulWidget {
  const OrbitPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius,
    this.semanticLabel,
    this.haptic = true,
    this.scale = 0.975,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final String? semanticLabel;
  final bool haptic;
  final double scale;

  @override
  State<OrbitPressable> createState() => _OrbitPressableState();
}

class _OrbitPressableState extends State<OrbitPressable> {
  var _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: AnimatedScale(
        scale: _pressed && enabled ? widget.scale : 1.0,
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: widget.borderRadius,
          clipBehavior:
              widget.borderRadius == null ? Clip.none : Clip.antiAlias,
          child: InkWell(
            borderRadius: widget.borderRadius,
            onTap: enabled
                ? () {
                    if (widget.haptic) HapticFeedback.selectionClick();
                    widget.onTap!();
                  }
                : null,
            onHighlightChanged: _setPressed,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class OrbitPhotoTile extends StatelessWidget {
  const OrbitPhotoTile({
    super.key,
    required this.nodeId,
    required this.name,
    required this.loadThumbnail,
    required this.onTap,
    required this.onLongPress,
    this.bytes,
    this.isVideo = false,
    this.selecting = false,
    this.selected = false,
    this.aspectRatio = 1.0,
    this.onAspectRatio,
  });

  final String nodeId;
  final String name;
  final ThumbnailLoader loadThumbnail;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final int? bytes;
  final bool isVideo;
  final bool selecting;
  final bool selected;
  final double aspectRatio;
  final ValueChanged<double>? onAspectRatio;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth;
        final clamped = aspectRatio.clamp(0.5, 2.0).toDouble();
        return Stack(
          children: [
            GestureDetector(
              onLongPress: onLongPress,
              child: OrbitPressable(
                borderRadius: BorderRadius.zero,
                scale: 0.94,
                haptic: false,
                semanticLabel: name,
                onTap: onTap,
                child: ClipRect(
                  child: SizedBox(
                    width: size,
                    height: size / clamped,
                    child: ExcludeSemantics(
                      child: ThumbnailImage(
                        nodeId: nodeId,
                        name: name,
                        size: size,
                        height: size / clamped,
                        borderRadius: 0,
                        loadThumbnail: loadThumbnail,
                        onAspectRatio: onAspectRatio,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (selected)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: OrbitColors.accent, width: 2.5),
                    ),
                  ),
                ),
              ),
            if (selecting)
              Positioned(
                top: 8,
                right: 8,
                child: IgnorePointer(
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: OrbitIcon(
                      selected ? OrbitGlyph.checkCircle : OrbitGlyph.circle,
                      key: ValueKey('select-check-$nodeId'),
                      size: 22,
                      color: selected
                          ? OrbitColors.accent
                          : OrbitColors.textSecondary,
                    ),
                  ),
                ),
              )
            else if (bytes != null)
              Positioned(
                top: 8,
                right: 8,
                child: IgnorePointer(
                  child: Text(
                    formatBytes(bytes!),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      shadows: [
                        Shadow(
                          color: Color(0x99000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (isVideo)
              const Positioned(
                left: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: OrbitIcon(
                    OrbitGlyph.play,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Callers pass a [height] that grows with the text scale.
class OrbitFilterTabs extends StatelessWidget implements PreferredSizeWidget {
  const OrbitFilterTabs({
    super.key,
    required this.active,
    required this.onSelect,
    this.height = 48,
  });

  static const baseHeight = 48.0;

  final FileFilter active;
  final ValueChanged<FileFilter> onSelect;
  final double height;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.only(start: 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final filter in FileFilter.values)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 24),
                child: Semantics(
                  button: true,
                  selected: filter == active,
                  label: localizedFilterLabel(filter, l10n),
                  child: InkWell(
                    key: ValueKey('timeline-tab-${filter.name}'),
                    onTap: () => onSelect(filter),
                    child: IntrinsicWidth(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              localizedFilterLabel(filter, l10n),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: filter == active
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: filter == active
                                    ? OrbitColors.accent
                                    : OrbitColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              height: 3,
                              decoration: BoxDecoration(
                                color: filter == active
                                    ? OrbitColors.accent
                                    : Colors.transparent,
                                borderRadius:
                                    BorderRadius.circular(OrbitRadii.full),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class OrbitDateHeader extends StatelessWidget {
  const OrbitDateHeader({
    super.key,
    required this.label,
    required this.allSelected,
    required this.onToggle,
    this.textKey,
  });

  final String label;
  final bool allSelected;
  final VoidCallback onToggle;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.five,
          OrbitSpacing.four,
          OrbitSpacing.two,
          OrbitSpacing.two,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                key: textKey,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: OrbitColors.textPrimary,
                ),
              ),
            ),
            IconButton(
              key: ValueKey('section-select-$label'),
              tooltip: context.l10n.actionSelectAll,
              onPressed: onToggle,
              icon: OrbitIcon(
                allSelected ? OrbitGlyph.checkCircle : OrbitGlyph.circle,
                size: 26,
                color:
                    allSelected ? OrbitColors.accent : OrbitColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TimelineSection {
  const TimelineSection(this.key, this.date);

  final GlobalKey key;
  final DateTime date;
}

const _scrubTrackExtent = 180.0;

class OrbitTimelineScroll extends StatefulWidget {
  const OrbitTimelineScroll({
    super.key,
    required this.controller,
    required this.sections,
    required this.topOffset,
    required this.labelFor,
    required this.child,
  });

  final ScrollController controller;
  final List<TimelineSection> sections;
  final double topOffset;
  final String Function(DateTime date) labelFor;
  final Widget child;

  @override
  State<OrbitTimelineScroll> createState() => _OrbitTimelineScrollState();
}

class _OrbitTimelineScrollState extends State<OrbitTimelineScroll> {
  Timer? _hideTimer;
  String? _label;
  var _visible = false;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _show() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _visible = false);
    });
    if (!_visible) setState(() => _visible = true);
  }

  void _updateLabel() {
    if (widget.sections.isEmpty) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final viewportTop = box.localToGlobal(Offset.zero).dy;
    var current = widget.sections.first;
    for (final section in widget.sections) {
      final header =
          section.key.currentContext?.findRenderObject() as RenderBox?;
      if (header == null || !header.hasSize) continue;
      final top = header.localToGlobal(Offset.zero).dy - viewportTop;
      if (top <= widget.topOffset + 4) current = section;
    }
    final label = widget.labelFor(current.date);
    if (label != _label) setState(() => _label = label);
  }

  void _onDrag(DragUpdateDetails details) {
    _show();
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final max = controller.position.maxScrollExtent;
    if (max <= 0) return;
    final target =
        (controller.offset + details.delta.dy / _scrubTrackExtent * max)
            .clamp(0.0, max)
            .toDouble();
    controller.jumpTo(target);
    _updateLabel();
  }

  @override
  Widget build(BuildContext context) {
    final showPill = widget.sections.length >= 2;
    final label = _label ??
        (widget.sections.isEmpty
            ? ''
            : widget.labelFor(widget.sections.first.date));
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            _show();
            _updateLabel();
            return false;
          },
          child: widget.child,
        ),
        if (showPill)
          Positioned(
            right: 8,
            top: 0,
            bottom: 0,
            child: Center(
              child: AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: _onDrag,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: OrbitColors.surfaceRaised.withOpacity(0.92),
                        borderRadius: BorderRadius.circular(OrbitRadii.full),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.18),
                            blurRadius: 12,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          OrbitIcon(
                            OrbitGlyph.chevronUp,
                            size: 16,
                            color: OrbitColors.textPrimary,
                          ),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: OrbitColors.textPrimary,
                            ),
                          ),
                          OrbitIcon(
                            OrbitGlyph.chevronDown,
                            size: 16,
                            color: OrbitColors.textPrimary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
