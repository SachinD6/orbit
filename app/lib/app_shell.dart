import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'library/library_screen.dart';
import 'library/recent_screen.dart';
import 'library/transfers_screen.dart';
import 'main.dart';
import 'settings/settings_screen.dart';
import 'transfers/transfer_ui.dart';
import 'ui/tokens.dart';

/// Three bottom tabs: Files, Recent, Settings. Transfers opens over the
/// current tab from the top bar or the progress pill so it stays one tap
/// away without taking a permanent bottom bar seat.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  void _select(int index) {
    final transfersOpen = ref.read(transfersOpenProvider);
    if (!transfersOpen && ref.read(selectedTabProvider) == index) return;
    HapticFeedback.selectionClick();
    if (transfersOpen) ref.read(transfersOpenProvider.notifier).state = false;
    ref.read(selectedTabProvider.notifier).state = index;
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final index = ref.watch(selectedTabProvider);
    final path = ref.watch(libraryPathProvider);
    final transfersOpen = ref.watch(transfersOpenProvider);
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final screen = transfersOpen
        ? const TransfersScreen()
        : IndexedStack(
            index: index,
            children: [
              const LibraryScreen(),
              RecentScreen(onBrowseLibrary: () => _select(0)),
              const SettingsScreen(),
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
    final scaffold = Scaffold(
      backgroundColor: OrbitColors.background,
      body: wide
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
          : body,
      bottomNavigationBar: wide
          ? null
          : ColoredBox(
              color: OrbitColors.background,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!transfersOpen) const _TransferPill(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: OrbitColors.surfaceRaised,
                          borderRadius: BorderRadius.circular(OrbitRadii.xl),
                          border: Border.all(color: OrbitColors.hairline),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(
                                OrbitColors.isDark ? 0.3 : 0.06,
                              ),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius:
                              BorderRadius.circular(OrbitRadii.xl - 1),
                          child: NavigationBar(
                            selectedIndex: index,
                            onDestinationSelected: _select,
                            destinations: destinations,
                          ),
                        ),
                      ),
                    ),
                  ],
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

class _OrbitMark extends StatelessWidget {
  const _OrbitMark();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          gradient: OrbitColors.accentGradient,
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
          boxShadow: [
            BoxShadow(
              color: OrbitColors.accent.withOpacity(0.28),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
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

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          0,
          OrbitSpacing.four,
          OrbitSpacing.two,
        ),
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
              borderRadius: BorderRadius.circular(OrbitRadii.large),
              side: BorderSide(color: OrbitColors.accent.withOpacity(0.3)),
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
                      padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              gradient: OrbitColors.accentGradient,
                              borderRadius:
                                  BorderRadius.circular(OrbitRadii.small + 2),
                            ),
                            child: Icon(
                              Icons.upload_file_rounded,
                              size: 17,
                              color: OrbitColors.onAccent,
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
                        minHeight: 3,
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
      ),
    );
  }
}
