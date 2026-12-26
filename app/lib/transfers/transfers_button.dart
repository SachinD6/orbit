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
      // The count pill is rendered directly in the top-right corner of
      // the 48dp button bounds, outside the clipping circular Material,
      // so a 99+ label never paints past the button's right edge and
      // taps on that corner still open Transfers.
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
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
              icon: const OrbitIcon(OrbitGlyph.swapVert, size: 21),
            ),
          ),
          if (active > 0)
            Positioned(
              top: 0,
              right: 0,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  ref.read(transfersOpenProvider.notifier).state = true;
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: OrbitColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    active > 99 ? '99+' : '$active',
                    style: TextStyle(
                      color: OrbitColors.onAccent,
                      fontSize: 11,
                      height: 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
