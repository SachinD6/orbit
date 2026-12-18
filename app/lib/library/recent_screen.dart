import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/liquid_glass.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../viewer/gallery_entry.dart';
import '../viewer/viewer_screen.dart';

class RecentGroup {
  const RecentGroup(this.title, this.rows);

  final String title;
  final List<NodeRow> rows;
}

/// Splits newest-first files into Today, Yesterday and Earlier. Kept pure so
/// the grouping is testable without a widget.
List<RecentGroup> groupRecentFiles(
  List<NodeRow> rows, {
  DateTime? now,
  AppLocalizations? l10n,
}) {
  final strings = l10n ?? fallbackLocalizations();
  final today = DateTime.now();
  final base = now ?? today;
  final startOfToday = DateTime(base.year, base.month, base.day);
  final startOfYesterday = startOfToday.subtract(const Duration(days: 1));
  final todayLabel = strings.categoryToday;
  final yesterdayLabel = strings.categoryYesterday;
  final earlierLabel = strings.recentEarlier;
  final groups = <String, List<NodeRow>>{
    todayLabel: [],
    yesterdayLabel: [],
    earlierLabel: [],
  };
  for (final row in rows) {
    final time = DateTime.fromMillisecondsSinceEpoch(row.updatedPhysical);
    final day = DateTime(time.year, time.month, time.day);
    if (!day.isBefore(startOfToday)) {
      groups[todayLabel]!.add(row);
    } else if (!day.isBefore(startOfYesterday)) {
      groups[yesterdayLabel]!.add(row);
    } else {
      groups[earlierLabel]!.add(row);
    }
  }
  return [
    for (final entry in groups.entries)
      if (entry.value.isNotEmpty) RecentGroup(entry.key, entry.value),
  ];
}

class RecentScreen extends ConsumerWidget {
  const RecentScreen({super.key, this.onBrowseLibrary});

  final VoidCallback? onBrowseLibrary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Theme.of(context);
    final l10n = context.l10n;
    final files = ref.watch(recentFilesProvider);
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: 64,
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              flexibleSpace: GlassSurface(
                borderRadius: BorderRadius.zero,
                blur: 16,
                tint: OrbitColors.glassTint,
                opacity: OrbitColors.isDark ? 0.80 : 0.82,
                border: Border(
                  bottom: BorderSide(
                    color: OrbitColors.hairline.withOpacity(0.7),
                  ),
                ),
                child: const SizedBox.expand(),
              ),
              titleSpacing: OrbitSpacing.four,
              actions: const [
                TransfersButton(),
                SizedBox(width: OrbitSpacing.four),
              ],
              title: Text(
                l10n.tabRecent,
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.7,
                      color: OrbitColors.textPrimary,
                    ),
              ),
            ),
            ..._body(context, files, loadThumbnail),
            const SliverToBoxAdapter(
              child: SizedBox(height: 96),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    AsyncValue<List<NodeRow>> files,
    ThumbnailLoader loadThumbnail,
  ) {
    final l10n = context.l10n;
    if (files.hasError) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.six),
            child: Text(
              l10n.recentLoadFailed,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
      ];
    }
    final rows = files.valueOrNull;
    if (rows == null) {
      return const [SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: OrbitEmptyState(
            icon: Icons.schedule_outlined,
            title: l10n.recentEmptyTitle,
            body: l10n.recentEmptyBody,
            primaryLabel:
                onBrowseLibrary == null ? null : l10n.recentBrowseLibrary,
            onPrimary: onBrowseLibrary,
          ),
        ),
      ];
    }
    final gallery = <GalleryEntry>[
      for (final row in rows)
        if (isThumbnailImageName(row.name))
          GalleryEntry(nodeId: row.id, name: row.name),
    ];
    final galleryIndex = <String, int>{
      for (var i = 0; i < gallery.length; i++) gallery[i].nodeId: i,
    };
    final groups = groupRecentFiles(rows, l10n: l10n);
    return [
      for (final group in groups)
        SliverToBoxAdapter(
          child: _group(
            context,
            group,
            loadThumbnail,
            gallery,
            galleryIndex,
          ),
        ),
    ];
  }

  Widget _group(
    BuildContext context,
    RecentGroup group,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final count = group.rows.length;
    return Padding(
      padding: const EdgeInsets.only(top: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four + OrbitSpacing.one,
              OrbitSpacing.four,
              OrbitSpacing.four + OrbitSpacing.one,
              OrbitSpacing.two,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    group.title,
                    key: ValueKey('recent-group-${group.title}'),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: OrbitColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  l10n.itemsCount(count),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  for (var i = 0; i < group.rows.length; i++) ...[
                    if (i > 0) const OrbitRowDivider(indent: 78),
                    _row(
                      context,
                      group.rows[i],
                      loadThumbnail,
                      gallery,
                      galleryIndex,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    ThumbnailLoader loadThumbnail,
    List<GalleryEntry> gallery,
    Map<String, int> galleryIndex,
  ) {
    final theme = Theme.of(context);
    final imageIndex = galleryIndex[row.id];
    final isImage = imageIndex != null;
    return InkWell(
      key: ValueKey('recent-file-${row.id}'),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(
          OrbitPageRoute<void>(
            builder: (context) => ViewerScreen(
              nodeId: row.id,
              name: row.name,
              gallery: isImage ? gallery : null,
              initialIndex: imageIndex ?? 0,
            ),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 74),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 11,
          ),
          child: Row(
            children: [
              if (isImage)
                ThumbnailImage(
                  nodeId: row.id,
                  name: row.name,
                  size: 52,
                  loadThumbnail: loadThumbnail,
                )
              else
                TypeTile(name: row.name, size: 52),
              const SizedBox(width: OrbitSpacing.three),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _timeLabel(row.updatedPhysical, context.l10n),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _timeLabel(int millis, AppLocalizations l10n) {
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    return sameDay ? formatClock(time) : relativeDate(millis, l10n: l10n);
  }
}
