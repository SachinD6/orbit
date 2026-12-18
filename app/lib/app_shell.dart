import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'library/library_screen.dart';
import 'library/recent_screen.dart';
import 'library/transfers_screen.dart';
import 'main.dart';
import 'settings/settings_screen.dart';
import 'transfers/transfer_ui.dart';
import 'ui/components.dart';
import 'ui/liquid_glass.dart';
import 'ui/tokens.dart';
import 'updates/update_controller.dart';
import 'updates/update_sheet.dart';

/// Three bottom tabs: Library, Recent, Settings. Transfers opens over the
/// current tab from the top bar or the progress pill so it stays one tap
/// away without taking a permanent bottom bar seat.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  // Build each tab on first visit and keep it alive afterwards. Settings and
  // Recent then add zero startup queries, while returning to a tab stays
  // instant with its scroll position and loaded pages intact.
  final Set<int> _visitedTabs = {0};

  void _select(int index) {
    final transfersOpen = ref.read(transfersOpenProvider);
    if (!transfersOpen && ref.read(selectedTabProvider) == index) return;
    HapticFeedback.selectionClick();
    _visitedTabs.add(index);
    if (transfersOpen) ref.read(transfersOpenProvider.notifier).state = false;
    ref.read(selectedTabProvider.notifier).state = index;
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final index = ref.watch(selectedTabProvider);
    final path = ref.watch(libraryPathProvider);
    final transfersOpen = ref.watch(transfersOpenProvider);
    final showUpdateBanner = ref.watch(
      updateControllerProvider.select((state) => state.showBanner),
    );
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final tabStack = IndexedStack(
      index: index,
      children: [
        const LibraryScreen(),
        if (_visitedTabs.contains(1))
          RecentScreen(onBrowseLibrary: () => _select(0))
        else
          const SizedBox.shrink(),
        if (_visitedTabs.contains(2))
          const SettingsScreen()
        else
          const SizedBox.shrink(),
      ],
    );
    // Keep the tab stack mounted under Transfers so opening it and coming
    // back never reloads page one, counts, sizes, or thumbnail state.
    final screen = Stack(
      children: [
        Positioned.fill(
          child: Offstage(
            offstage: transfersOpen,
            child: TickerMode(enabled: !transfersOpen, child: tabStack),
          ),
        ),
        if (transfersOpen) const Positioned.fill(child: _TransfersOverlay()),
      ],
    );
    const destinations = [
      NavigationDestination(
        key: ValueKey('tab-library'),
        icon: Icon(Icons.folder_outlined),
        selectedIcon: Icon(Icons.folder_rounded),
        label: 'Library',
      ),
      NavigationDestination(
        key: ValueKey('tab-recent'),
        icon: Icon(Icons.schedule_outlined),
        selectedIcon: Icon(Icons.schedule_rounded),
        label: 'Recent',
      ),
      NavigationDestination(
        key: ValueKey('tab-settings'),
        icon: Icon(Icons.settings_outlined),
        selectedIcon: Icon(Icons.settings_rounded),
        label: 'Settings',
      ),
    ];
    final body = wide
        ? Row(
            children: [
              SafeArea(
                right: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: OrbitColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(OrbitRadii.xl),
                      border: Border.all(color: OrbitColors.hairline),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(OrbitRadii.xl - 1),
                      child: NavigationRail(
                        selectedIndex: index,
                        onDestinationSelected: _select,
                        labelType: NavigationRailLabelType.all,
                        leading: const Padding(
                          padding: EdgeInsets.fromLTRB(0, 14, 0, 8),
                          child: _OrbitMark(),
                        ),
                        destinations: const [
                          NavigationRailDestination(
                            icon: Icon(Icons.folder_outlined,
                                key: ValueKey('rail-library')),
                            selectedIcon: Icon(Icons.folder_rounded),
                            label: Text('Library'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.schedule_outlined,
                                key: ValueKey('rail-recent')),
                            selectedIcon: Icon(Icons.schedule_rounded),
                            label: Text('Recent'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.settings_outlined,
                                key: ValueKey('rail-settings')),
                            selectedIcon: Icon(Icons.settings_rounded),
                            label: Text('Settings'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: screen,
                  ),
                ),
              ),
            ],
          )
        : screen;
    final navRadius = BorderRadius.circular(OrbitRadii.xl);
    final navGlass = GlassSurface(
      borderRadius: navRadius,
      blur: 18,
      tint: OrbitColors.glassTint,
      opacity: OrbitColors.isDark ? 0.78 : 0.80,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(OrbitColors.isDark ? 0.34 : 0.10),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
      child: NavigationBar(
        height: 70,
        selectedIndex: index,
        onDestinationSelected: _select,
        destinations: destinations,
      ),
    );
    final mainBody = wide
        ? SafeArea(
            top: false,
            bottom: false,
            child: Column(
              children: [
                Expanded(child: body),
                if (!transfersOpen)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: const _TransferPill(),
                    ),
                  ),
              ],
            ),
          )
        : body;
    final scaffoldBody = showUpdateBanner
        ? Column(
            children: [
              const _UpdateBanner(),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: mainBody,
                ),
              ),
            ],
          )
        : mainBody;
    final scaffold = OrbitBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: scaffoldBody,
        bottomNavigationBar: wide
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!transfersOpen) const _TransferPill(),
                      const SizedBox(height: OrbitSpacing.two),
                      navGlass,
                    ],
                  ),
                ),
              ),
      ),
    );
    return PopScope(
      canPop: !transfersOpen && (index != 0 || path.isEmpty),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (transfersOpen) {
          ref.read(transfersOpenProvider.notifier).state = false;
          return;
        }
        if (index != 0 || path.isEmpty) return;
        ref.read(libraryPathProvider.notifier).state =
            path.sublist(0, path.length - 1);
      },
      child: scaffold,
    );
  }
}

class _UpdateBanner extends ConsumerWidget {
  const _UpdateBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final release = state.release;
    if (!state.showBanner || release == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(OrbitRadii.large);
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          OrbitSpacing.two,
          OrbitSpacing.four,
          OrbitSpacing.two,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: GlassSurface(
              borderRadius: radius,
              blur: 18,
              tint: OrbitColors.glassTint,
              opacity: OrbitColors.isDark ? 0.78 : 0.80,
              border: Border.all(color: OrbitColors.hairline),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('update-banner'),
                  borderRadius: radius,
                  onTap: () => showUpdateSheet(context),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final largeText =
                          MediaQuery.textScalerOf(context).scale(14) > 19;
                      final stacked = constraints.maxWidth < 360 || largeText;
                      final badge = IconBadge(
                        icon: Icons.system_update_alt_rounded,
                        color: OrbitColors.accent,
                        size: 32,
                      );
                      final title = Text(
                        'Orbit ${release.version} is available',
                        style: theme.textTheme.titleSmall,
                      );
                      final updateButton = TextButton(
                        key: const ValueKey('update-now'),
                        onPressed: () => showUpdateSheet(context),
                        child: const Text('Update'),
                      );
                      final dismissButton = IconButton(
                        key: const ValueKey('update-dismiss'),
                        tooltip: 'Dismiss update',
                        onPressed: () => ref
                            .read(updateControllerProvider.notifier)
                            .dismissBanner(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      );
                      if (stacked) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(
                            OrbitSpacing.three,
                            OrbitSpacing.two,
                            OrbitSpacing.one,
                            OrbitSpacing.one,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  badge,
                                  const SizedBox(width: OrbitSpacing.two),
                                  Expanded(child: title),
                                ],
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [updateButton, dismissButton],
                              ),
                            ],
                          ),
                        );
                      }
                      return ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            OrbitSpacing.three,
                            OrbitSpacing.one,
                            OrbitSpacing.one,
                            OrbitSpacing.one,
                          ),
                          child: Row(
                            children: [
                              badge,
                              const SizedBox(width: OrbitSpacing.two),
                              Expanded(child: title),
                              updateButton,
                              dismissButton,
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TransfersOverlay extends StatelessWidget {
  const _TransfersOverlay();

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(24 * (1 - value), 0),
          child: child,
        ),
      ),
      child: const TransfersScreen(),
    );
  }
}

class _OrbitMark extends StatelessWidget {
  const _OrbitMark();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: OrbitColors.accent,
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
        ),
        child: Icon(
          Icons.lock_rounded,
          size: 22,
          color: OrbitColors.onAccent,
        ),
      ),
    );
  }
}

class _TransferPill extends ConsumerWidget {
  const _TransferPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(transferJobsProvider).valueOrNull;
    if (rows == null) return const SizedBox.shrink();
    final info = transferPillInfo(rows);
    if (info == null) return const SizedBox.shrink();
    final label = info.label;
    void open() {
      ref.read(transfersOpenProvider.notifier).state = true;
    }

    final radius = BorderRadius.circular(OrbitRadii.large);
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(OrbitSpacing.four, 0, OrbitSpacing.four, 0),
      child: Semantics(
        container: true,
        button: true,
        label: label,
        hint: 'Opens Transfers',
        excludeSemantics: true,
        onTap: open,
        child: Material(
          color: OrbitColors.surfaceRaised,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: OrbitColors.hairline),
          ),
          child: InkWell(
            key: const ValueKey('transfer-pill'),
            onTap: open,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: OrbitColors.accentSoft,
                            borderRadius:
                                BorderRadius.circular(OrbitRadii.small),
                          ),
                          child: Icon(
                            Icons.upload_file_rounded,
                            size: 17,
                            color: OrbitColors.accent,
                          ),
                        ),
                        const SizedBox(width: OrbitSpacing.three),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(fontSize: 13),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: OrbitColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(OrbitRadii.full),
                    child: LinearProgressIndicator(
                      value: info.progress,
                      minHeight: 2.5,
                      backgroundColor: OrbitColors.hairline,
                      color: OrbitColors.accent,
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
}
