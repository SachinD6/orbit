import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';

/// Top-bar entry to Transfers with a live count of unfinished jobs. Only
/// this small button rebuilds as jobs progress.
class TransfersButton extends ConsumerWidget {
  const TransfersButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Theme.of(context);
    final l10n = context.l10n;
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
    return Semantics(
      label: l10n.transfersTitle,
      button: true,
      child: Material(
        color: OrbitColors.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          key: const ValueKey('open-transfers'),
          tooltip: l10n.transfersTitle,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          padding: EdgeInsets.zero,
          onPressed: () {
            HapticFeedback.selectionClick();
            ref.read(transfersOpenProvider.notifier).state = true;
          },
          icon: Badge(
            isLabelVisible: active > 0,
            backgroundColor: OrbitColors.accent,
            textColor: OrbitColors.onAccent,
            label: Text(active > 99 ? '99+' : '$active'),
            child: const OrbitIcon(OrbitGlyph.swapVert, size: 21),
          ),
        ),
      ),
    );
  }
}
