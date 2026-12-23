import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A translucent glass surface with a backdrop blur and a bright top-left rim.
///
/// The blur is clamped to a sigma of 18. When high contrast is enabled the
/// surface becomes opaque with a strong contrasting border and no blur.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blur = 18,
    this.tint,
    this.opacity,
    this.padding,
    this.border,
    this.boxShadow,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// Backdrop blur sigma. Values above 18 are clamped to 18.
  final double blur;
  final Color? tint;
  final double? opacity;
  final EdgeInsetsGeometry? padding;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final themeDark = Theme.of(context).brightness == Brightness.dark;
    final darkGlass = tint != null ? tint!.computeLuminance() < 0.5 : themeDark;
    final effectiveBlur = blur.clamp(0.0, 18.0).toDouble();
    final useBlur = effectiveBlur > 0 && !highContrast;

    Widget content = Stack(
      children: [
        if (!highContrast)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withOpacity(darkGlass ? 0.09 : 0.32),
                      Colors.white.withOpacity(0),
                    ],
                    stops: const [0.0, 0.45],
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: padding ?? EdgeInsets.zero,
          child: child,
        ),
        if (!highContrast && border == null)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  border: Border.all(
                    color: Colors.white.withOpacity(darkGlass ? 0.10 : 0.55),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (useBlur) {
      content = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: effectiveBlur, sigmaY: effectiveBlur),
        child: content,
      );
    }

    return Container(
      decoration: _decoration(
        highContrast: highContrast,
        themeDark: themeDark,
        darkGlass: darkGlass,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior,
        child: content,
      ),
    );
  }

  BoxDecoration _decoration({
    required bool highContrast,
    required bool themeDark,
    required bool darkGlass,
  }) {
    if (highContrast) {
      final fill =
          (tint ?? (themeDark ? Colors.black : Colors.white)).withOpacity(1);
      final contrast =
          fill.computeLuminance() < 0.5 ? Colors.white : Colors.black;
      return BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: border ?? Border.all(color: contrast, width: 2),
        boxShadow: boxShadow,
      );
    }

    final base = tint ?? (darkGlass ? const Color(0xFF141414) : Colors.white);
    final fillOpacity = opacity != null
        ? opacity!.clamp(0.0, 1.0).toDouble()
        : tint != null
            ? tint!.opacity
            : (themeDark ? 0.55 : 0.45);
    final rim = (darkGlass ? Colors.white : Colors.black)
        .withOpacity(darkGlass ? 0.18 : 0.08);
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(base, Colors.white, darkGlass ? 0.14 : 0.30)!
              .withOpacity(fillOpacity),
          base.withOpacity(fillOpacity),
          Color.lerp(
            base,
            darkGlass ? Colors.black : const Color(0xFFE5E5E5),
            0.18,
          )!
              .withOpacity(fillOpacity),
        ],
      ),
      borderRadius: borderRadius,
      border: border ?? Border.all(color: rim),
      boxShadow: boxShadow,
    );
  }
}

/// A compact glass pill for floating controls and navigation destinations.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.selected = false,
    this.onTap,
    this.semanticsLabel,
    this.padding,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.tint,
  });

  final Widget child;
  final bool selected;
  final VoidCallback? onTap;

  /// Replaces the child semantics when set. Leave null to keep child semantics.
  final String? semanticsLabel;
  final EdgeInsetsGeometry? padding;
  final BorderRadius borderRadius;

  /// Optional fill tint. When selected, the default tint is the neutral
  /// on-surface color so callers can inject a brand accent instead.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final scheme = Theme.of(context).colorScheme;
    final Color? effectiveTint;
    final double? effectiveOpacity;
    if (tint != null) {
      effectiveTint = tint;
      effectiveOpacity = selected ? 0.28 : null;
    } else if (selected) {
      effectiveTint = scheme.onSurface;
      effectiveOpacity = 0.18;
    } else {
      effectiveTint = null;
      effectiveOpacity = null;
    }

    Widget inner = Padding(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: child,
    );
    if (semanticsLabel != null) {
      inner = ExcludeSemantics(child: inner);
    }
    if (onTap != null) {
      inner = ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(child: inner),
      );
    }

    Widget pill = GlassSurface(
      borderRadius: borderRadius,
      blur: 16,
      tint: effectiveTint,
      opacity: effectiveOpacity,
      child: inner,
    );
    final handleTap = onTap == null
        ? null
        : () {
            HapticFeedback.selectionClick();
            onTap!();
          };
    pill = _PressScale(
      enabled: onTap != null,
      reduceMotion: reduceMotion,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: handleTap,
        child: pill,
      ),
    );
    return Semantics(
      button: onTap != null,
      enabled: onTap != null ? true : null,
      selected: selected,
      label: semanticsLabel,
      onTap: handleTap,
      child: pill,
    );
  }
}

/// A circular glass icon button with a minimum 48dp hit target.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.semanticLabel,
    this.size = 24,
    this.foregroundColor,
    this.backgroundColor,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final String? semanticLabel;

  /// Icon glyph size. The button is at least 48dp across.
  final double size;
  final Color? foregroundColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final scheme = Theme.of(context).colorScheme;
    final foreground =
        foregroundColor ?? IconTheme.of(context).color ?? scheme.onSurface;
    final label = semanticLabel ?? tooltip;
    final diameter = (size + 16).clamp(48.0, 100000.0).toDouble();
    final handleTap = onPressed == null
        ? null
        : () {
            HapticFeedback.selectionClick();
            onPressed!();
          };

    final button = _PressScale(
      enabled: onPressed != null,
      reduceMotion: reduceMotion,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: handleTap,
        child: SizedBox.square(
          dimension: diameter,
          child: GlassSurface(
            borderRadius: const BorderRadius.all(Radius.circular(999)),
            blur: 16,
            tint: backgroundColor,
            child: Center(
              child: Icon(icon, size: size, color: foreground),
            ),
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label != null && label.isNotEmpty ? label : null,
      tooltip: tooltip,
      onTap: handleTap,
      child: Tooltip(message: tooltip ?? '', child: button),
    );
  }
}

class _PressScale extends StatefulWidget {
  const _PressScale({
    required this.enabled,
    required this.reduceMotion,
    required this.child,
  });

  final bool enabled;
  final bool reduceMotion;
  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.reduceMotion) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
