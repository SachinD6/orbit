import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/tokens.dart';
import 'update_controller.dart';
import 'update_service.dart';

String localizedUpdateTileSubtitle(AppLocalizations l10n, UpdateState state) {
  return switch (state.phase) {
    UpdatePhase.idle => l10n.updateStatusCheck,
    UpdatePhase.checking => l10n.updateStatusChecking,
    UpdatePhase.upToDate => l10n.updateStatusUpToDate,
    UpdatePhase.available => state.release == null
        ? l10n.updateStatusAvailableGeneric
        : l10n.updateStatusAvailableVersion(state.release!.version),
    UpdatePhase.downloading => l10n.updateStatusDownloading,
    UpdatePhase.readyToInstall => l10n.updateStatusDownloaded,
    UpdatePhase.awaitingPermission => l10n.updateStatusAwaitingPermission,
    UpdatePhase.installing => l10n.updateStatusInstalling,
    UpdatePhase.error => l10n.updateStatusError,
  };
}

/// Opens the update bottom sheet over the current screen.
Future<void> showUpdateSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const UpdateSheet(),
  );
}

/// Strips light markdown noise while keeping the release note text.
String plainReleaseNotes(String body) {
  final lines = <String>[];
  var inCode = false;
  for (final raw in body.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimRight();
    if (line.trimLeft().startsWith('```')) {
      inCode = !inCode;
      continue;
    }
    if (inCode) {
      lines.add(line);
      continue;
    }
    var cleaned = line.replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s*'), '');
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\(([^)]+)\)'),
      (match) => match.group(1)!,
    );
    cleaned = cleaned.replaceAll('**', '').replaceAll('__', '');
    cleaned = cleaned.replaceAll('`', '');
    lines.add(cleaned);
  }
  return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

class UpdateSheet extends ConsumerWidget {
  const UpdateSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final release = state.release;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.four,
              0,
              OrbitSpacing.four,
              OrbitSpacing.four,
            ),
            child: Column(
              key: const ValueKey('update-sheet'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.updateSheetTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('update-sheet-close'),
                      tooltip: l10n.actionClose,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 21),
                    ),
                  ],
                ),
                const SizedBox(height: OrbitSpacing.two),
                if (release == null)
                  _NoReleaseBody(state: state, controller: controller)
                else ...[
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _versionLine(state, release, l10n),
                            key: const ValueKey('update-versions'),
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: OrbitSpacing.four),
                          if (release.body.trim().isNotEmpty) ...[
                            Text(
                              l10n.updateWhatsNew,
                              style: theme.textTheme.labelLarge,
                            ),
                            const SizedBox(height: OrbitSpacing.two),
                            Text(
                              plainReleaseNotes(release.body),
                              key: const ValueKey('update-notes'),
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: OrbitSpacing.four),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.four),
                  _UpdateActions(state: state, controller: controller),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _versionLine(
    UpdateState state,
    UpdateRelease release,
    AppLocalizations l10n,
  ) {
    final current = state.currentVersion;
    if (current == null) return l10n.updateVersionOnly(release.version);
    return l10n.updateVersionFrom(
      displayOrbitVersion(current),
      release.version,
    );
  }
}

class _NoReleaseBody extends StatelessWidget {
  const _NoReleaseBody({required this.state, required this.controller});

  final UpdateState state;
  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final message = switch (state.phase) {
      UpdatePhase.checking => l10n.updateChecking,
      UpdatePhase.upToDate => l10n.updateUpToDate,
      UpdatePhase.error => state.error ?? l10n.updateCheckFailed,
      _ => l10n.updateCheckPrompt,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.phase == UpdatePhase.checking)
          OrbitLoadingBlock(
            label: message,
            padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.three),
          )
        else
          Text(message, style: theme.textTheme.bodyMedium),
        const SizedBox(height: OrbitSpacing.four),
        if (state.phase == UpdatePhase.error)
          OrbitBusyButton(
            key: const ValueKey('update-retry'),
            busy: false,
            onPressed: () => controller.retry(),
            child: Text(l10n.actionRetry),
          )
        else if (state.phase != UpdatePhase.checking)
          OrbitBusyButton(
            key: const ValueKey('update-check'),
            busy: false,
            onPressed: () => controller.checkForUpdate(),
            child: Text(l10n.updateStatusCheck),
          ),
      ],
    );
  }
}

class _UpdateActions extends StatelessWidget {
  const _UpdateActions({required this.state, required this.controller});

  final UpdateState state;
  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    switch (state.phase) {
      case UpdatePhase.idle:
      case UpdatePhase.checking:
      case UpdatePhase.upToDate:
        return OrbitBusyButton(
          key: const ValueKey('update-check'),
          busy: state.phase == UpdatePhase.checking,
          onPressed: () => controller.checkForUpdate(),
          child: Text(
            state.phase == UpdatePhase.checking
                ? l10n.updateStatusChecking
                : l10n.updateStatusCheck,
          ),
        );
      case UpdatePhase.available:
        return _AvailableActions(controller: controller);
      case UpdatePhase.downloading:
        return _DownloadProgress(state: state);
      case UpdatePhase.readyToInstall:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.updateReadyToInstall,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: OrbitSpacing.three),
            OrbitBusyButton(
              key: const ValueKey('update-install'),
              busy: false,
              onPressed: () => controller.installDownloaded(),
              child: Text(l10n.updateInstall),
            ),
          ],
        );
      case UpdatePhase.awaitingPermission:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.updatePermissionMessage,
              key: const ValueKey('update-permission-message'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: OrbitSpacing.three),
            OutlinedButton(
              key: const ValueKey('update-permission-settings'),
              onPressed: () => controller.openPermissionSettings(),
              child: Text(l10n.updatePermissionSettings),
            ),
          ],
        );
      case UpdatePhase.installing:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.install_mobile_rounded,
              color: OrbitColors.accent,
            ),
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Text(
                l10n.updateInstalling,
                key: const ValueKey('update-installing-message'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        );
      case UpdatePhase.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              state.error ?? l10n.updateErrorFallback,
              key: const ValueKey('update-error'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: OrbitColors.danger),
            ),
            const SizedBox(height: OrbitSpacing.three),
            OrbitBusyButton(
              key: const ValueKey('update-retry'),
              busy: false,
              onPressed: () => controller.retry(),
              child: Text(l10n.actionRetry),
            ),
          ],
        );
    }
  }
}

class _AvailableActions extends StatelessWidget {
  const _AvailableActions({required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    return OrbitBusyButton(
      key: const ValueKey('update-download'),
      busy: false,
      onPressed: () => controller.startUpdate(),
      child: Text(context.l10n.actionUpdate),
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({required this.state});

  final UpdateState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final total = state.totalBytes;
    final received = state.downloadedBytes;
    final progress = state.progress;
    final String label;
    if (progress == null || total == null) {
      label = l10n.updateDownloading(formatBytes(received));
    } else {
      final percent = (progress * 100).round().clamp(0, 100);
      label = l10n.updateDownloadProgress(
        percent,
        formatBytes(received),
        formatBytes(total),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(OrbitRadii.full),
          child: LinearProgressIndicator(
            key: const ValueKey('update-progress'),
            value: progress ?? 0,
            minHeight: 5,
          ),
        ),
        const SizedBox(height: OrbitSpacing.two),
        Text(
          label,
          key: const ValueKey('update-progress-label'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
