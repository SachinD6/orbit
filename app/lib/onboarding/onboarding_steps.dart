import 'package:flutter/material.dart';

import 'onboarding_theme.dart';

class WelcomeStep extends StatelessWidget {
  const WelcomeStep({
    super.key,
    required this.onCreateVault,
    required this.onRestore,
    this.onTelegramSignIn,
  });

  final VoidCallback onCreateVault;
  final VoidCallback onRestore;
  final VoidCallback? onTelegramSignIn;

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
        const SizedBox(height: 32),
        const _ValueRow(
          icon: Icons.smartphone_outlined,
          title: 'Local-first',
          detail: 'Your files stay on this phone.',
        ),
        const SizedBox(height: 16),
        const _ValueRow(
          icon: Icons.lock_outline,
          title: 'Encrypted',
          detail: 'Everything is sealed before it is stored.',
        ),
        const SizedBox(height: 16),
        const _ValueRow(
          icon: Icons.key_outlined,
          title: 'Recovery phrase',
          detail: 'One phrase restores your whole vault.',
        ),
        const SizedBox(height: 32),
        _PrimaryButton(
          key: const ValueKey('create-vault'),
          label: 'Create a vault',
          onPressed: onCreateVault,
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('restore-instead'),
          onPressed: onRestore,
          child: const Text('I already have a recovery phrase'),
        ),
        if (onTelegramSignIn != null)
          TextButton(
            key: const ValueKey('telegram-sign-in'),
            onPressed: onTelegramSignIn,
            child: const Text('Sign in with Telegram'),
          ),
        const SizedBox(height: 8),
        Text(
          'No account. No server.',
          textAlign: TextAlign.center,
          style: textTheme.labelMedium,
        ),
      ],
    );
  }
}

class PhraseStep extends StatelessWidget {
  const PhraseStep({
    super.key,
    required this.words,
    required this.copied,
    required this.onCopy,
    required this.onBack,
    required this.onContinue,
  });

  final List<String> words;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback onBack;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepProgress(
          step: 1,
          total: 2,
          onBack: onBack,
          backLabel: 'Back to welcome',
        ),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            'Save your recovery phrase',
            key: const ValueKey('phrase-title'),
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'These 24 words are the only way back into your vault on another '
          'phone. Write them down in order and keep them private.',
          style:
              textTheme.bodyLarge?.copyWith(color: OrbitColors.textSecondary),
        ),
        const SizedBox(height: 24),
        _PhraseGrid(words: words),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const ValueKey('copy-phrase'),
            onPressed: onCopy,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  copied ? Icons.check_circle_outline : Icons.copy_all_outlined,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    copied ? 'Copied recovery phrase' : 'Copy recovery phrase',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const _WarningCard(),
        const SizedBox(height: 28),
        _PrimaryButton(
          key: const ValueKey('saved-phrase'),
          label: 'I saved it',
          onPressed: onContinue,
        ),
      ],
    );
  }
}

class ConfirmStep extends StatelessWidget {
  const ConfirmStep({
    super.key,
    required this.controllers,
    required this.positions,
    required this.saving,
    required this.error,
    required this.onBack,
    required this.onCreate,
  });

  final List<TextEditingController> controllers;
  final List<int> positions;
  final bool saving;
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepProgress(
          step: 2,
          total: 2,
          onBack: onBack,
          backLabel: 'Back to phrase',
        ),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            'Confirm three words',
            key: const ValueKey('confirm-title'),
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Type the words at these positions from the phrase you saved. This '
          'proves you have a copy.',
          style:
              textTheme.bodyLarge?.copyWith(color: OrbitColors.textSecondary),
        ),
        const SizedBox(height: 24),
        for (var i = 0; i < positions.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          TextField(
            key: ValueKey('confirm-word-$i'),
            controller: controllers[i],
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textInputAction: i == positions.length - 1
                ? TextInputAction.done
                : TextInputAction.next,
            decoration: InputDecoration(labelText: 'Word ${positions[i]}'),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          _InlineError(
            key: const ValueKey('confirm-error'),
            text: error!,
          ),
        ],
        const SizedBox(height: 24),
        _PrimaryButton(
          key: const ValueKey('create-vault-submit'),
          label: 'Create vault',
          busyLabel: 'Creating vault...',
          busy: saving,
          onPressed: saving ? null : onCreate,
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: saving ? null : onBack,
          child: const Text('Back to phrase'),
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
  });

  final TextEditingController controller;
  final bool saving;
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRestore;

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
        const SizedBox(height: 8),
        TextButton(
          onPressed: saving ? null : onBack,
          child: const Text('Back'),
        ),
      ],
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: OrbitColors.surfaceRaised,
            borderRadius: BorderRadius.circular(OrbitRadii.medium),
          ),
          child: ExcludeSemantics(
            child: Icon(icon, size: 20, color: OrbitColors.accent),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(detail, style: textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhraseGrid extends StatelessWidget {
  const _PhraseGrid({required this.words});

  final List<String> words;

  int _columnsFor(double width, double scale) {
    if (scale >= 1.6) return width >= 440 ? 2 : 1;
    return width >= 440 ? 3 : 2;
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _columnsFor(constraints.maxWidth, scale);
        final rows = (words.length / columns).ceil();
        return Column(
          children: [
            for (var row = 0; row < rows; row++) ...[
              if (row > 0) const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var column = 0; column < columns; column++) ...[
                      if (column > 0) const SizedBox(width: 8),
                      Expanded(
                        child: row * columns + column < words.length
                            ? _PhraseCell(
                                index: row * columns + column,
                                word: words[row * columns + column],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PhraseCell extends StatelessWidget {
  const _PhraseCell({required this.index, required this.word});

  final int index;
  final String word;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        borderRadius: BorderRadius.circular(OrbitRadii.small),
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Text(
              '${index + 1}',
              textAlign: TextAlign.end,
              style: textTheme.labelMedium,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              word,
              key: ValueKey('phrase-word-$index'),
              style: textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepProgress extends StatelessWidget {
  const _StepProgress({
    required this.step,
    required this.total,
    required this.onBack,
    required this.backLabel,
  });

  final int step;
  final int total;
  final VoidCallback onBack;
  final String backLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('step-back'),
              onPressed: onBack,
              tooltip: backLabel,
              icon: const Icon(Icons.arrow_back),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                'Step $step of $total',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: ExcludeSemantics(
            child: LinearProgressIndicator(
              value: step / total,
              minHeight: 3,
              backgroundColor: OrbitColors.hairline,
              color: OrbitColors.accent,
            ),
          ),
        ),
      ],
    );
  }
}

class _WarningCard extends StatelessWidget {
  const _WarningCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExcludeSemantics(
            child: Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: OrbitColors.warning,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Your phrase is the only way back. Orbit cannot reset it or '
              'recover it for you.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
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
