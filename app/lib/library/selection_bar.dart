import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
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
/// Floating pill with the three primary actions, the rest behind More.
class FileSelectionBar extends StatelessWidget {
  const FileSelectionBar({
    super.key,
    required this.actions,
    this.busyKey,
  });

  final List<SelectionAction> actions;
  final Key? busyKey;

  static bool _isPrimary(SelectionAction action) {
    final key = action.key;
    if (key is! ValueKey) return false;
    final value = key.value.toString();
    return value.endsWith('-move') ||
        value.endsWith('-share') ||
        value.endsWith('-delete');
  }

  static int _primaryRank(SelectionAction action) {
    final value = (action.key as ValueKey).value.toString();
    if (value.endsWith('-move')) return 0;
    if (value.endsWith('-share')) return 1;
    return 2;
  }

  void _openOverflow(BuildContext context, List<SelectionAction> overflow) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: OrbitColors.settingsBackground,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(OrbitRadii.xl)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: OrbitColors.settingsDivider,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final action in overflow)
                    InkWell(
                      key: action.key,
                      borderRadius: BorderRadius.circular(OrbitRadii.medium),
                      onTap: busyKey != null
                          ? null
                          : () {
                              Navigator.of(sheetContext).pop();
                              if (action.danger) {
                                HapticFeedback.mediumImpact();
                              } else {
                                HapticFeedback.selectionClick();
                              }
                              action.onTap();
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            if (action.key == busyKey)
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: action.danger
                                      ? OrbitColors.danger
                                      : OrbitColors.textPrimary,
                                ),
                              )
                            else if (action.glyph != null)
                              OrbitIcon(
                                action.glyph!,
                                size: 22,
                                color: action.danger
                                    ? OrbitColors.danger
                                    : OrbitColors.textPrimary,
                                filled: action.filledGlyph,
                              )
                            else
                              Icon(
                                action.icon,
                                size: 22,
                                color: action.danger
                                    ? OrbitColors.danger
                                    : OrbitColors.textPrimary,
                              ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text(
                                action.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .bodyLarge
                                    ?.copyWith(
                                      color: action.danger
                                          ? OrbitColors.danger
                                          : OrbitColors.textPrimary,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = actions.where(_isPrimary).toList()
      ..sort((a, b) => _primaryRank(a).compareTo(_primaryRank(b)));
    final overflow = [
      for (final action in actions)
        if (!_isPrimary(action)) action,
    ];
    final l10n = context.l10n;
    return Material(
      key: const ValueKey('selection-bar'),
      type: MaterialType.transparency,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Container(
              decoration: BoxDecoration(
                color: OrbitColors.settingsCard,
                borderRadius: BorderRadius.circular(OrbitRadii.full),
                border: Border.all(color: OrbitColors.settingsCardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(
                      OrbitColors.isDark ? 0.45 : 0.08,
                    ),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final action in primary)
                    Flexible(
                      child: _ActionButton(
                        action: action,
                        busy: action.key == busyKey,
                        enabled: busyKey == null,
                      ),
                    ),
                  if (overflow.isNotEmpty)
                    Flexible(
                      child: _ActionButton(
                        action: SelectionAction(
                          key: const ValueKey('selection-more'),
                          icon: Icons.more_horiz,
                          glyph: OrbitGlyph.more,
                          label: l10n.viewerMoreTooltip,
                          onTap: () => _openOverflow(context, overflow),
                        ),
                        busy: false,
                        enabled: true,
                      ),
                    ),
                ],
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
