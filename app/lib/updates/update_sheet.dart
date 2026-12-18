import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/format.dart';
import '../ui/tokens.dart';
import 'update_controller.dart';
import 'update_service.dart';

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
                        'Update Orbit',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('update-sheet-close'),
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                if (release == null)
                  _NoReleaseBody(state: state, controller: controller)
                else ...[
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _versionLine(state, release),
                            key: const ValueKey('update-versions'),
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: OrbitSpacing.four),
                          if (release.body.trim().isNotEmpty) ...[
                            Text(
                              "What's new",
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

  String _versionLine(UpdateState state, UpdateRelease release) {
    final current = state.currentVersion;
    if (current == null) return 'Version ${release.version}';
    return 'Version ${displayOrbitVersion(current)} → ${release.version}';
  }
}

class _NoReleaseBody extends StatelessWidget {
  const _NoReleaseBody({required this.state, required this.controller});

  final UpdateState state;
  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = switch (state.phase) {
      UpdatePhase.checking => 'Checking for updates...',
      UpdatePhase.upToDate => "You're on the latest version.",
      UpdatePhase.error => state.error ?? "Couldn't check for updates.",
      _ => 'Check for the latest Orbit release.',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(message, style: theme.textTheme.bodyMedium),
        const SizedBox(height: OrbitSpacing.four),
        if (state.phase == UpdatePhase.error)
          FilledButton(
            key: const ValueKey('update-retry'),
            onPressed: () => controller.retry(),
            child: const Text('Retry'),
          )
        else if (state.phase != UpdatePhase.checking)
          FilledButton(
            key: const ValueKey('update-check'),
            onPressed: () => controller.checkForUpdate(),
            child: const Text('Check for updates'),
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
    switch (state.phase) {
      case UpdatePhase.idle:
      case UpdatePhase.checking:
      case UpdatePhase.upToDate:
        return FilledButton(
          key: const ValueKey('update-check'),
          onPressed: state.phase == UpdatePhase.checking
              ? null
              : () => controller.checkForUpdate(),
          child: Text(
            state.phase == UpdatePhase.checking
                ? 'Checking...'
                : 'Check for updates',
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
              'The update is ready to install.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: OrbitSpacing.three),
            FilledButton(
              key: const ValueKey('update-install'),
              onPressed: () => controller.installDownloaded(),
              child: const Text('Install'),
            ),
          ],
        );
      case UpdatePhase.awaitingPermission:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Allow Orbit to install apps in the next screen, then return '
              'here. Installation continues automatically.',
              key: const ValueKey('update-permission-message'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: OrbitSpacing.three),
            OutlinedButton(
              key: const ValueKey('update-permission-settings'),
              onPressed: () => controller.openPermissionSettings(),
              child: const Text('Open permission settings'),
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
                'Opening the system installer...',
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
              state.error ?? "Couldn't update Orbit.",
              key: const ValueKey('update-error'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: OrbitColors.danger),
            ),
            const SizedBox(height: OrbitSpacing.three),
            FilledButton(
              key: const ValueKey('update-retry'),
              onPressed: () => controller.retry(),
              child: const Text('Retry'),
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
    return FilledButton(
      key: const ValueKey('update-download'),
      onPressed: () => controller.startUpdate(),
      child: const Text('Update'),
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({required this.state});

  final UpdateState state;

  @override
  Widget build(BuildContext context) {
    final total = state.totalBytes;
    final received = state.downloadedBytes;
    final progress = state.progress;
    final String label;
    if (progress == null || total == null) {
      label = 'Downloading... ${formatBytes(received)}';
    } else {
      final percent = (progress * 100).round().clamp(0, 100);
      label = '$percent% · ${formatBytes(received)} of '
          '${formatBytes(total)}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(OrbitRadii.full),
          child: LinearProgressIndicator(
            key: const ValueKey('update-progress'),
            value: progress ?? 0,
            minHeight: 6,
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
