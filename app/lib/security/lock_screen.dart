import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';

/// Full-screen lock shown instead of the app shell while Orbit is locked.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  var _authenticating = false;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_authenticate());
    });
  }

  Future<void> _authenticate() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _failed = false;
    });
    final l10n = context.l10n;
    var ok = false;
    try {
      ok = await ref.read(appLockServiceProvider).authenticate(
            title: l10n.lockUnlockTitle,
            subtitle: l10n.lockSubtitle,
            description: l10n.lockDescription,
          );
    } on Object {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _authenticating = false;
      _failed = !ok;
    });
    if (ok) widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Scaffold(
      key: const ValueKey('app-lock-screen'),
      backgroundColor: Colors.transparent,
      body: OrbitBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(OrbitSpacing.five),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: OrbitCard(
                  child: Padding(
                    padding: const EdgeInsets.all(OrbitSpacing.five),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: OrbitColors.accent,
                            borderRadius: BorderRadius.circular(OrbitRadii.xl),
                          ),
                          child: OrbitIcon(
                            OrbitGlyph.lock,
                            size: 28,
                            color: OrbitColors.onAccent,
                          ),
                        ),
                        const SizedBox(height: OrbitSpacing.three),
                        Text(
                          'Orbit',
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontSize: 28,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(height: OrbitSpacing.three),
                        Text(
                          l10n.lockSubtitle,
                          key: const ValueKey('app-lock-title'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: OrbitSpacing.two),
                        Text(
                          l10n.lockScreenBody,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: OrbitColors.textSecondary,
                          ),
                        ),
                        if (_failed) ...[
                          const SizedBox(height: OrbitSpacing.three),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(OrbitSpacing.three),
                            decoration: BoxDecoration(
                              color: OrbitColors.danger.withOpacity(0.09),
                              borderRadius:
                                  BorderRadius.circular(OrbitRadii.medium),
                              border: Border.all(
                                color: OrbitColors.danger.withOpacity(0.28),
                              ),
                            ),
                            child: Semantics(
                              container: true,
                              liveRegion: true,
                              child: Text(
                                l10n.lockAuthCanceled,
                                key: const ValueKey('app-lock-error'),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: OrbitColors.danger,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: OrbitSpacing.five),
                        SizedBox(
                          width: double.infinity,
                          child: OrbitBusyButton(
                            key: const ValueKey('app-lock-unlock'),
                            busy: _authenticating,
                            onPressed: _authenticating ? null : _authenticate,
                            child: Text(
                              l10n.actionUnlock,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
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
