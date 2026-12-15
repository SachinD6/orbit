import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../main.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../vault/recovery_phrase.dart';

/// Shows the recovery phrase derived from the stored master key. The words
/// stay hidden until the user taps, and the phrase is never stored on disk.
class RecoveryPhraseScreen extends ConsumerStatefulWidget {
  const RecoveryPhraseScreen({super.key});

  @override
  ConsumerState<RecoveryPhraseScreen> createState() =>
      _RecoveryPhraseScreenState();
}

class _RecoveryPhraseScreenState extends ConsumerState<RecoveryPhraseScreen> {
  String? _phrase;
  var _revealing = false;
  var _copied = false;
  String? _error;

  Future<void> _reveal() async {
    if (_revealing || _phrase != null) return;
    setState(() {
      _revealing = true;
      _error = null;
    });
    try {
      final key = await ref.read(secretStoreProvider).readMasterKey();
      if (key == null) {
        if (!mounted) return;
        setState(() {
          _revealing = false;
          _error = 'No vault key is stored on this device.';
        });
        return;
      }
      try {
        final phrase = encodePhrase(key);
        if (!mounted) return;
        setState(() {
          _phrase = phrase;
          _revealing = false;
        });
      } finally {
        key.fillRange(0, key.length, 0);
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _revealing = false;
        _error = 'Could not read the vault key. Try again.';
      });
    }
  }

  void _hide() {
    HapticFeedback.selectionClick();
    setState(() {
      _phrase = null;
      _copied = false;
    });
  }

  Future<void> _copy() async {
    final phrase = _phrase;
    if (phrase == null) return;
    await Clipboard.setData(ClipboardData(text: phrase));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phrase = _phrase;
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(title: const Text('Recovery phrase')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _RevealWarning(),
                    const SizedBox(height: 24),
                    if (phrase == null) ...[
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('show-recovery-phrase'),
                          onPressed: _revealing ? null : _reveal,
                          child: Text(
                            _revealing ? 'Reading...' : 'Show recovery phrase',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'You need these words to open the vault on another '
                        'phone. Orbit cannot reset them for you.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ] else ...[
                      _PhraseGrid(words: phrase.split(' ')),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const ValueKey('copy-recovery-phrase'),
                          onPressed: _copy,
                          icon: Icon(
                            _copied
                                ? Icons.check_circle_outline
                                : Icons.copy_all_outlined,
                            size: 20,
                          ),
                          label: Text(
                            _copied
                                ? 'Copied recovery phrase'
                                : 'Copy recovery phrase',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        key: const ValueKey('hide-recovery-phrase'),
                        onPressed: _hide,
                        child: const Text('Hide recovery phrase'),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      _InlineError(
                        key: const ValueKey('recovery-error'),
                        text: _error!,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RevealWarning extends StatelessWidget {
  const _RevealWarning();

  @override
  Widget build(BuildContext context) {
    return OrbitCard(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.four),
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
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Text(
                'Anyone with these 24 words can read your vault. Keep them '
                'private and never share them.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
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
              key: ValueKey('recovery-word-$index'),
              style: textTheme.bodyMedium,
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
