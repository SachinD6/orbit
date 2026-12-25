import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'motion.dart';
import 'tokens.dart';

/// One fixed floating toast for every screen. Removes any current toast first
/// so messages never stack or slide offscreen.
abstract final class OrbitToast {
  static const double bottomInset = 12;
  static const double barClearance = 76;

  static void show(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    double bottomOffset = 0,
  }) {
    showOn(
      ScaffoldMessenger.maybeOf(context),
      message,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      bottomOffset: bottomOffset,
    );
  }

  static void showOn(
    ScaffoldMessengerState? messenger,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    double bottomOffset = 0,
  }) {
    if (messenger == null || !messenger.mounted) return;
    final theme = Theme.of(messenger.context);
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        margin: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          bottomInset + bottomOffset,
        ),
        duration: duration ??
            (actionLabel == null
                ? const Duration(milliseconds: 2600)
                : const Duration(milliseconds: 4200)),
        backgroundColor: OrbitColors.settingsCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: OrbitColors.settingsCardBorder),
        ),
        content: Text(
          message,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 14.5,
            height: 1.3,
            fontWeight: FontWeight.w500,
            color: OrbitColors.textPrimary,
          ),
        ),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(
                label: actionLabel,
                textColor: OrbitColors.accent,
                onPressed: onAction,
              ),
      ),
    );
  }
}

/// Sleek confirmation used before destructive or irreversible actions.
/// Anchors to the bottom edge on compact phones for one-handed reach and stays
/// centered on wide screens.
abstract final class OrbitConfirmDialog {
  static Future<bool> show(
    BuildContext context, {
    Key? key,
    Key? confirmKey,
    Key? cancelKey,
    required String title,
    required String body,
    required String confirmLabel,
    String? cancelLabel,
    bool destructive = false,
  }) async {
    final l10n = context.l10n;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final dangerForeground = Theme.of(context).colorScheme.onError;

    AlertDialog buildDialog(
      BuildContext dialogContext, {
      EdgeInsets? insetPadding,
      AlignmentGeometry? alignment,
    }) {
      return AlertDialog(
        key: key,
        alignment: alignment,
        insetPadding: insetPadding,
        backgroundColor: OrbitColors.settingsCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: OrbitColors.settingsCardBorder),
        ),
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(body),
        ),
        actions: [
          TextButton(
            key: cancelKey,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelLabel ?? l10n.actionCancel),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: OrbitColors.danger,
                    foregroundColor: dangerForeground,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    }

    final bool? result;
    if (compact) {
      result = await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: true,
        barrierLabel:
            MaterialLocalizations.of(context).modalBarrierDismissLabel,
        barrierColor: Colors.black54,
        transitionDuration: OrbitMotion.duration(context, OrbitMotion.medium),
        pageBuilder: (dialogContext, _, __) => SafeArea(
          top: false,
          child: buildDialog(
            dialogContext,
            alignment: Alignment.bottomCenter,
            insetPadding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          ),
        ),
        transitionBuilder: (dialogContext, animation, _, child) {
          if (MediaQuery.of(dialogContext).disableAnimations) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: OrbitMotion.emphasizedDecelerate,
            reverseCurve: OrbitMotion.emphasizedAccelerate,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.14),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      );
    } else {
      result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: buildDialog(dialogContext),
          ),
        ),
      );
    }
    return result ?? false;
  }
}

/// Button with an inline spinner and disabled state while an async action runs.
class OrbitBusyButton extends StatelessWidget {
  const OrbitBusyButton({
    super.key,
    required this.busy,
    required this.onPressed,
    required this.child,
    this.outlined = false,
    this.expanded = false,
    this.style,
  });

  final bool busy;
  final VoidCallback? onPressed;
  final Widget child;
  final bool outlined;
  final bool expanded;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final foreground = outlined ? OrbitColors.accent : OrbitColors.onAccent;
    final content = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: foreground,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(child: child),
      ],
    );
    if (outlined) {
      return OutlinedButton(
        onPressed: busy ? null : onPressed,
        style: style,
        child: content,
      );
    }
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: style,
      child: content,
    );
  }
}

/// Small inline spinner with an optional label for card and section loading.
class OrbitLoadingBlock extends StatelessWidget {
  const OrbitLoadingBlock({
    super.key,
    this.label,
    this.padding = const EdgeInsets.symmetric(
      horizontal: OrbitSpacing.four,
      vertical: OrbitSpacing.five,
    ),
  });

  final String? label;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final text = label;
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          if (text != null) ...[
            const SizedBox(width: OrbitSpacing.three),
            Flexible(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Calm static placeholder used while the first page loads.
class OrbitSkeleton extends StatelessWidget {
  const OrbitSkeleton({
    super.key,
    this.width,
    this.height = 14,
    this.radius = OrbitRadii.small,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: OrbitColors.surface,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Fades cleanly between loading, empty, error, and content views without shaders.
class OrbitContentSwitcher extends StatelessWidget {
  const OrbitContentSwitcher({
    super.key,
    required this.child,
    this.duration = OrbitMotion.medium,
  });

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return AnimatedSwitcher(
      // Reduced motion keeps a short crossfade. No scale, no slide.
      duration: reduceMotion
          ? const Duration(milliseconds: 120)
          : OrbitMotion.duration(context, duration),
      switchInCurve: OrbitMotion.emphasizedDecelerate,
      switchOutCurve: OrbitMotion.emphasizedAccelerate,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: Tween<double>(begin: reduceMotion ? 1 : 0.98, end: 1)
            .animate(animation),
        child: FadeTransition(opacity: animation, child: child),
      ),
      // The outgoing view is leaving. It must not stay tappable or visible
      // to semantics while it fades under the incoming one.
      layoutBuilder: (currentChild, previousChildren) => Stack(
        children: [
          for (final previousChild in previousChildren)
            IgnorePointer(
              child: ExcludeSemantics(child: previousChild),
            ),
          if (currentChild != null) currentChild,
        ],
      ),
      child: child,
    );
  }
}

/// Fades a sliver group in once when a CustomScrollView leaves its loading state.
/// [delay] staggers sibling groups on first mount so a list of date groups
/// cascades in instead of popping on together.
class OrbitSliverReveal extends StatefulWidget {
  const OrbitSliverReveal({
    super.key,
    required this.sliver,
    this.duration = OrbitMotion.medium,
    this.delay = Duration.zero,
  });

  final Widget sliver;
  final Duration duration;
  final Duration delay;

  @override
  State<OrbitSliverReveal> createState() => _OrbitSliverRevealState();
}

class _OrbitSliverRevealState extends State<OrbitSliverReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _opacity = CurvedAnimation(
    parent: _controller,
    curve: OrbitMotion.emphasizedDecelerate,
  );
  var _started = false;
  Timer? _delayTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion wins even mid-reveal, not only before the first frame.
    if (MediaQuery.of(context).disableAnimations) {
      _started = true;
      _delayTimer?.cancel();
      _controller.value = 1;
      return;
    }
    if (_started) return;
    _started = true;
    final resolved = OrbitMotion.duration(context, widget.duration);
    if (resolved == Duration.zero) {
      _controller.value = 1;
      return;
    }
    _controller.duration = resolved;
    if (widget.delay == Duration.zero) {
      _controller.forward(from: 0);
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SliverFadeTransition(
      opacity: _opacity,
      sliver: widget.sliver,
    );
  }
}
