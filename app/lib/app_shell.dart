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
        selectedIcon: Icon(Icons.folder),
        label: 'Library',
      ),
      NavigationDestination(
        key: ValueKey('tab-recent'),
        icon: Icon(Icons.schedule_outlined),
        selectedIcon: Icon(Icons.schedule),
        label: 'Recent',
      ),
      NavigationDestination(
        key: ValueKey('tab-settings'),
        icon: Icon(Icons.settings_outlined),
        selectedIcon: Icon(Icons.settings),
        label: 'Settings',
      ),
    ];
    final body = wide
        ? Row(
            children: [
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: _select,
                labelType: NavigationRailLabelType.all,
                backgroundColor: OrbitColors.background,
                indicatorColor: OrbitColors.accent.withOpacity(0.12),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.folder_outlined,
                        key: ValueKey('rail-library')),
                    selectedIcon: Icon(Icons.folder),
                    label: Text('Library'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.schedule_outlined,
                        key: ValueKey('rail-recent')),
                    selectedIcon: Icon(Icons.schedule),
                    label: Text('Recent'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_outlined,
                        key: ValueKey('rail-settings')),
                    selectedIcon: Icon(Icons.settings),
                    label: Text('Settings'),
                  ),
                ],
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: OrbitColors.hairline,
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
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!transfersOpen) const _TransferPill(),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: OrbitColors.background,
                    border: Border(
                      top: BorderSide(color: OrbitColors.hairline),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: index,
                    onDestinationSelected: _select,
                    destinations: destinations,
                  ),
                ),
              ],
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
              side: BorderSide(color: OrbitColors.accent.withOpacity(0.28)),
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
                      padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
                      child: Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: OrbitColors.accentSoft,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.upload_file,
                              size: 16,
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
                            Icons.chevron_right,
                            size: 18,
                            color: OrbitColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                    LinearProgressIndicator(
                      value: info.progress,
                      minHeight: 3,
                      backgroundColor: OrbitColors.hairline,
                      color: OrbitColors.accent,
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
