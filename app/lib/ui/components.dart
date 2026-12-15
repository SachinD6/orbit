import 'package:flutter/material.dart';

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

  /// Paints a full accent gradient instead of a soft tonal tint.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.32);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? null : color.withOpacity(0.13),
          gradient: filled
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    color,
                    Color.lerp(color, OrbitColors.accentAlt, 0.45)!,
                  ],
                )
              : null,
          borderRadius: radius,
          border: filled
              ? null
              : Border.all(color: color.withOpacity(0.18)),
        ),
        child: Icon(
          icon,
          size: iconSize ?? size * 0.5,
          color: filled ? OrbitColors.onAccent : color,
        ),
      ),
    );
  }
}

/// 44dp tinted tile used before file and folder names.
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
    Theme.of(context);
    final visual = fileVisual(name, folder: folder);
    final radius = BorderRadius.circular(size * 0.32);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              visual.tint.withOpacity(0.24),
              visual.tint.withOpacity(0.09),
            ],
          ),
          borderRadius: radius,
          border: Border.all(color: visual.tint.withOpacity(0.18)),
        ),
        child: Icon(visual.icon, size: size * 0.5, color: visual.tint),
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
    this.loadThumbnail,
  });

  final String nodeId;
  final String name;
  final double size;
  final ThumbnailLoader? loadThumbnail;

  @override
  State<ThumbnailImage> createState() => _ThumbnailImageState();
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
          if (snapshot.hasError) return _placeholder();
          final entry = snapshot.data;
          if (entry == null) return _placeholder();
          return _entryTile(context, entry);
        },
      ),
    );
  }

  Widget _placeholder() => TypeTile(name: widget.name, size: widget.size);

  Widget _entryTile(BuildContext context, ThumbnailEntry entry) {
    final cacheWidth =
        (widget.size * MediaQuery.devicePixelRatioOf(context)).round();
    final radius = BorderRadius.circular(widget.size * 0.32);
    return Container(
      width: widget.size,
      height: widget.size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _averageColor(entry.color),
        borderRadius: radius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: OrbitColors.hairline.withOpacity(0.7)),
      ),
      child: Image.memory(
        entry.jpegBytes,
        width: widget.size,
        height: widget.size,
        cacheWidth: cacheWidth > 0 ? cacheWidth : null,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _placeholder(),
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
    Theme.of(context);
    return Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.large),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      child: child,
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
        OrbitSpacing.four + OrbitSpacing.one,
        OrbitSpacing.six,
        OrbitSpacing.four,
        OrbitSpacing.two + OrbitSpacing.one,
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 14,
            decoration: BoxDecoration(
              gradient: OrbitColors.accentGradient,
              borderRadius: BorderRadius.circular(OrbitRadii.full),
            ),
          ),
          const SizedBox(width: OrbitSpacing.two),
          Flexible(
            child: Text(
              label.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four + OrbitSpacing.one,
        OrbitSpacing.six,
        OrbitSpacing.four,
        OrbitSpacing.three,
      ),
      child: Text(title, style: Theme.of(context).textTheme.displaySmall),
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
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OrbitSpacing.six,
        vertical: OrbitSpacing.eight,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              gradient: OrbitColors.heroGradient,
              shape: BoxShape.circle,
              border: Border.all(color: OrbitColors.heroBorder),
            ),
            child: Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: OrbitColors.accent.withOpacity(0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 28, color: OrbitColors.accent),
              ),
            ),
          ),
          const SizedBox(height: OrbitSpacing.six),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: OrbitSpacing.two),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: OrbitColors.textSecondary,
              ),
            ),
          ),
          if (primary != null || secondary != null) ...[
            const SizedBox(height: OrbitSpacing.six),
            Wrap(
              spacing: OrbitSpacing.three,
              runSpacing: OrbitSpacing.three,
              alignment: WrapAlignment.center,
              children: [
                if (primary != null)
                  FilledButton(onPressed: onPrimary, child: Text(primary)),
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
    );
  }
}
