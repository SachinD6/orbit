import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/liquid_glass.dart';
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
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      blur: 14,
      tint: OrbitColors.glassTint,
      opacity: OrbitColors.isDark ? 0.68 : 0.72,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(OrbitColors.isDark ? 0.28 : 0.06),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
      child: IconButton(
        key: const ValueKey('open-transfers'),
        tooltip: context.l10n.transfersTitle,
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
