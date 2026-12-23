import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../main.dart';
import '../security/app_lock_service.dart';
import '../ui/components.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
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

class _RecoveryPhraseScreenState extends ConsumerState<RecoveryPhraseScreen>
    with WidgetsBindingObserver {
  late final AppLockService _appLockService;
  String? _phrase;
  var _revealing = false;
  var _copying = false;
  var _copied = false;
  var _secureFlagForced = false;
  bool? _configuredSecureFlag;
  String? _error;

  @override
  void initState() {
    super.initState();
    _appLockService = ref.read(appLockServiceProvider);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _restoreSecureFlag();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden) &&
        _phrase != null) {
      _hide(haptic: false);
    }
  }

  void _forceSecureFlag() {
    final settings = ref.read(appLockSettingsProvider).valueOrNull;
    if (settings != null) {
      _configuredSecureFlag = settings.enabled && settings.screenshotProtection;
    } else {
      _configuredSecureFlag = null;
    }
    _secureFlagForced = true;
    unawaited(
      _appLockService.setSecureFlag(true).catchError((Object _) => false),
    );
  }

  void _restoreSecureFlag() {
    if (!_secureFlagForced) return;
    _secureFlagForced = false;
    final configured = _configuredSecureFlag;
    if (configured == null) return;
    unawaited(
      _appLockService.setSecureFlag(configured).catchError((Object _) => false),
    );
  }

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
          _error = context.l10n.recoveryNoKey;
        });
        return;
      }
      try {
        final phrase = encodePhrase(key);
        if (!mounted) return;
        _forceSecureFlag();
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
        _error = context.l10n.recoveryReadFailed;
      });
    }
  }

  void _hide({bool haptic = true}) {
    if (haptic) HapticFeedback.selectionClick();
    _restoreSecureFlag();
    setState(() {
      _phrase = null;
      _copied = false;
      _error = null;
    });
  }

  Future<void> _copy() async {
    final phrase = _phrase;
    if (phrase == null || _copying) return;
    final l10n = context.l10n;
    setState(() => _copying = true);
    try {
      final copied = await _appLockService.copySensitiveText(phrase);
      if (!mounted) return;
      if (!copied) {
        OrbitToast.show(context, l10n.recoveryReadFailed);
        return;
      }
      HapticFeedback.selectionClick();
      setState(() => _copied = true);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.recoveryReadFailed);
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final phrase = _phrase;
    return Scaffold(
      backgroundColor: OrbitColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inset = constraints.maxWidth > 720
                ? (constraints.maxWidth - 720) / 2
                : 0.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, OrbitSpacing.eight),
              children: [
                PageTitle(
                  l10n.recoveryPhraseTitle,
                  onBack: () => Navigator.of(context).maybePop(),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: OrbitSpacing.page,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _RevealWarning(),
                          const SizedBox(height: OrbitSpacing.four),
                          if (phrase == null) ...[
                            SizedBox(
                              width: double.infinity,
                              child: OrbitBusyButton(
                                key: const ValueKey('show-recovery-phrase'),
                                busy: _revealing,
                                onPressed: _revealing ? null : _reveal,
                                child: Text(
                                  _revealing
                                      ? l10n.recoveryReading
                                      : l10n.recoveryShowButton,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            const SizedBox(height: OrbitSpacing.three),
                            Text(
                              l10n.recoveryNeedWords,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall,
                            ),
                          ] else ...[
                            _PhraseGrid(words: phrase.split(' ')),
                            const SizedBox(height: OrbitSpacing.four),
                            SizedBox(
                              width: double.infinity,
                              child: OrbitBusyButton(
                                key: const ValueKey('copy-recovery-phrase'),
                                outlined: true,
                                busy: _copying,
                                onPressed: _copying ? null : _copy,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OrbitIcon(
                                      _copied
                                          ? OrbitGlyph.checkCircle
                                          : OrbitGlyph.copy,
                                      size: 18,
                                    ),
                                    const SizedBox(width: OrbitSpacing.two),
                                    Flexible(
                                      child: Text(
                                        _copied
                                            ? l10n.recoveryCopied
                                            : l10n.recoveryCopy,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: OrbitSpacing.two),
                            TextButton(
                              key: const ValueKey('hide-recovery-phrase'),
                              onPressed: _copying ? null : _hide,
                              child: Text(l10n.recoveryHide),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: OrbitSpacing.three),
                            _InlineError(
                              key: const ValueKey('recovery-error'),
                              text: _error!,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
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
        padding: const EdgeInsets.all(OrbitSpacing.three),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(
              glyph: OrbitGlyph.warning,
              color: OrbitColors.warning,
              size: 34,
            ),
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Text(
                context.l10n.recoveryWarning,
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
              if (row > 0) const SizedBox(height: OrbitSpacing.two),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var column = 0; column < columns; column++) ...[
                      if (column > 0) const SizedBox(width: OrbitSpacing.two),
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
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: OrbitColors.surfaceRaised,
        borderRadius: BorderRadius.circular(OrbitRadii.small),
        border: Border.all(color: OrbitColors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '${index + 1}',
              textAlign: TextAlign.end,
              style: textTheme.labelMedium,
            ),
          ),
          const SizedBox(width: OrbitSpacing.two),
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
              child: OrbitIcon(
                OrbitGlyph.alert,
                size: 18,
                color: OrbitColors.danger,
              ),
            ),
            const SizedBox(width: OrbitSpacing.two),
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
