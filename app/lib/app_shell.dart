import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'library/library_screen.dart';
import 'library/recent_screen.dart';
import 'library/transfers_screen.dart';
import 'main.dart';
import 'settings/settings_screen.dart';
import 'ui/tokens.dart';

/// Four tabs, one IndexedStack, so folder depth and scroll position survive
/// a trip to Settings and back.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  var _index = 0;

  void _select(int index) {
    if (index == _index) return;
    HapticFeedback.selectionClick();
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final path = ref.watch(libraryPathProvider);
    return PopScope(
      canPop: _index != 0 || path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _index != 0 || path.isEmpty) return;
        ref.read(libraryPathProvider.notifier).state =
            path.sublist(0, path.length - 1);
      },
      child: Scaffold(
        backgroundColor: OrbitColors.background,
        body: IndexedStack(
          index: _index,
          children: [
            const LibraryScreen(),
            RecentScreen(onBrowseLibrary: () => _select(0)),
            const TransfersScreen(),
            const SettingsScreen(),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: OrbitColors.hairline)),
          ),
          child: NavigationBar(
            selectedIndex: _index,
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
      ),
    );
  }
}
