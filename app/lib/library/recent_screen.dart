import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../main.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/liquid_glass.dart';
import '../ui/tokens.dart';
import '../vault/thumbnail_cache.dart';
import '../viewer/viewer_screen.dart';

class RecentGroup {
  const RecentGroup(this.title, this.rows);

  final String title;
  final List<NodeRow> rows;
}

/// Splits newest-first files into Today, Yesterday and Earlier. Kept pure so
/// the grouping is testable without a widget.
List<RecentGroup> groupRecentFiles(List<NodeRow> rows, {DateTime? now}) {
  final today = DateTime.now();
  final base = now ?? today;
  final startOfToday = DateTime(base.year, base.month, base.day);
  final startOfYesterday = startOfToday.subtract(const Duration(days: 1));
  final groups = <String, List<NodeRow>>{
    'Today': [],
    'Yesterday': [],
    'Earlier': [],
  };
  for (final row in rows) {
    final time = DateTime.fromMillisecondsSinceEpoch(row.updatedPhysical);
    final day = DateTime(time.year, time.month, time.day);
    if (!day.isBefore(startOfToday)) {
      groups['Today']!.add(row);
    } else if (!day.isBefore(startOfYesterday)) {
      groups['Yesterday']!.add(row);
    } else {
      groups['Earlier']!.add(row);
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
                'Recent',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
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
    if (files.hasError) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.six),
            child: Text(
              'Could not load recent files.',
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
          child: Center(
            child: OrbitEmptyState(
              icon: Icons.schedule_outlined,
              title: 'No recent files',
              body: 'Every file you import lands here, newest first, '
                  'across all your folders.',
              primaryLabel: onBrowseLibrary == null ? null : 'Browse Library',
              onPrimary: onBrowseLibrary,
            ),
          ),
        ),
      ];
    }
    final groups = groupRecentFiles(rows);
    return [
      for (final group in groups) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four + OrbitSpacing.one,
              OrbitSpacing.four,
              OrbitSpacing.four,
              OrbitSpacing.two,
            ),
            child: Text(
              group.title,
              key: ValueKey('recent-group-${group.title}'),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: OrbitColors.textPrimary,
                  ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _row(
                context,
                group.rows[index],
                loadThumbnail,
              ),
              childCount: group.rows.length,
            ),
          ),
        ),
      ],
    ];
  }

  Widget _row(
    BuildContext context,
    NodeRow row,
    ThumbnailLoader loadThumbnail,
  ) {
    return Padding(
      key: ValueKey('recent-file-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.three,
        0,
        OrbitSpacing.three,
        OrbitSpacing.one,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) =>
                    ViewerScreen(nodeId: row.id, name: row.name),
              ),
            );
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: OrbitSpacing.two + 2,
              ),
              child: Row(
                children: [
                  if (isThumbnailImageName(row.name))
                    ThumbnailImage(
                      nodeId: row.id,
                      name: row.name,
                      size: 52,
                      loadThumbnail: loadThumbnail,
                    )
                  else
                    TypeTile(name: row.name, size: 52),
                  const SizedBox(width: OrbitSpacing.three + 2),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _timeLabel(row.updatedPhysical),
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 13.5,
                                  ),
                        ),
                      ],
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

  String _timeLabel(int millis) {
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    return sameDay ? formatClock(time) : relativeDate(millis);
  }
}
