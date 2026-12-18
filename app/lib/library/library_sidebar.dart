import 'package:flutter/material.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'library_view_store.dart';

/// Wide-layout side panel with quick access, favorites and recent folders.
class LibrarySidebar extends StatelessWidget {
  const LibrarySidebar({
    super.key,
    required this.favorites,
    required this.recentFolders,
    required this.currentFolderId,
    required this.onOpenFolder,
    required this.onOpenNode,
    required this.onOpenFavorites,
    required this.onOpenCategories,
    required this.onOpenHidden,
    required this.onOpenStorage,
    required this.onOpenTags,
  });

  final List<NodeRow> favorites;
  final List<FolderPathEntry> recentFolders;
  final String? currentFolderId;
  final ValueChanged<String> onOpenFolder;
  final ValueChanged<NodeRow> onOpenNode;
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
      width: 288,
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(color: OrbitColors.hairline.withOpacity(0.7)),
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
              style: theme.textTheme.labelSmall?.copyWith(
                color: OrbitColors.textSecondary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-favorites'),
            icon: Icons.star_outline_rounded,
            label: l10n.favoritesTitle,
            onTap: onOpenFavorites,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-categories'),
            icon: Icons.category_outlined,
            label: l10n.sidebarCategories,
            onTap: onOpenCategories,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-hidden'),
            icon: Icons.visibility_off_outlined,
            label: l10n.hiddenItemsTitle,
            onTap: onOpenHidden,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-storage'),
            icon: Icons.storage_rounded,
            label: l10n.storageTitle,
            onTap: onOpenStorage,
          ),
          _quickTile(
            context,
            key: const ValueKey('sidebar-tags'),
            icon: Icons.sell_outlined,
            label: l10n.ocrTagsLabel,
            onTap: onOpenTags,
          ),
          if (favorites.isNotEmpty) ...[
            _sectionLabel(context, l10n.favoritesTitle),
            for (final row in favorites)
              ListTile(
                key: ValueKey('sidebar-favorite-${row.id}'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: TypeTile(
                  name: row.name,
                  folder: row.kind == NodeKind.folder.index,
                  size: 32,
                ),
                title: Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  row.kind == NodeKind.folder.index
                      ? l10n.commonFolder
                      : l10n.commonFile,
                ),
                onTap: () => onOpenNode(row),
              ),
          ],
          if (recentFolders.isNotEmpty) ...[
            _sectionLabel(context, l10n.sidebarRecentFolders),
            for (final folder in recentFolders)
              ListTile(
                key: ValueKey('sidebar-recent-${folder.id}'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: Icon(
                  folder.id == currentFolderId
                      ? Icons.folder_rounded
                      : Icons.folder_outlined,
                  color: OrbitColors.accent,
                  size: 21,
                ),
                title: Text(
                  folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => onOpenFolder(folder.id),
              ),
          ],
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        8,
        OrbitSpacing.four,
        8,
        OrbitSpacing.one,
      ),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: OrbitColors.textSecondary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
      ),
    );
  }

  Widget _quickTile(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(icon, size: 21, color: OrbitColors.textSecondary),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
      ),
      onTap: onTap,
    );
  }
}
