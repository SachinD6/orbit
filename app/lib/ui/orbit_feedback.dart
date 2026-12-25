import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'motion.dart';
import 'tokens.dart';

/// Semantic accent tone for the leading dot on [OrbitToast].
enum OrbitToastTone { neutral, success, error, warning }

/// One fixed floating toast for every screen. Removes any current toast first
/// so messages never stack or slide offscreen. Supports spring-feel entrance
/// animation, tinted stadium action chips, and effortless swipe-to-dismiss in
/// three directions (left, right, or down).
abstract final class OrbitToast {
  static const double bottomInset = 12;
  static const double barClearance = 76;
  static int _toastSeq = 0;

  static void show(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    double bottomOffset = 0,
    OrbitToastTone tone = OrbitToastTone.neutral,
  }) {
    showOn(
      ScaffoldMessenger.maybeOf(context),
      message,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      bottomOffset: bottomOffset,
      tone: tone,
    );
  }

  static void showOn(
    ScaffoldMessengerState? messenger,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    double bottomOffset = 0,
    OrbitToastTone tone = OrbitToastTone.neutral,
  }) {
    if (messenger == null || !messenger.mounted) return;
    final disableAnimations =
        MediaQuery.maybeOf(messenger.context)?.disableAnimations ?? false;
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.none,
        padding: EdgeInsets.zero,
        margin: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          bottomInset + bottomOffset,
        ),
        duration: duration ??
            (actionLabel == null
                ? const Duration(milliseconds: 2600)
                : const Duration(milliseconds: 4200)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        clipBehavior: Clip.none,
        content: _OrbitToastCard(
          key: ValueKey('orbit-toast-content-${++_toastSeq}'),
          message: message,
          actionLabel: actionLabel,
          onAction: onAction,
          tone: tone,
          onDismiss: () {
            if (messenger.mounted) {
              messenger.removeCurrentSnackBar();
            }
          },
        ),
      ),
      snackBarAnimationStyle: disableAnimations
          ? AnimationStyle.noAnimation
          : AnimationStyle(
              duration: Duration.zero,
              reverseDuration: const Duration(milliseconds: 180),
              reverseCurve: OrbitMotion.emphasizedAccelerate,
            ),
    );
  }
}

class _OrbitToastCard extends StatefulWidget {
  const _OrbitToastCard({
    super.key,
    required this.message,
    required this.onDismiss,
    required this.tone,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismiss;
  final OrbitToastTone tone;

  @override
  State<_OrbitToastCard> createState() => _OrbitToastCardState();
}

class _OrbitToastCardState extends State<_OrbitToastCard>
    with TickerProviderStateMixin {
  static const _enterDuration = Duration(milliseconds: 300);
  static const _dismissDuration = Duration(milliseconds: 190);
  static const _slideCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  static const _scaleCurve = Cubic(0.18, 1.15, 0.32, 1.0);

  late final AnimationController _enterController = AnimationController(
    vsync: this,
    duration: _enterDuration,
  );
  late final AnimationController _settleController =
      AnimationController.unbounded(
    vsync: this,
  );
  AnimationController? _dismissController;

  Offset _dragOffset = Offset.zero;
  Offset _springStart = Offset.zero;
  Offset _dismissStart = Offset.zero;
  Offset _dismissTarget = Offset.zero;
  bool _entered = false;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _settleController.addListener(_onSpringTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered) return;
    _entered = true;
    if (MediaQuery.of(context).disableAnimations) {
      _enterController.value = 1.0;
    } else {
      _enterController.forward(from: 0);
    }
  }

  void _onSpringTick() {
    if (!mounted || _dismissing) return;
    final t = _settleController.value;
    setState(() {
      _dragOffset = Offset.lerp(_springStart, Offset.zero, t) ?? Offset.zero;
    });
  }

  void _onPanStart(DragStartDetails _) {
    if (_dismissing) return;
    _settleController.stop();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_dismissing) return;
    final nextDx = _dragOffset.dx + details.delta.dx;
    final rawDy = _dragOffset.dy + details.delta.dy;
    // Allow smooth downward drag while giving gentle rubber-band resistance up.
    final nextDy = rawDy < 0 ? rawDy * 0.16 : rawDy;
    setState(() {
      _dragOffset = Offset(nextDx, nextDy);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (_dismissing) return;
    final v = details.velocity.pixelsPerSecond;
    final absDx = _dragOffset.dx.abs();
    final absVx = v.dx.abs();
    final horizontalDismiss = absDx > 56 || absVx > 360;
    final downDismiss = _dragOffset.dy > 30 || v.dy > 300;

    if (horizontalDismiss) {
      final sign = _dragOffset.dx != 0
          ? _dragOffset.dx.sign
          : (v.dx != 0 ? v.dx.sign : 1.0);
      final width = MediaQuery.sizeOf(context).width;
      _flingDismiss(Offset(sign * (width * 0.85), _dragOffset.dy + 12));
      return;
    }
    if (downDismiss) {
      _flingDismiss(Offset(_dragOffset.dx * 0.5, 96));
      return;
    }

    if (MediaQuery.of(context).disableAnimations) {
      setState(() => _dragOffset = Offset.zero);
      return;
    }
    _springStart = _dragOffset;
    _settleController.animateWith(
      SpringSimulation(OrbitMotion.springSnappy, 0.0, 1.0, 0.0),
    );
  }

  void _onPanCancel() {
    if (_dismissing) return;
    if (MediaQuery.of(context).disableAnimations) {
      setState(() => _dragOffset = Offset.zero);
      return;
    }
    _springStart = _dragOffset;
    _settleController.animateWith(
      SpringSimulation(OrbitMotion.springSnappy, 0.0, 1.0, 0.0),
    );
  }

  void _flingDismiss(Offset target) {
    if (_dismissing) return;
    _dismissing = true;
    _settleController.stop();
    HapticFeedback.lightImpact();
    if (MediaQuery.of(context).disableAnimations) {
      widget.onDismiss();
      return;
    }
    _dismissStart = _dragOffset;
    _dismissTarget = target;
    final controller = AnimationController(
      vsync: this,
      duration: _dismissDuration,
    );
    _dismissController = controller;
    controller.addListener(() {
      if (!mounted) return;
      final t = OrbitMotion.emphasizedAccelerate.transform(controller.value);
      setState(() {
        _dragOffset = Offset.lerp(_dismissStart, _dismissTarget, t) ?? target;
      });
    });
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onDismiss();
      }
    });
    controller.forward();
  }

  Color _dotColor() {
    return switch (widget.tone) {
      OrbitToastTone.neutral => OrbitColors.accent,
      OrbitToastTone.success => OrbitColors.success,
      OrbitToastTone.error => OrbitColors.danger,
      OrbitToastTone.warning => OrbitColors.warning,
    };
  }

  @override
  void dispose() {
    _enterController.dispose();
    _settleController.removeListener(_onSpringTick);
    _settleController.dispose();
    _dismissController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = OrbitColors.isDark;
    final surface = OrbitColors.toastPill;
    final border = OrbitColors.toastPillBorder;
    final shadowColor = isDark
        ? Colors.black.withOpacity(0.55)
        : const Color(0xFF101828).withOpacity(0.08);
    final hasAction = widget.actionLabel != null && widget.onAction != null;

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: AnimatedBuilder(
            animation: _enterController,
            builder: (context, child) {
              final raw = _enterController.value;
              final enterOpacity =
                  const Interval(0.0, 0.65, curve: Curves.easeOut)
                      .transform(raw);
              final enterSlide = (1.0 - _slideCurve.transform(raw)) * 26.0;
              final enterScale = 0.86 + 0.14 * _scaleCurve.transform(raw);

              final dragProgress = (_dragOffset.dx.abs() / 170.0 +
                      (_dragOffset.dy > 0 ? _dragOffset.dy / 88.0 : 0.0))
                  .clamp(0.0, 0.92);
              final dismissProgress = _dismissController?.value ?? 0.0;
              final opacity = (enterOpacity *
                      (1.0 - dragProgress * 0.85) *
                      (1.0 - dismissProgress))
                  .clamp(0.0, 1.0);
              final tilt = (_dragOffset.dx / 320.0).clamp(-0.07, 0.07);
              final scale = enterScale * (1.0 - dismissProgress * 0.06);

              return Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(_dragOffset.dx, _dragOffset.dy + enterSlide),
                  child: Transform.rotate(
                    angle: tilt,
                    child: Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                  ),
                ),
              );
            },
            child: GestureDetector(
              key: const ValueKey('orbit-toast'),
              behavior: HitTestBehavior.opaque,
              onPanStart: _onPanStart,
              onPanUpdate: _onPanUpdate,
              onPanEnd: _onPanEnd,
              onPanCancel: _onPanCancel,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  hasAction ? 8 : 13,
                  hasAction ? 8 : 18,
                  hasAction ? 8 : 13,
                ),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor,
                      blurRadius: isDark ? 28 : 18,
                      offset: Offset(0, isDark ? 10 : 5),
                    ),
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.35 : 0.03),
                      blurRadius: isDark ? 8 : 4,
                      offset: Offset(0, isDark ? 2 : 1),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _dotColor(),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Flexible(
                      child: Text(
                        widget.message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 14,
                          height: 1.32,
                          fontWeight: FontWeight.w500,
                          color: OrbitColors.textPrimary,
                        ),
                      ),
                    ),
                    if (hasAction) ...[
                      const SizedBox(width: 10),
                      Material(
                        color: OrbitColors.accent.withOpacity(
                          isDark ? 0.16 : 0.11,
                        ),
                        borderRadius: BorderRadius.circular(OrbitRadii.full),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.onAction?.call();
                            widget.onDismiss();
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 36),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Center(
                                widthFactor: 1.0,
                                child: Text(
                                  widget.actionLabel!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: OrbitColors.accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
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
