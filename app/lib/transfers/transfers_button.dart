import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../main.dart';
import '../ui/tokens.dart';

/// Top-bar entry to Transfers with a live count of unfinished jobs. Only
/// this small button rebuilds as jobs progress.
class TransfersButton extends ConsumerWidget {
  const TransfersButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Theme.of(context);
    final rows = ref.watch(transferJobsProvider).valueOrNull;
    final active = rows == null
        ? 0
        : rows
            .where((row) =>
                row.state == JobState.active.index ||
                row.state == JobState.queued.index ||
                row.state == JobState.paused.index ||
                row.state == JobState.failed.index)
            .length;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: OrbitColors.cardGradient,
        shape: BoxShape.circle,
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: IconButton(
        key: const ValueKey('open-transfers'),
        tooltip: 'Transfers',
        onPressed: () {
          HapticFeedback.selectionClick();
          ref.read(transfersOpenProvider.notifier).state = true;
        },
        icon: Badge(
          isLabelVisible: active > 0,
          backgroundColor: OrbitColors.accent,
          textColor: OrbitColors.onAccent,
          label: Text('$active'),
          child: const Icon(Icons.swap_vert_rounded),
        ),
      ),
    );
  }
}
