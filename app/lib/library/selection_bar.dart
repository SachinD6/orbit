import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/tokens.dart';

class SelectionAction {
  const SelectionAction({
    required this.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final Key key;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// Bottom contextual action bar shared by Library and Category selection mode.
class FileSelectionBar extends StatelessWidget {
  const FileSelectionBar({
    super.key,
    required this.actions,
    this.busyKey,
  });

  final List<SelectionAction> actions;
  final Key? busyKey;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('selection-bar'),
      color: OrbitColors.surfaceRaised,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: OrbitColors.hairline.withOpacity(0.5)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.two,
              vertical: OrbitSpacing.one,
            ),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: OrbitSpacing.one,
              runSpacing: OrbitSpacing.one,
              children: [
                for (final action in actions)
                  _ActionButton(
                    action: action,
                    busy: action.key == busyKey,
                    enabled: busyKey == null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatefulWidget {
  const _ActionButton({
    required this.action,
    required this.busy,
    required this.enabled,
  });

  final SelectionAction action;
  final bool busy;
  final bool enabled;

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  var _pressed = false;

  void _handleTap() {
    if (!widget.enabled || widget.busy) return;
    if (widget.action.danger) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    widget.action.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final color = action.danger ? OrbitColors.danger : OrbitColors.textPrimary;
    final enabled = widget.enabled && !widget.busy;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final radius = BorderRadius.circular(OrbitRadii.medium);
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        );
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      onTap: enabled ? _handleTap : null,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _pressed && enabled ? 0.94 : 1.0,
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: action.key,
            borderRadius: radius,
            onTap: enabled ? _handleTap : null,
            onHighlightChanged: (value) {
              if (_pressed == value) return;
              setState(() => _pressed = value);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: 64,
                maxWidth: 104,
                minHeight: 52,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.two,
                  vertical: OrbitSpacing.one,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.busy)
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: color,
                        ),
                      )
                    else
                      Icon(action.icon, size: 22, color: color),
                    const SizedBox(height: 2),
                    Text(
                      action.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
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
}
