import 'package:flutter/material.dart';

import 'format.dart';
import 'tokens.dart';

/// 40dp tinted tile used before file and folder names.
class TypeTile extends StatelessWidget {
  const TypeTile({
    super.key,
    required this.name,
    this.folder = false,
    this.size = 40,
  });

  final String name;
  final bool folder;
  final double size;

  @override
  Widget build(BuildContext context) {
    final visual = fileVisual(name, folder: folder);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: visual.tint.withOpacity(0.14),
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
        ),
        child: Icon(visual.icon, size: size * 0.5, color: visual.tint),
      ),
    );
  }
}

/// Grouped surface with one hairline border and no shadow.
class OrbitCard extends StatelessWidget {
  const OrbitCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        side: const BorderSide(color: OrbitColors.hairline),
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
        OrbitSpacing.four,
        OrbitSpacing.six,
        OrbitSpacing.four,
        OrbitSpacing.two,
      ),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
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
        OrbitSpacing.four,
        OrbitSpacing.six,
        OrbitSpacing.four,
        OrbitSpacing.two,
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
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: OrbitColors.accent.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: OrbitColors.accent),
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
