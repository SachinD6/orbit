import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../vault/thumbnail_cache.dart';
import 'format.dart';
import 'tokens.dart';

/// Rounded tonal icon badge used in cards, lists, and settings rows.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 40,
    this.iconSize,
    this.filled = false,
  });

  final IconData icon;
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
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          borderRadius: radius,
        ),
        child: Icon(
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
        child: Icon(
          visual.icon,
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
  });

  final String nodeId;
  final String name;
  final double size;
  final double? width;
  final double? height;
  final double? borderRadius;
  final ThumbnailLoader? loadThumbnail;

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
                icon: const Icon(Icons.arrow_back_rounded, size: 21),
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
    required this.icon,
    required this.title,
    required this.body,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = primaryLabel;
    final secondary = secondaryLabel;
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
                  color: OrbitColors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 28, color: OrbitColors.accent),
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
