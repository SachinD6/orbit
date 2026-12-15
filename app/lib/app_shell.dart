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

/// Four tabs, one IndexedStack, so folder depth and scroll position survive
/// a trip to Settings and back.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  void _select(int index) {
    if (ref.read(selectedTabProvider) == index) return;
    HapticFeedback.selectionClick();
    ref.read(selectedTabProvider.notifier).state = index;
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(selectedTabProvider);
    final path = ref.watch(libraryPathProvider);
    return PopScope(
      canPop: index != 0 || path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || index != 0 || path.isEmpty) return;
        ref.read(libraryPathProvider.notifier).state =
            path.sublist(0, path.length - 1);
      },
      child: Scaffold(
        backgroundColor: OrbitColors.background,
        body: IndexedStack(
          index: index,
          children: [
            const LibraryScreen(),
            RecentScreen(onBrowseLibrary: () => _select(0)),
            const TransfersScreen(),
            const SettingsScreen(),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (index != 2) const _TransferPill(),
            DecoratedBox(
              decoration: const BoxDecoration(
                color: OrbitColors.background,
                border: Border(top: BorderSide(color: OrbitColors.hairline)),
              ),
              child: NavigationBar(
                selectedIndex: index,
                onDestinationSelected: _select,
                destinations: const [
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
                    key: ValueKey('tab-transfers'),
                    icon: Icon(Icons.swap_vert_outlined),
                    selectedIcon: Icon(Icons.swap_vert),
                    label: 'Transfers',
                  ),
                  NavigationDestination(
                    key: ValueKey('tab-settings'),
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: 'Settings',
                  ),
                ],
              ),
            ),
          ],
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
          onTap: () => ref.read(selectedTabProvider.notifier).state = 2,
          child: Material(
            color: OrbitColors.surfaceRaised,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(OrbitRadii.full),
              side: const BorderSide(color: OrbitColors.hairline),
            ),
            child: InkWell(
              key: const ValueKey('transfer-pill'),
              onTap: () {
                ref.read(selectedTabProvider.notifier).state = 2;
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.upload_file,
                            size: 16,
                            color: OrbitColors.accent,
                          ),
                          const SizedBox(width: OrbitSpacing.two),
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
