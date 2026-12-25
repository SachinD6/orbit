import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'motion.dart';
import 'orbit_icons.dart';
import 'theme.dart';
import 'tokens.dart';

/// Shared "calm" surface language introduced by the Settings redesign
/// (0.31.3) and reused across Home, the library pages, the viewer sheets, and
/// menus so every screen reads as one product:
///
/// * a true-black (dark) or quiet canvas page with a centered 20sp title and a
///   circular 44dp back button ([CleanPageHeader]),
/// * grouped content inside 24dp focus-block cards with a hairline rim and
///   inset dividers ([CleanGroupCard]),
/// * quiet sentence-case section labels ([CleanSectionLabel]),
/// * single-line rows with a monochrome 21dp glyph, a 15.5sp title, optional
///   subtitle, value, trailing widget, and chevron ([CleanRow]).
///
/// Prefer these over bespoke cards, tinted icon tiles, and uppercase labels.
abstract final class CleanMetrics {
  static const double cardRadius = 24;
  static const double rowHorizontalPadding = 18;
  static const double rowVerticalPadding = 15;
  static const double rowMinHeight = 58;
  static const double glyphSize = 21;
  static const double headerHeight = 48;
  static const double maxContentWidth = 720;
}

/// Horizontal inset that centers content at [CleanMetrics.maxContentWidth].
double cleanContentInset(double maxWidth) =>
    maxWidth > CleanMetrics.maxContentWidth
        ? (maxWidth - CleanMetrics.maxContentWidth) / 2
        : 0.0;

/// Circular subtle button used for back and header actions.
class CleanCircleButton extends StatelessWidget {
  const CleanCircleButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.size = 44,
    this.iconSize = 20,
    this.filled = false,
  });

  final OrbitGlyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: OrbitColors.settingsSubtleButton,
      shape:
          CircleBorder(side: BorderSide(color: OrbitColors.settingsCardBorder)),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: tooltip,
        constraints: BoxConstraints.tightFor(width: size, height: size),
        padding: EdgeInsets.zero,
        onPressed: onPressed == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onPressed!();
              },
        icon: OrbitIcon(
          glyph,
          size: iconSize,
          filled: filled,
          color: OrbitColors.textPrimary,
        ),
      ),
    );
  }
}

/// Centered-title header with a circular back button and optional trailing
/// actions, matching the Settings sub-pages.
class CleanPageHeader extends StatelessWidget {
  const CleanPageHeader({
    super.key,
    required this.title,
    this.titleKey,
    this.backKey,
    this.onBack,
    this.showBack = true,
    this.actions = const [],
    this.padding,
  });

  final String title;
  final Key? titleKey;
  final Key? backKey;
  final VoidCallback? onBack;
  final bool showBack;
  final List<Widget> actions;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sidePad = 56.0 * (actions.length > 1 ? actions.length : 1);
    return Padding(
      padding: padding ??
          const EdgeInsets.fromLTRB(
              OrbitSpacing.page, 10, OrbitSpacing.page, 14),
      child: SizedBox(
        height: CleanMetrics.headerHeight,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (showBack)
              Align(
                alignment: Alignment.centerLeft,
                child: CleanCircleButton(
                  key: backKey,
                  glyph: OrbitGlyph.chevronLeft,
                  tooltip: l10n.actionBack,
                  onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                ),
              ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: sidePad),
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  key: titleKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: cleanTitleStyle(context),
                ),
              ),
            ),
            if (actions.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      actions[i],
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 20sp / w700 page title used by [CleanPageHeader].
TextStyle? cleanTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: OrbitColors.textPrimary,
        );

/// Full page scaffold: canvas background, [CleanPageHeader], and a centered
/// scrolling body. Use [body] for custom scroll views, or [children] for a
/// simple padded list.
class CleanPageScaffold extends StatelessWidget {
  const CleanPageScaffold({
    super.key,
    required this.title,
    this.titleKey,
    this.backKey,
    this.actions = const [],
    this.children,
    this.body,
    this.floatingActionButton,
    this.bottomBar,
    this.showBack = true,
  }) : assert(children != null || body != null);

  final String title;
  final Key? titleKey;
  final Key? backKey;
  final List<Widget> actions;
  final List<Widget>? children;
  final Widget? body;
  final Widget? floatingActionButton;
  final Widget? bottomBar;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: OrbitColors.settingsBackground,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: floatingActionButton,
        bottomNavigationBar: bottomBar,
        body: SafeArea(
          bottom: bottomBar == null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final inset = cleanContentInset(constraints.maxWidth);
              return Column(
                children: [
                  CleanPageHeader(
                    title: title,
                    titleKey: titleKey,
                    backKey: backKey,
                    actions: actions,
                    showBack: showBack,
                    padding: EdgeInsets.fromLTRB(
                      OrbitSpacing.page + inset,
                      10,
                      OrbitSpacing.page + inset,
                      14,
                    ),
                  ),
                  Expanded(
                    child: body ??
                        ListView(
                          padding: EdgeInsets.fromLTRB(
                            OrbitSpacing.page + inset,
                            4,
                            OrbitSpacing.page + inset,
                            36,
                          ),
                          children: children!,
                        ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Focus-block card grouping rows with inset hairline dividers.
class CleanGroupCard extends StatelessWidget {
  const CleanGroupCard({
    super.key,
    required this.children,
    this.padding,
    this.dividers = true,
    this.color,
    this.borderColor,
    this.dividerColor,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;
  final bool dividers;
  final Color? color;
  final Color? borderColor;
  final Color? dividerColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? OrbitColors.settingsCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(CleanMetrics.cardRadius),
        side: BorderSide(color: borderColor ?? OrbitColors.settingsCardBorder),
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0 && dividers) CleanDivider(color: dividerColor),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Inset hairline divider used between rows inside a [CleanGroupCard].
class CleanDivider extends StatelessWidget {
  const CleanDivider({
    super.key,
    this.indent = CleanMetrics.rowHorizontalPadding,
    this.color,
  });

  final double indent;
  final Color? color;

  @override
  Widget build(BuildContext context) => Divider(
        height: 1,
        thickness: 1,
        indent: indent,
        endIndent: CleanMetrics.rowHorizontalPadding,
        color: color ?? OrbitColors.settingsDivider,
      );
}

/// Quiet sentence-case section label placed above a [CleanGroupCard].
class CleanSectionLabel extends StatelessWidget {
  const CleanSectionLabel(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: OrbitColors.textSecondary,
          ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 4, 10),
      child: trailing == null
          ? text
          : Row(children: [Expanded(child: text), trailing!]),
    );
  }
}

/// Settings-style row: monochrome glyph, title, optional subtitle, value,
/// trailing widget, and chevron when tappable.
class CleanRow extends StatefulWidget {
  const CleanRow({
    super.key,
    required this.title,
    this.glyph,
    this.leading,
    this.subtitle,
    this.value,
    this.trailing,
    this.showChevron = true,
    this.busy = false,
    this.destructive = false,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final OrbitGlyph? glyph;
  final Widget? leading;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final bool showChevron;
  final bool busy;
  final bool destructive;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<CleanRow> createState() => _CleanRowState();
}

class _CleanRowState extends State<CleanRow> {
  var _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg =
        widget.destructive ? OrbitColors.danger : OrbitColors.textPrimary;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: CleanMetrics.rowMinHeight),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: CleanMetrics.rowHorizontalPadding,
          vertical: widget.subtitle == null
              ? CleanMetrics.rowVerticalPadding - 3
              : 12,
        ),
        child: Row(
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              const SizedBox(width: 14),
            ] else if (widget.glyph != null) ...[
              OrbitIcon(widget.glyph!, size: CleanMetrics.glyphSize, color: fg),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                      color: fg,
                    ),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      widget.subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: OrbitColors.textSecondary,
                        height: 1.38,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.busy)
              const Padding(
                padding: EdgeInsets.only(left: OrbitSpacing.two),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else ...[
              if (widget.value != null) ...[
                const SizedBox(width: OrbitSpacing.two),
                Text(
                  widget.value!,
                  style: orbitTabularStyle(
                    theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      color: OrbitColors.textSecondary,
                    ),
                  ),
                ),
              ],
              if (widget.trailing != null) ...[
                const SizedBox(width: OrbitSpacing.two),
                widget.trailing!,
              ],
              if (widget.onTap != null && widget.showChevron) ...[
                const SizedBox(width: 6),
                OrbitIcon(
                  OrbitGlyph.chevronRight,
                  size: 18,
                  color: OrbitColors.textSecondary.withOpacity(0.75),
                ),
              ],
            ],
          ],
        ),
      ),
    );
    if ((widget.onTap == null && widget.onLongPress == null) || widget.busy) {
      return content;
    }
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    return InkWell(
      onHighlightChanged: _setPressed,
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _pressed && !disableAnimations ? 0.985 : 1.0,
        duration: OrbitMotion.duration(context, OrbitMotion.fast),
        curve: OrbitMotion.emphasizedDecelerate,
        child: content,
      ),
    );
  }
}
