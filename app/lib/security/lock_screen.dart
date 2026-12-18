import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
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
    final ok = await ref.read(appLockServiceProvider).authenticate(
          title: l10n.lockUnlockTitle,
          subtitle: l10n.lockSubtitle,
          description: l10n.lockDescription,
        );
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
              padding: const EdgeInsets.all(OrbitSpacing.six),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 82,
                      height: 82,
                      decoration: BoxDecoration(
                        color: OrbitColors.accent,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(
                        Icons.lock_rounded,
                        size: 34,
                        color: OrbitColors.onAccent,
                      ),
                    ),
                    const SizedBox(height: OrbitSpacing.four),
                    Text(
                      'Orbit',
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 36,
                        letterSpacing: -1.3,
                      ),
                    ),
                    const SizedBox(height: OrbitSpacing.four),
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
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (_failed) ...[
                      const SizedBox(height: OrbitSpacing.three),
                      Text(
                        l10n.lockAuthCanceled,
                        key: const ValueKey('app-lock-error'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: OrbitColors.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: OrbitSpacing.six),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: const ValueKey('app-lock-unlock'),
                        onPressed: _authenticating ? null : _authenticate,
                        child: Text(l10n.actionUnlock),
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
