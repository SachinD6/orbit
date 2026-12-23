import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'tokens.dart';

/// Material 3 emphasized easing, spring physics, and the shared durations.
/// Every helper drops to zero when the system asks for reduced motion.
abstract final class OrbitMotion {
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  static const SpringDescription springSnappy =
      SpringDescription(mass: 1, stiffness: 520, damping: 32);
  static const SpringDescription springGentle =
      SpringDescription(mass: 1, stiffness: 320, damping: 28);

  static const Duration fast = Duration(milliseconds: 140);
  static const Duration medium = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 360);

  /// [base], or zero when animations are disabled.
  static Duration duration(BuildContext context, Duration base) =>
      MediaQuery.of(context).disableAnimations ? Duration.zero : base;
}

/// Resolved header heights after text scaling.
@immutable
class OrbitHeaderMetrics {
  const OrbitHeaderMetrics({
    required this.canExpand,
    required this.collapsedHeight,
    required this.expandedHeight,
  });

  /// False on short or landscape screens, with reduced motion, or when the
  /// caller forces the compact bar.
  final bool canExpand;

  /// Toolbar height of the pinned compact bar, without the bottom widget.
  final double collapsedHeight;

  /// Toolbar plus viewing area height, without the bottom widget. Equals
  /// [collapsedHeight] when [canExpand] is false.
  final double expandedHeight;

  /// Scroll distance between expanded and collapsed. Zero when the header
  /// cannot expand. Pass this to [OrbitExpandableHeaderSnap.collapseExtent].
  double get collapseExtent => expandedHeight - collapsedHeight;
}

/// One UI viewing-area header. On tall portrait phones a large title sits in
/// a calm viewing area above the content and collapses into a compact pinned
/// toolbar as the list scrolls. Short screens (under 580dp tall), landscape,
/// and reduced motion get the compact pinned toolbar only.
///
/// This is a sliver. Place it first in a [CustomScrollView], and wrap the
/// scroll view in [OrbitExpandableHeaderSnap] for the binary snap.
class OrbitExpandableHeader extends StatelessWidget {
  const OrbitExpandableHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.titleKey,
    this.leading,
    this.actions,
    this.bottom,
    this.expandedHeight = 148.0,
    this.collapsedHeight = 60.0,
    this.forceCollapsed = false,
    this.centerExpanded = false,
    this.showBottomBorder = true,
    this.horizontalTitlePadding = OrbitSpacing.page,
    this.automaticallyImplyLeading = true,
  });

  final String title;
  final String? subtitle;

  /// Lands on exactly one title [Text] at a time, so `find.byKey` matches one
  /// widget in either state.
  final Key? titleKey;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final double expandedHeight;
  final double collapsedHeight;
  final bool forceCollapsed;
  final bool centerExpanded;
  final bool showBottomBorder;
  final double horizontalTitlePadding;
  final bool automaticallyImplyLeading;

  /// Minimum screen height for the expanded viewing area.
  static const double minExpandableHeight = 580;

  /// Whether the viewing area can open on this screen.
  static bool canExpandFor(BuildContext context,
      {bool forceCollapsed = false}) {
    if (forceCollapsed) return false;
    final media = MediaQuery.of(context);
    final size = media.size;
    return !media.disableAnimations &&
        size.height >= minExpandableHeight &&
        size.height >= size.width;
  }

  /// Heights after text scaling. Large text grows the bars instead of
  /// clipping or overflowing the title.
  static OrbitHeaderMetrics metricsFor(
    BuildContext context, {
    double expandedHeight = 148.0,
    double collapsedHeight = 60.0,
    bool forceCollapsed = false,
    bool hasSubtitle = false,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final compactTitle = scaler.scale(20) * 1.25;
    final collapsed = math.max(collapsedHeight, compactTitle + 20);
    final canExpand = canExpandFor(context, forceCollapsed: forceCollapsed);
    if (!canExpand) {
      return OrbitHeaderMetrics(
        canExpand: false,
        collapsedHeight: collapsed,
        expandedHeight: collapsed,
      );
    }
    final largeTitle = scaler.scale(34) * 1.18;
    final detail = hasSubtitle ? scaler.scale(13.5) * 1.35 + 4 : 0.0;
    final grown = collapsed + largeTitle + detail + 24;
    final expanded = math.max(expandedHeight, grown);
    return OrbitHeaderMetrics(
      canExpand: true,
      collapsedHeight: collapsed,
      expandedHeight: math.max(expanded, collapsed + 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = metricsFor(
      context,
      expandedHeight: expandedHeight,
      collapsedHeight: collapsedHeight,
      forceCollapsed: forceCollapsed,
      hasSubtitle: subtitle != null,
    );
    final bottomHeight = bottom?.preferredSize.height ?? 0.0;
    final compactStyle = theme.textTheme.titleLarge?.copyWith(
      fontSize: 20,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: OrbitColors.textPrimary,
    );

    if (!metrics.canExpand) {
      return SliverAppBar(
        pinned: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: OrbitColors.background,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: automaticallyImplyLeading,
        leading: leading,
        actions: actions,
        bottom: bottom,
        toolbarHeight: metrics.collapsedHeight,
        titleSpacing: leading == null ? horizontalTitlePadding : null,
        title: Semantics(
          header: true,
          child: Text(
            title,
            key: titleKey,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: compactStyle,
          ),
        ),
        shape: showBottomBorder
            ? Border(bottom: BorderSide(color: OrbitColors.hairline))
            : null,
      );
    }

    return SliverAppBar(
      pinned: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: OrbitColors.background,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: automaticallyImplyLeading,
      leading: leading,
      actions: actions,
      bottom: bottom,
      toolbarHeight: metrics.collapsedHeight,
      collapsedHeight: metrics.collapsedHeight,
      expandedHeight: metrics.expandedHeight + bottomHeight,
      titleSpacing: leading == null ? horizontalTitlePadding : null,
      title: _CompactTitle(
        title: title,
        titleKey: titleKey,
        style: compactStyle,
        metrics: metrics,
        bottomHeight: bottomHeight,
      ),
      flexibleSpace: _ViewingArea(
        title: title,
        subtitle: subtitle,
        titleKey: titleKey,
        metrics: metrics,
        bottomHeight: bottomHeight,
        centered: centerExpanded,
        showBottomBorder: showBottomBorder,
        horizontalPadding: horizontalTitlePadding,
      ),
    );
  }
}

/// Collapse progress: 1 fully expanded, 0 fully collapsed.
double _expandProgress(
  BuildContext context,
  double currentExtent,
  OrbitHeaderMetrics metrics,
  double bottomHeight,
) {
  final settings =
      context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
  double minExtent;
  double maxExtent;
  if (settings != null) {
    minExtent = settings.minExtent;
    maxExtent = settings.maxExtent;
    currentExtent = settings.currentExtent;
  } else {
    final top = MediaQuery.paddingOf(context).top;
    minExtent = top + metrics.collapsedHeight + bottomHeight;
    maxExtent = top + metrics.expandedHeight + bottomHeight;
  }
  final range = maxExtent - minExtent;
  if (range <= 0) return 0;
  return ((currentExtent - minExtent) / range).clamp(0.0, 1.0).toDouble();
}

// The large title fades out between t = 1.0 and 0.35, the compact title
// fades in between t = 0.45 and 0.0. The key follows the dominant title.
const double _largeFadeEnd = 0.35;
const double _compactFadeStart = 0.45;
const double _keySwitch = 0.4;

class _CompactTitle extends StatelessWidget {
  const _CompactTitle({
    required this.title,
    required this.titleKey,
    required this.style,
    required this.metrics,
    required this.bottomHeight,
  });

  final String title;
  final Key? titleKey;
  final TextStyle? style;
  final OrbitHeaderMetrics metrics;
  final double bottomHeight;

  @override
  Widget build(BuildContext context) {
    final t = _expandProgress(context, 0, metrics, bottomHeight);
    if (t >= _compactFadeStart) return const SizedBox.shrink();
    final opacity = (1 - t / _compactFadeStart).clamp(0.0, 1.0).toDouble();
    return Opacity(
      opacity: opacity,
      child: Semantics(
        header: true,
        child: Text(
          title,
          key: t < _keySwitch ? titleKey : null,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    );
  }
}

class _ViewingArea extends StatelessWidget {
  const _ViewingArea({
    required this.title,
    required this.subtitle,
    required this.titleKey,
    required this.metrics,
    required this.bottomHeight,
    required this.centered,
    required this.showBottomBorder,
    required this.horizontalPadding,
  });

  final String title;
  final String? subtitle;
  final Key? titleKey;
  final OrbitHeaderMetrics metrics;
  final double bottomHeight;
  final bool centered;
  final bool showBottomBorder;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final t = _expandProgress(
          context,
          constraints.maxHeight,
          metrics,
          bottomHeight,
        );
        final largeOpacity = ((t - _largeFadeEnd) / (1 - _largeFadeEnd))
            .clamp(0.0, 1.0)
            .toDouble();
        final borderOpacity = (1 - t / 0.2).clamp(0.0, 1.0).toDouble();
        final detail = subtitle;
        final align = centered ? Alignment.bottomCenter : Alignment.bottomLeft;
        final textAlign = centered ? TextAlign.center : TextAlign.start;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (largeOpacity > 0)
              Positioned(
                left: horizontalPadding,
                right: horizontalPadding,
                top:
                    MediaQuery.paddingOf(context).top + metrics.collapsedHeight,
                bottom: bottomHeight + 14,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: align,
                    minHeight: 0,
                    maxHeight: double.infinity,
                    child: Opacity(
                      opacity: largeOpacity,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: centered
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              key: t >= _keySwitch ? titleKey : null,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: textAlign,
                              style: theme.textTheme.displaySmall?.copyWith(
                                fontSize: 34,
                                height: 1.18,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                                color: OrbitColors.textPrimary,
                              ),
                            ),
                          ),
                          if (detail != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: textAlign,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 13.5,
                                height: 1.35,
                                fontWeight: FontWeight.w500,
                                color: OrbitColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (showBottomBorder && borderOpacity > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 1,
                child: ColoredBox(
                  color: OrbitColors.hairline.withOpacity(borderOpacity),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Binary snap for [OrbitExpandableHeader]. When the user lets go with the
/// header half open, the list settles fully expanded or fully collapsed.
/// A new drag cancels the snap, and reduced motion skips it.
class OrbitExpandableHeaderSnap extends StatefulWidget {
  const OrbitExpandableHeaderSnap({
    super.key,
    required this.controller,
    required this.collapseExtent,
    required this.child,
  });

  final ScrollController controller;

  /// Distance between expanded and collapsed, usually
  /// [OrbitHeaderMetrics.collapseExtent]. Zero or less disables snapping.
  final double collapseExtent;
  final Widget child;

  @override
  State<OrbitExpandableHeaderSnap> createState() =>
      _OrbitExpandableHeaderSnapState();
}

class _OrbitExpandableHeaderSnapState extends State<OrbitExpandableHeaderSnap> {
  static const _snapDuration = Duration(milliseconds: 220);

  var _snapping = false;
  var _userDragging = false;

  bool _onNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is UserScrollNotification) {
      _userDragging = notification.direction != ScrollDirection.idle;
      if (_userDragging) _snapping = false;
    } else if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userDragging = true;
      _snapping = false;
    } else if (notification is ScrollEndNotification) {
      _userDragging = false;
      _scheduleSnap();
    }
    return false;
  }

  void _scheduleSnap() {
    final extent = widget.collapseExtent;
    if (_snapping || extent <= 0) return;
    if (MediaQuery.of(context).disableAnimations) return;
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final offset = controller.offset;
    if (offset <= 0 || offset >= extent) return;
    final target = offset < extent / 2 ? 0.0 : extent;
    _snapping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_snapping || _userDragging) {
        _snapping = false;
        return;
      }
      if (!controller.hasClients) {
        _snapping = false;
        return;
      }
      final current = controller.offset;
      if (current <= 0 || current >= extent) {
        _snapping = false;
        return;
      }
      controller
          .animateTo(
            target,
            duration: _snapDuration,
            curve: OrbitMotion.emphasizedDecelerate,
          )
          .whenComplete(() => _snapping = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: widget.child,
    );
  }
}

/// Slides a floating bottom bar out of the way while hidden, such as the
/// selection bar during an active drag. Hidden bars ignore taps.
class OrbitScrollVisibility extends StatefulWidget {
  const OrbitScrollVisibility({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  State<OrbitScrollVisibility> createState() => _OrbitScrollVisibilityState();
}

class _OrbitScrollVisibilityState extends State<OrbitScrollVisibility>
    with SingleTickerProviderStateMixin {
  static const _showDuration = Duration(milliseconds: 220);
  static const _hideDuration = Duration(milliseconds: 180);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _showDuration,
    reverseDuration: _hideDuration,
    value: widget.visible ? 1 : 0,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: OrbitMotion.emphasizedDecelerate,
    reverseCurve: OrbitMotion.emphasizedAccelerate,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 1.2),
    end: Offset.zero,
  ).animate(_curve);

  @override
  void didUpdateWidget(OrbitScrollVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    if (MediaQuery.of(context).disableAnimations) {
      _controller.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !widget.visible,
      child: ExcludeSemantics(
        excluding: !widget.visible,
        child: SlideTransition(
          position: _slide,
          child: FadeTransition(opacity: _curve, child: widget.child),
        ),
      ),
    );
  }
}

/// Reports when the user starts and stops dragging a scrollable below it.
/// Pair with [OrbitScrollVisibility] to hold the selection bar back until
/// the drag ends.
class OrbitScrollActivityTracker extends StatelessWidget {
  const OrbitScrollActivityTracker({
    super.key,
    required this.onDraggingChanged,
    required this.child,
    this.predicate = defaultScrollNotificationPredicate,
  });

  final ValueChanged<bool> onDraggingChanged;
  final Widget child;
  final ScrollNotificationPredicate predicate;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (!predicate(notification)) return false;
        if (notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle) {
          onDraggingChanged(true);
        } else if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          onDraggingChanged(true);
        } else if (notification is ScrollEndNotification) {
          onDraggingChanged(false);
        }
        return false;
      },
      child: child,
    );
  }
}
