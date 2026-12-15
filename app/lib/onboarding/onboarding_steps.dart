import 'package:flutter/material.dart';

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
        const SizedBox(height: 24),
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(OrbitRadii.large),
            child: Image.asset(
              'assets/img/logo.png',
              key: const ValueKey('welcome-logo'),
              width: 96,
              height: 96,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(
            'Orbit',
            key: const ValueKey('welcome-wordmark'),
            textAlign: TextAlign.center,
            style: textTheme.displaySmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Your private files, encrypted on your phone.',
          textAlign: TextAlign.center,
          style:
              textTheme.bodyLarge?.copyWith(color: OrbitColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const ExcludeSemantics(
              child: Icon(
                Icons.lock_outline,
                size: 16,
                color: OrbitColors.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'No account. No server.',
                style: textTheme.labelMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 40),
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
          TextButton(
            key: const ValueKey('telegram-sign-in'),
            onPressed: saving ? null : onTelegramSignIn,
            child: const Text('Sign in with Telegram'),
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
        Text(
          'Create vault stores files on this phone. Sign in with Telegram '
          'to store them in your own channel. Your recovery phrase is '
          'always available in Settings.',
          textAlign: TextAlign.center,
          style: textTheme.labelMedium,
        ),
      ],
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
            IconButton(
              key: const ValueKey('restore-back'),
              onPressed: saving ? null : onBack,
              tooltip: 'Back to welcome',
              icon: const Icon(Icons.arrow_back),
            ),
          ],
        ),
        const SizedBox(height: 8),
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
        TextField(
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
        if (error != null) ...[
          const SizedBox(height: 12),
          _InlineError(
            key: const ValueKey('restore-error'),
            text: error!,
          ),
        ],
        const SizedBox(height: 24),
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
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 16),
          Text(
            telegramConnected
                ? 'Telegram account connected. Restore to open your vault.'
                : 'Saved in a Telegram channel? Connect the same account '
                    'first, then enter your phrase.',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('restore-telegram-sign-in'),
            onPressed: saving ? null : onTelegramSignIn,
            icon: Icon(
              telegramConnected ? Icons.check_circle : Icons.send_outlined,
              size: 18,
            ),
            label: Text(
              telegramConnected
                  ? 'Telegram connected'
                  : 'Connect Telegram account',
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExcludeSemantics(
            child: Icon(
              Icons.error_outline,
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
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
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
