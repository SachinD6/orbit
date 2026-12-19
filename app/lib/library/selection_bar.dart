import 'package:flutter/material.dart';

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
  const FileSelectionBar({super.key, required this.actions});

  final List<SelectionAction> actions;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('selection-bar'),
      color: OrbitColors.surfaceRaised,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: OrbitColors.hairline.withOpacity(0.7)),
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
              runSpacing: OrbitSpacing.one,
              children: [
                for (final action in actions) _ActionButton(action: action),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action});

  final SelectionAction action;

  @override
  Widget build(BuildContext context) {
    final color = action.danger ? OrbitColors.danger : OrbitColors.textPrimary;
    return Semantics(
      button: true,
      label: action.label,
      onTap: action.onTap,
      excludeSemantics: true,
      child: InkWell(
        key: action.key,
        borderRadius: BorderRadius.circular(12),
        onTap: action.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.two,
              vertical: OrbitSpacing.one,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(action.icon, size: 22, color: color),
                const SizedBox(height: 2),
                Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
