import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../ui/components.dart';
import '../ui/liquid_glass.dart';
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
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Center(child: _LogoFrame()),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(
            'Orbit',
            key: const ValueKey('welcome-wordmark'),
            textAlign: TextAlign.center,
            style: textTheme.displaySmall?.copyWith(
              fontSize: 44,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.3,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          l10n.welcomeTagline,
          textAlign: TextAlign.center,
          style: textTheme.bodyLarge?.copyWith(
            color: OrbitColors.textSecondary,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: OrbitColors.accentSoft,
              borderRadius: BorderRadius.circular(OrbitRadii.full),
              border: Border.all(
                color: OrbitColors.accent.withOpacity(0.18),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 15,
                    color: OrbitColors.accent,
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    l10n.welcomeNoAccount,
                    style: textTheme.labelMedium?.copyWith(
                      color: OrbitColors.accent,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        _PrimaryButton(
          key: const ValueKey('create-vault'),
          label: l10n.welcomeCreateVault,
          busyLabel: l10n.welcomeCreatingVault,
          busy: saving,
          onPressed: saving ? null : onCreateVault,
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const ValueKey('restore-instead'),
            onPressed: saving ? null : onRestore,
            child: Text(l10n.welcomeRestoreVault),
          ),
        ),
        if (onTelegramSignIn != null) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            key: const ValueKey('telegram-sign-in'),
            onPressed: saving ? null : onTelegramSignIn,
            icon: const Icon(Icons.send_outlined, size: 17),
            label: Text(l10n.welcomeTelegramSignIn),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          _InlineError(
            key: const ValueKey('create-error'),
            text: error!,
          ),
        ],
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(OrbitSpacing.four),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: BorderRadius.circular(OrbitRadii.large),
            border: Border.all(color: OrbitColors.hairline),
          ),
          child: Text(
            l10n.welcomeCreateVaultNote,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              height: 1.45,
              color: OrbitColors.textSecondary,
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
    return GlassSurface(
      borderRadius: BorderRadius.circular(34),
      blur: 14,
      tint: OrbitColors.glassTint,
      opacity: OrbitColors.isDark ? 0.72 : 0.78,
      padding: const EdgeInsets.all(16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Image.asset(
          'assets/img/logo.png',
          key: const ValueKey('welcome-logo'),
          width: 92,
          height: 92,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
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
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Material(
              color: OrbitColors.surfaceRaised,
              shape: CircleBorder(
                side: BorderSide(color: OrbitColors.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                key: const ValueKey('restore-back'),
                onPressed: saving ? null : onBack,
                tooltip: l10n.restoreBackTooltip,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            l10n.restoreTitle,
            key: const ValueKey('restore-title'),
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          l10n.restoreSubtitle,
          style:
              textTheme.bodyLarge?.copyWith(color: OrbitColors.textSecondary),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: BorderRadius.circular(OrbitRadii.large),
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
            decoration: InputDecoration(
              labelText: l10n.recoveryPhraseTitle,
              helperText: l10n.restorePhraseHelper,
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
          label: l10n.welcomeRestoreVault,
          busyLabel: l10n.restoringVault,
          busy: saving,
          onPressed: saving ? null : onRestore,
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: saving ? null : onBack,
          child: Text(l10n.actionBack),
        ),
        if (onTelegramSignIn != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(OrbitSpacing.four),
            decoration: BoxDecoration(
              color: OrbitColors.surfaceRaised,
              borderRadius: BorderRadius.circular(OrbitRadii.large),
              border: Border.all(color: OrbitColors.hairline),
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
                      ? l10n.restoreTelegramConnectedDetail
                      : l10n.restoreTelegramConnectDetail,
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
                        ? l10n.restoreTelegramConnected
                        : l10n.restoreTelegramConnect,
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
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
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
    );
  }
}
