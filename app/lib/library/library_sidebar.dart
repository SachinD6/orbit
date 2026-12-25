import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../ui/clean_surfaces.dart';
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
    required this.onImport,
    required this.onOpenSettings,
    required this.onOpenTags,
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('library-sidebar'),
      width: 268,
      decoration: BoxDecoration(
        color: OrbitColors.settingsBackground,
        border: Border(
          right: BorderSide(color: OrbitColors.settingsCardBorder),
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
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 18),
            child: Text(
              l10n.tabLibrary,
              style: cleanTitleStyle(context),
            ),
          ),
          CleanGroupCard(
            children: [
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-import'),
                glyph: OrbitGlyph.add,
                label: l10n.libraryImport,
                onTap: onImport,
              ),
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-favorites'),
                glyph: OrbitGlyph.star,
                label: l10n.favoritesTitle,
                onTap: onOpenFavorites,
              ),
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-categories'),
                glyph: OrbitGlyph.grid,
                label: l10n.sidebarCategories,
                onTap: onOpenCategories,
              ),
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-hidden'),
                glyph: OrbitGlyph.visibilityOff,
                label: l10n.hiddenItemsTitle,
                onTap: onOpenHidden,
              ),
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-storage'),
                glyph: OrbitGlyph.storage,
                label: l10n.storageTitle,
                onTap: onOpenStorage,
              ),
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-tags'),
                glyph: OrbitGlyph.tag,
                label: l10n.ocrTagsLabel,
                onTap: onOpenTags,
              ),
              _sidebarRow(
                context,
                key: const ValueKey('sidebar-settings'),
                glyph: OrbitGlyph.settings,
                label: l10n.tabSettings,
                onTap: onOpenSettings,
              ),
            ],
          ),
          if (recentFolders.isNotEmpty) ...[
            const SizedBox(height: OrbitSpacing.five),
            CleanSectionLabel(l10n.sidebarRecentFolders),
            CleanGroupCard(
              children: [
                for (final folder in recentFolders)
                  _sidebarRow(
                    context,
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
    );
  }

  Widget _sidebarRow(
    BuildContext context, {
    required Key key,
    required OrbitGlyph glyph,
    required String label,
    required VoidCallback onTap,
    bool selected = false,
  }) {
    final fg = selected ? OrbitColors.accent : OrbitColors.textPrimary;
    return InkWell(
      key: key,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: CleanMetrics.rowHorizontalPadding,
            vertical: 12,
          ),
          child: Row(
            children: [
              OrbitIcon(glyph, size: 20, color: fg),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 15,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
