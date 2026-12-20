import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/database.dart';
import 'l10n/l10n.dart';
import 'library/library_screen.dart';
import 'library/recent_screen.dart';
import 'library/search_screen.dart';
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

  @override
  void initState() {
    super.initState();
    // Tabs selected from elsewhere (Recent View all, onboarding) bypass
    // _select, so visited tracking has to follow the provider itself.
    ref.listenManual<int>(selectedTabProvider, (_, next) {
      if (_visitedTabs.add(next)) setState(() {});
    });
  }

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
    final l10n = context.l10n;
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
    final navSegments = [
      (
        key: 'library',
        icon: Icons.photo_library_outlined,
        selectedIcon: Icons.photo_library_rounded,
        label: l10n.tabLibrary,
      ),
      (
        key: 'recent',
        icon: Icons.history_outlined,
        selectedIcon: Icons.history_rounded,
        label: l10n.tabRecent,
      ),
      (
        key: 'settings',
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings_rounded,
        label: l10n.tabSettings,
      ),
    ];
    final railGlass = GlassSurface(
      borderRadius: const BorderRadius.all(Radius.circular(OrbitRadii.nav)),
      blur: 0,
      tint: OrbitColors.surfaceRaised,
      opacity: 0.97,
      border: Border.all(color: OrbitColors.hairline),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(OrbitColors.isDark ? 0.24 : 0.06),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
      child: NavigationRail(
        selectedIndex: index,
        onDestinationSelected: _select,
        leading: const Padding(
          padding: EdgeInsets.fromLTRB(0, 14, 0, 8),
          child: _OrbitMark(),
        ),
        destinations: [
          NavigationRailDestination(
            icon: const Icon(
              Icons.folder_outlined,
              key: ValueKey('rail-library'),
            ),
            selectedIcon: const Icon(Icons.folder_rounded),
            label: Text(l10n.tabLibrary),
          ),
          NavigationRailDestination(
            icon: const Icon(
              Icons.schedule_outlined,
              key: ValueKey('rail-recent'),
            ),
            selectedIcon: const Icon(Icons.schedule_rounded),
            label: Text(l10n.tabRecent),
          ),
          NavigationRailDestination(
            icon: const Icon(
              Icons.settings_outlined,
              key: ValueKey('rail-settings'),
            ),
            selectedIcon: const Icon(Icons.settings_rounded),
            label: Text(l10n.tabSettings),
          ),
        ],
      ),
    );
    final body = wide
        ? Row(
            children: [
              SafeArea(
                right: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                  child: railGlass,
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: _TabTransition(index: index, child: screen),
                  ),
                ),
              ),
            ],
          )
        : _TabTransition(index: index, child: screen);
    final navRadius = BorderRadius.circular(OrbitRadii.nav);
    final navGlass = GlassSurface(
      borderRadius: navRadius,
      blur: 0,
      tint: OrbitColors.surfaceRaised,
      opacity: 0.97,
      border: Border.all(color: OrbitColors.hairline),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(OrbitColors.isDark ? 0.26 : 0.08),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (var i = 0; i < navSegments.length; i++)
                Flexible(
                  flex: i == index ? 3 : 2,
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    label: navSegments[i].label,
                    child: InkWell(
                      key: ValueKey('tab-${navSegments[i].key}'),
                      customBorder: const StadiumBorder(),
                      onTap: () => _select(i),
                      child: Center(
                        child: AnimatedContainer(
                          duration: orbitFade(context),
                          curve: Curves.easeOutCubic,
                          height: 48,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                          ),
                          decoration: BoxDecoration(
                            color: i == index
                                ? OrbitColors.accentSoft
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  i == index
                                      ? navSegments[i].selectedIcon
                                      : navSegments[i].icon,
                                  size: 22,
                                  color: i == index
                                      ? OrbitColors.textPrimary
                                      : OrbitColors.textSecondary,
                                ),
                                if (i == index) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    navSegments[i].label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(
                                          color: OrbitColors.textPrimary,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.1,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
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
                      if (!transfersOpen)
                        const SizedBox(height: OrbitSpacing.one),
                      Row(
                        children: [
                          Expanded(child: navGlass),
                          Transform.translate(
                            offset: const Offset(-16, 0),
                            child: const _NavSearchButton(),
                          ),
                        ],
                      ),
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

class _NavSearchButton extends ConsumerWidget {
  const _NavSearchButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      label: context.l10n.librarySearchTooltip,
      button: true,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: OrbitColors.surfaceRaised,
          shape: BoxShape.circle,
          border: Border.all(color: OrbitColors.hairline),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(OrbitColors.isDark ? 0.26 : 0.08),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('nav-search'),
            customBorder: const CircleBorder(),
            onTap: () async {
              HapticFeedback.selectionClick();
              final folder = await Navigator.of(context).push<NodeRow>(
                MaterialPageRoute<NodeRow>(
                  builder: (_) => const SearchScreen(),
                ),
              );
              if (folder == null || !context.mounted) return;
              await revealFolder(ref, folder.id);
              ref.read(selectedTabProvider.notifier).state = 0;
            },
            child: SizedBox.expand(
              child: Icon(
                Icons.search_rounded,
                size: 24,
                color: OrbitColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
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
    final l10n = context.l10n;
    final radius = BorderRadius.circular(OrbitRadii.large);
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.page,
          OrbitSpacing.two,
          OrbitSpacing.page,
          OrbitSpacing.two,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: GlassSurface(
              borderRadius: radius,
              blur: 0,
              tint: OrbitColors.surfaceRaised,
              opacity: 0.96,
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
                        l10n.updateBannerTitle(release.version),
                        style: theme.textTheme.titleSmall,
                      );
                      final updateButton = TextButton(
                        key: const ValueKey('update-now'),
                        onPressed: () => showUpdateSheet(context),
                        child: Text(l10n.actionUpdate),
                      );
                      final dismissButton = IconButton(
                        key: const ValueKey('update-dismiss'),
                        tooltip: l10n.updateBannerDismissTooltip,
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

class _TabTransition extends StatefulWidget {
  const _TabTransition({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabTransition> createState() => _TabTransitionState();
}

class _TabTransitionState extends State<_TabTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _TabTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (MediaQuery.of(context).disableAnimations) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        return Transform.translate(
          offset: Offset(0, 4 * (1 - t)),
          child: child,
        );
      },
    );
  }
}

class _TransfersOverlay extends StatelessWidget {
  const _TransfersOverlay();

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 240);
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
    final l10n = context.l10n;
    final label = l10n.transfersPillLabel(info.count, info.percent);
    void open() {
      HapticFeedback.selectionClick();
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
        hint: l10n.transfersPillHint,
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
