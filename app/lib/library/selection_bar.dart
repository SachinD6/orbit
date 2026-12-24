import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/motion.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';

class SelectionAction {
  const SelectionAction({
    required this.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.glyph,
    this.filledGlyph = false,
  });

  final Key key;
  final IconData icon;
  final OrbitGlyph? glyph;
  final bool filledGlyph;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// Bottom contextual action dock shared by Library and Category selection mode.
/// Rendered as a calm Settings-style focus card over the OLED canvas.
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
    final radius = BorderRadius.circular(24);
    return Material(
      key: const ValueKey('selection-bar'),
      type: MaterialType.transparency,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          OrbitSpacing.three,
          0,
          OrbitSpacing.three,
          OrbitSpacing.three,
        ),
        child: Align(
          alignment: Alignment.center,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(
                      OrbitColors.isDark ? 0.48 : 0.12,
                    ),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Material(
                color: OrbitColors.settingsCard,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: radius,
                  side: BorderSide(color: OrbitColors.settingsCardBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(OrbitSpacing.one + 2),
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
    final radius = BorderRadius.circular(OrbitRadii.medium);
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
        );
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      onTap: enabled ? _handleTap : null,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _pressed && enabled ? 0.96 : 1.0,
        duration: OrbitMotion.duration(context, OrbitMotion.fast),
        curve: OrbitMotion.emphasizedDecelerate,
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
                maxWidth: 132,
                minHeight: 54,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.two,
                  vertical: OrbitSpacing.one + 2,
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
                    else if (action.glyph != null)
                      OrbitIcon(
                        action.glyph!,
                        size: 20,
                        color: color,
                        filled: action.filledGlyph,
                      )
                    else
                      Icon(action.icon, size: 20, color: color),
                    const SizedBox(height: 4),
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
