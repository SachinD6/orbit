import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../ui/clean_surfaces.dart';
import '../ui/motion.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'library_view_store.dart';

/// Shared brand lockup used at the top of the wide sidebar and mobile drawer.
class LibraryNavHeader extends StatelessWidget {
  const LibraryNavHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 0, 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: OrbitColors.accentSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: OrbitColors.accent.withOpacity(0.28),
              ),
            ),
            alignment: Alignment.center,
            child: OrbitIcon(
              OrbitGlyph.lock,
              size: 19,
              color: OrbitColors.accent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: OrbitColors.textPrimary,
                    height: 1.15,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: orbitTabularStyle(
                      theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: OrbitColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onClose != null) ...[
            const SizedBox(width: 6),
            CleanCircleButton(
              glyph: OrbitGlyph.close,
              tooltip: context.l10n.actionCancel,
              size: 36,
              iconSize: 17,
              onPressed: onClose,
            ),
          ],
        ],
      ),
    );
  }
}

/// Primary or tonal quick-action tile used in the sidebar/drawer top row.
class LibraryNavActionTile extends StatefulWidget {
  const LibraryNavActionTile({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final OrbitGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  State<LibraryNavActionTile> createState() => _LibraryNavActionTileState();
}

class _LibraryNavActionTileState extends State<LibraryNavActionTile> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bg =
        widget.primary ? OrbitColors.settingsCta : OrbitColors.settingsCard;
    final fg = widget.primary
        ? OrbitColors.settingsCtaForeground
        : OrbitColors.textPrimary;
    final border =
        widget.primary ? Colors.transparent : OrbitColors.settingsCardBorder;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    return Material(
      color: bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        onHighlightChanged: (v) {
          if (_pressed != v) setState(() => _pressed = v);
        },
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed && !disableAnimations ? 0.96 : 1.0,
          duration: OrbitMotion.duration(context, OrbitMotion.fast),
          curve: OrbitMotion.emphasizedDecelerate,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OrbitIcon(widget.glyph, size: 18, color: fg),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: fg,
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
}

/// Quiet section heading aligned with the card edges inside the sidebar/drawer.
class LibraryNavSectionLabel extends StatelessWidget {
  const LibraryNavSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: OrbitColors.textSecondary,
            ),
      ),
    );
  }
}

/// Grouped navigation row with a tonal rounded icon badge and subtle chevron.
class LibraryNavRow extends StatefulWidget {
  const LibraryNavRow({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.trailingText,
    this.selected = false,
    this.showChevron = false,
  });

  final OrbitGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final String? trailingText;
  final bool selected;
  final bool showChevron;

  @override
  State<LibraryNavRow> createState() => _LibraryNavRowState();
}

class _LibraryNavRowState extends State<LibraryNavRow> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.selected ? OrbitColors.accent : OrbitColors.textPrimary;
    final badgeBg = widget.selected
        ? OrbitColors.accent.withOpacity(OrbitColors.isDark ? 0.16 : 0.11)
        : OrbitColors.settingsSubtleButton;
    final badgeBorder = widget.selected
        ? OrbitColors.accent.withOpacity(0.28)
        : OrbitColors.settingsCardBorder;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    return Material(
      color: widget.selected
          ? OrbitColors.accent.withOpacity(OrbitColors.isDark ? 0.08 : 0.06)
          : Colors.transparent,
      child: InkWell(
        onHighlightChanged: (v) {
          if (_pressed != v) setState(() => _pressed = v);
        },
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed && !disableAnimations ? 0.98 : 1.0,
          duration: OrbitMotion.duration(context, OrbitMotion.fast),
          curve: OrbitMotion.emphasizedDecelerate,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: badgeBorder),
                    ),
                    alignment: Alignment.center,
                    child: OrbitIcon(widget.glyph, size: 17, color: fg),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 14.5,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: fg,
                          ),
                    ),
                  ),
                  if (widget.trailingText != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      widget.trailingText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: orbitTabularStyle(
                        Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              color: OrbitColors.textSecondary,
                            ),
                      ),
                    ),
                  ],
                  if (widget.showChevron) ...[
                    const SizedBox(width: 4),
                    OrbitIcon(
                      OrbitGlyph.chevronRight,
                      size: 16,
                      color: OrbitColors.textSecondary.withOpacity(0.65),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pinned bottom footer holding the Settings entry inside a matching card.
class LibraryNavFooter extends StatelessWidget {
  const LibraryNavFooter({
    super.key,
    required this.settingsKey,
    required this.onOpenSettings,
  });

  final Key settingsKey;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      decoration: BoxDecoration(
        color: OrbitColors.settingsBackground,
        border: Border(
          top: BorderSide(color: OrbitColors.settingsDivider),
        ),
      ),
      child: CleanGroupCard(
        children: [
          LibraryNavRow(
            key: settingsKey,
            glyph: OrbitGlyph.settings,
            label: l10n.tabSettings,
            showChevron: true,
            onTap: onOpenSettings,
          ),
        ],
      ),
    );
  }
}

/// Wide-layout side panel with branded header, quick Import button, grouped
/// sections, recent folders, and pinned Settings footer.
class LibrarySidebar extends StatelessWidget {
  const LibrarySidebar({
    super.key,
    required this.recentFolders,
    required this.currentFolderId,
    required this.onOpenFolder,
    required this.onOpenFavorites,
    required this.onOpenCategories,
    required this.onOpenHidden,
    required this.onOpenStorage,
    required this.onImport,
    required this.onOpenSettings,
    required this.onOpenTags,
    this.storageSummary,
  });

  final List<FolderPathEntry> recentFolders;
  final String? currentFolderId;
  final ValueChanged<String> onOpenFolder;
  final VoidCallback onOpenFavorites;
  final VoidCallback onOpenCategories;
  final VoidCallback onOpenHidden;
  final VoidCallback onOpenStorage;
  final VoidCallback onImport;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenTags;
  final String? storageSummary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('library-sidebar'),
      width: 276,
      decoration: BoxDecoration(
        color: OrbitColors.settingsBackground,
        border: Border(
          right: BorderSide(color: OrbitColors.settingsCardBorder),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
              children: [
                LibraryNavHeader(
                  title: l10n.tabLibrary,
                  subtitle: storageSummary,
                ),
                LibraryNavActionTile(
                  key: const ValueKey('sidebar-import'),
                  glyph: OrbitGlyph.add,
                  label: l10n.libraryImport,
                  primary: true,
                  onTap: onImport,
                ),
                LibraryNavSectionLabel(l10n.homeCollectionsTitle),
                CleanGroupCard(
                  children: [
                    LibraryNavRow(
                      key: const ValueKey('sidebar-categories'),
                      glyph: OrbitGlyph.grid,
                      label: l10n.sidebarCategories,
                      selected: currentFolderId == null,
                      onTap: onOpenCategories,
                    ),
                    LibraryNavRow(
                      key: const ValueKey('sidebar-favorites'),
                      glyph: OrbitGlyph.star,
                      label: l10n.favoritesTitle,
                      onTap: onOpenFavorites,
                    ),
                    LibraryNavRow(
                      key: const ValueKey('sidebar-hidden'),
                      glyph: OrbitGlyph.visibilityOff,
                      label: l10n.hiddenItemsTitle,
                      onTap: onOpenHidden,
                    ),
                    LibraryNavRow(
                      key: const ValueKey('sidebar-tags'),
                      glyph: OrbitGlyph.tag,
                      label: l10n.ocrTagsLabel,
                      onTap: onOpenTags,
                    ),
                  ],
                ),
                LibraryNavSectionLabel(l10n.utilitiesTitle),
                CleanGroupCard(
                  children: [
                    LibraryNavRow(
                      key: const ValueKey('sidebar-storage'),
                      glyph: OrbitGlyph.storage,
                      label: l10n.storageTitle,
                      trailingText: storageSummary,
                      onTap: onOpenStorage,
                    ),
                  ],
                ),
                if (recentFolders.isNotEmpty) ...[
                  LibraryNavSectionLabel(l10n.sidebarRecentFolders),
                  CleanGroupCard(
                    children: [
                      for (final folder in recentFolders)
                        LibraryNavRow(
                          key: ValueKey('sidebar-recent-${folder.id}'),
                          glyph: OrbitGlyph.folder,
                          label: folder.name,
                          selected: folder.id == currentFolderId,
                          onTap: () => onOpenFolder(folder.id),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          LibraryNavFooter(
            settingsKey: const ValueKey('sidebar-settings'),
            onOpenSettings: onOpenSettings,
          ),
        ],
      ),
    );
  }
}
