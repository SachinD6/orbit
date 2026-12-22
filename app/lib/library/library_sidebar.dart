import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../ui/components.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import 'library_view_store.dart';

/// Wide-layout side panel with quick access and recent folders.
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
    required this.onOpenTags,
  });

  final List<FolderPathEntry> recentFolders;
  final String? currentFolderId;
  final ValueChanged<String> onOpenFolder;
  final VoidCallback onOpenFavorites;
  final VoidCallback onOpenCategories;
  final VoidCallback onOpenHidden;
  final VoidCallback onOpenStorage;
  final VoidCallback onOpenTags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('library-sidebar'),
      width: 260,
      decoration: BoxDecoration(
        color: OrbitColors.surface,
        border: Border(
          right: BorderSide(color: OrbitColors.hairline.withOpacity(0.5)),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.three,
          OrbitSpacing.four,
          OrbitSpacing.three,
          OrbitSpacing.eight,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.two,
              0,
              OrbitSpacing.two,
              OrbitSpacing.two,
            ),
            child: Text(
              l10n.sidebarQuickAccess,
              style: theme.textTheme.labelSmall,
            ),
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-favorites'),
            glyph: OrbitGlyph.star,
            label: l10n.favoritesTitle,
            onTap: onOpenFavorites,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-categories'),
            glyph: OrbitGlyph.grid,
            label: l10n.sidebarCategories,
            onTap: onOpenCategories,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-hidden'),
            glyph: OrbitGlyph.visibilityOff,
            label: l10n.hiddenItemsTitle,
            onTap: onOpenHidden,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-storage'),
            glyph: OrbitGlyph.storage,
            label: l10n.storageTitle,
            onTap: onOpenStorage,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-tags'),
            glyph: OrbitGlyph.tag,
            label: l10n.ocrTagsLabel,
            onTap: onOpenTags,
          ),
          if (recentFolders.isNotEmpty) ...[
            _sectionLabel(context, l10n.sidebarRecentFolders),
            for (final folder in recentFolders)
              ListTile(
                key: ValueKey('sidebar-recent-${folder.id}'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.two,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(OrbitRadii.medium),
                ),
                leading: TypeTile(
                  name: folder.name,
                  folder: true,
                  size: 32,
                ),
                title: Text(
                  folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: folder.id == currentFolderId
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: folder.id == currentFolderId
                        ? OrbitColors.accent
                        : OrbitColors.textPrimary,
                  ),
                ),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onOpenFolder(folder.id);
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.two,
        OrbitSpacing.four,
        OrbitSpacing.two,
        OrbitSpacing.one,
      ),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }

  Widget _quickTile(
    BuildContext context, {
    required Key key,
    required OrbitGlyph glyph,
    required String label,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.two),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
      ),
      leading: OrbitIcon(glyph, size: 20, color: OrbitColors.textSecondary),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
    );
  }
}
