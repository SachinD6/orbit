import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../main.dart';
import '../transfers/transfers_button.dart';
import '../ui/components.dart';
import '../ui/format.dart';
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
              titleSpacing: OrbitSpacing.four,
              actions: const [
                TransfersButton(),
                SizedBox(width: OrbitSpacing.one),
              ],
              title: Text(
                'Recent',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.9,
                  color: OrbitColors.textPrimary,
                ),
              ),
            ),
            ..._body(context, files, loadThumbnail),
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
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 14,
                  decoration: BoxDecoration(
                    gradient: OrbitColors.accentGradient,
                    borderRadius: BorderRadius.circular(OrbitRadii.full),
                  ),
                ),
                const SizedBox(width: OrbitSpacing.two),
                Expanded(
                  child: Text(
                    group.title,
                    key: ValueKey('recent-group-${group.title}'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.1,
                          color: OrbitColors.textPrimary,
                        ),
                  ),
                ),
              ],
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
    final radius = BorderRadius.circular(OrbitRadii.large - 2);
    return Padding(
      key: ValueKey('recent-file-${row.id}'),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        0,
        OrbitSpacing.four,
        OrbitSpacing.two + 2,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: OrbitColors.cardGradient,
          borderRadius: radius,
          border: Border.all(color: OrbitColors.hairline),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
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
                  vertical: OrbitSpacing.three - 2,
                ),
                child: Row(
                  children: [
                    if (isThumbnailImageName(row.name))
                      ThumbnailImage(
                        nodeId: row.id,
                        name: row.name,
                        size: 48,
                        loadThumbnail: loadThumbnail,
                      )
                    else
                      TypeTile(name: row.name, size: 48),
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
                            style:
                                Theme.of(context).textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                    ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _timeLabel(row.updatedPhysical),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: OrbitSpacing.two),
                    Icon(
                      Icons.north_east_rounded,
                      size: 17,
                      color: OrbitColors.textSecondary.withOpacity(0.6),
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

  String _timeLabel(int millis) {
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    return sameDay ? formatClock(time) : relativeDate(millis);
  }
}
