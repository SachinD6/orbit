import 'package:flutter/material.dart';

import '../ui/components.dart';
import 'onboarding_theme.dart';

class WelcomeStep extends StatelessWidget {
  const WelcomeStep({
    super.key,
    required this.onCreateVault,
    required this.onRestore,
    this.onTelegramSignIn,
    this.saving = false,
    this.error,
  });

  final VoidCallback onCreateVault;
  final VoidCallback onRestore;
  final VoidCallback? onTelegramSignIn;
  final bool saving;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        const Center(child: _LogoFrame()),
        const SizedBox(height: 22),
        Semantics(
          header: true,
          child: Text(
            'Orbit',
            key: const ValueKey('welcome-wordmark'),
            textAlign: TextAlign.center,
            style: textTheme.displaySmall?.copyWith(
              fontSize: 46,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.8,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Your private files, encrypted on your phone.',
          textAlign: TextAlign.center,
          style: textTheme.bodyLarge?.copyWith(
            color: OrbitColors.textSecondary,
            fontSize: 16.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: OrbitColors.accentSoft.withOpacity(0.86),
              borderRadius: BorderRadius.circular(OrbitRadii.full),
              border: Border.all(
                color: OrbitColors.accent.withOpacity(0.28),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.verified_user_rounded,
                    size: 15,
                    color: OrbitColors.accent,
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    'No account. No server.',
                    style: textTheme.labelMedium?.copyWith(
                      color: OrbitColors.accent,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 26),
        _PrimaryButton(
          key: const ValueKey('create-vault'),
          label: 'Create vault',
          busyLabel: 'Creating vault...',
          busy: saving,
          onPressed: saving ? null : onCreateVault,
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const ValueKey('restore-instead'),
            onPressed: saving ? null : onRestore,
            child: const Text('Restore vault'),
          ),
        ),
        if (onTelegramSignIn != null) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            key: const ValueKey('telegram-sign-in'),
            onPressed: saving ? null : onTelegramSignIn,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('Sign in with Telegram'),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          _InlineError(
            key: const ValueKey('create-error'),
            text: error!,
          ),
        ],
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: OrbitColors.surface.withOpacity(0.72),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: OrbitColors.hairline.withOpacity(0.8),
            ),
          ),
          child: Text(
            'Create vault stores files on this phone. Sign in with Telegram '
            'to store them in your own channel. Your recovery phrase is '
            'always available in Settings.',
            textAlign: TextAlign.center,
            style: textTheme.labelMedium?.copyWith(
              height: 1.45,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _LogoFrame extends StatelessWidget {
  const _LogoFrame();

  @override
  Widget build(BuildContext context) {
    final dark = OrbitColors.isDark;
    Widget sheet(double angle, double opacity) => Transform.rotate(
          angle: angle,
          child: Container(
            width: 108,
            height: 108,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  OrbitColors.accent.withOpacity(opacity),
                  OrbitColors.accentAlt.withOpacity(opacity * 0.7),
                ],
              ),
              borderRadius: BorderRadius.circular(34),
              border: Border.all(
                color: OrbitColors.accent.withOpacity(0.28),
              ),
            ),
          ),
        );
    return SizedBox(
      width: 164,
      height: 148,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(left: 10, top: 14, child: sheet(-0.16, 0.16)),
          Positioned(right: 10, top: 14, child: sheet(0.16, 0.13)),
          Container(
            width: 124,
            height: 124,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              gradient: OrbitColors.accentGradient,
              borderRadius: BorderRadius.circular(38),
              boxShadow: [
                BoxShadow(
                  color: OrbitColors.accent.withOpacity(dark ? 0.42 : 0.3),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: OrbitColors.surfaceRaised,
                borderRadius: BorderRadius.circular(34),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: Image.asset(
                  'assets/img/logo.png',
                  key: const ValueKey('welcome-logo'),
                  width: 100,
                  height: 100,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RestoreStep extends StatelessWidget {
  const RestoreStep({
    super.key,
    required this.controller,
    required this.saving,
    required this.error,
    required this.onBack,
    required this.onRestore,
    this.telegramConnected = false,
    this.onTelegramSignIn,
  });

  final TextEditingController controller;
  final bool saving;
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRestore;
  final bool telegramConnected;
  final Future<void> Function()? onTelegramSignIn;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: OrbitColors.surfaceRaised,
                shape: BoxShape.circle,
                border: Border.all(color: OrbitColors.hairline),
              ),
              child: IconButton(
                key: const ValueKey('restore-back'),
                onPressed: saving ? null : onBack,
                tooltip: 'Back to welcome',
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            'Restore a vault',
            key: const ValueKey('restore-title'),
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Enter the 24 word recovery phrase you saved when you created this '
          'vault.',
          style:
              textTheme.bodyLarge?.copyWith(color: OrbitColors.textSecondary),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: OrbitColors.hairline),
          ),
          child: TextField(
            key: const ValueKey('restore-phrase'),
            controller: controller,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Recovery phrase',
              helperText: '24 words, separated by spaces.',
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          _InlineError(
            key: const ValueKey('restore-error'),
            text: error!,
          ),
        ],
        const SizedBox(height: 20),
        _PrimaryButton(
          key: const ValueKey('restore-vault-submit'),
          label: 'Restore vault',
          busyLabel: 'Restoring vault...',
          busy: saving,
          onPressed: saving ? null : onRestore,
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: saving ? null : onBack,
          child: const Text('Back'),
        ),
        if (onTelegramSignIn != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(OrbitSpacing.four),
            decoration: BoxDecoration(
              gradient: OrbitColors.heroGradient,
              borderRadius: BorderRadius.circular(OrbitRadii.large),
              border: Border.all(color: OrbitColors.heroBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: IconBadge(
                    icon: telegramConnected
                        ? Icons.check_rounded
                        : Icons.send_rounded,
                    color: OrbitColors.accent,
                    filled: true,
                    size: 44,
                  ),
                ),
                const SizedBox(height: OrbitSpacing.three),
                Text(
                  telegramConnected
                      ? 'Telegram account connected. Restore to open your vault.'
                      : 'Saved in a Telegram channel? Connect the same account '
                          'first, then enter your phrase.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: OrbitSpacing.three),
                OutlinedButton.icon(
                  key: const ValueKey('restore-telegram-sign-in'),
                  onPressed: saving ? null : onTelegramSignIn,
                  icon: Icon(
                    telegramConnected
                        ? Icons.check_circle_rounded
                        : Icons.send_rounded,
                    size: 18,
                  ),
                  label: Text(
                    telegramConnected
                        ? 'Telegram connected'
                        : 'Connect Telegram account',
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(OrbitSpacing.three),
        decoration: BoxDecoration(
          color: OrbitColors.danger.withOpacity(0.09),
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
          border: Border.all(color: OrbitColors.danger.withOpacity(0.28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: OrbitColors.danger,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: OrbitColors.danger),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    super.key,
    required this.label,
    this.busyLabel,
    this.busy = false,
    required this.onPressed,
  });

  final String label;
  final String? busyLabel;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = !busy && onPressed != null;
    final radius = BorderRadius.circular(OrbitRadii.full);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: enabled ? OrbitColors.accentGradient : null,
        color: enabled ? null : OrbitColors.surface,
        borderRadius: radius,
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: OrbitColors.accent.withOpacity(0.38),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: busy ? null : onPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 58),
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: OrbitColors.onAccent,
            disabledForegroundColor: OrbitColors.textSecondary,
            shadowColor: Colors.transparent,
            elevation: 0,
            shape: const StadiumBorder(),
          ),
          child: busy
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: OrbitColors.onAccent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        busyLabel ?? label,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                )
              : Text(label, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
