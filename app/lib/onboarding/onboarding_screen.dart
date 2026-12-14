import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vault/recovery_phrase.dart';
import '../vault/secret_store.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.secretStore,
    required this.onVaultCreated,
  });

  final SecretStore secretStore;
  final ValueChanged<VaultSession> onVaultCreated;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

enum _OnboardingStep { phrase, confirm, restore }

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final Uint8List _masterKey;
  late final String _phrase;
  late final List<int> _positions;
  final List<TextEditingController> _answers = List.generate(
    3,
    (_) => TextEditingController(),
  );
  final TextEditingController _restoreInput = TextEditingController();

  var _step = _OnboardingStep.phrase;
  var _saving = false;
  var _copied = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _masterKey = generateMasterKey();
    _phrase = encodePhrase(_masterKey);
    _positions = pickConfirmationWords(_phrase, Random.secure());
  }

  @override
  void dispose() {
    _masterKey.fillRange(0, _masterKey.length, 0);
    for (final controller in _answers) {
      controller.dispose();
    }
    _restoreInput.dispose();
    super.dispose();
  }

  Future<void> _copyPhrase() async {
    await Clipboard.setData(ClipboardData(text: _phrase));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  Future<void> _restoreVault() async {
    if (_saving) return;
    final Uint8List key;
    try {
      key = decodePhrase(_restoreInput.text);
    } on RecoveryPhraseError catch (error) {
      setState(() => _error = _restoreMessage(error.kind));
      return;
    } on Object {
      setState(() => _error = 'That phrase could not be read. Try again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.secretStore.writeMasterKey(key);
      if (!mounted) return;
      widget.onVaultCreated(VaultSession.fromMasterKey(key));
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the vault key. Try again.';
      });
    }
  }

  String _restoreMessage(RecoveryPhraseErrorKind kind) => switch (kind) {
        RecoveryPhraseErrorKind.wrongWordCount =>
          'A recovery phrase has 24 words. Check the count and try again.',
        RecoveryPhraseErrorKind.unknownWord =>
          'One of those words is not in the recovery word list.',
        RecoveryPhraseErrorKind.badChecksum =>
          'Those words do not form a valid recovery phrase.',
      };

  Future<void> _createVault() async {
    if (_saving) return;
    final answers = [for (final controller in _answers) controller.text];
    if (!confirmWords(_phrase, _positions, answers)) {
      setState(() => _error = 'Those words do not match. Try again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.secretStore.writeMasterKey(_masterKey);
      if (!mounted) return;
      widget.onVaultCreated(VaultSession.fromMasterKey(_masterKey));
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the vault key. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title())),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: switch (_step) {
            _OnboardingStep.phrase => _phraseStep(context),
            _OnboardingStep.confirm => _confirmStep(context),
            _OnboardingStep.restore => _restoreStep(context),
          },
        ),
      ),
    );
  }

  String _title() => switch (_step) {
        _OnboardingStep.phrase => 'Create your vault',
        _OnboardingStep.confirm => 'Confirm your phrase',
        _OnboardingStep.restore => 'Restore your vault',
      };

  List<Widget> _phraseStep(BuildContext context) {
    final theme = Theme.of(context);
    final words = _phrase.split(' ');
    return [
      Text(
        'Write down these 24 words. They are the only way to restore your '
        'vault on a new phone.',
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Text('Recovery phrase', style: theme.textTheme.titleMedium),
          ),
          if (_copied)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text('Copied', style: theme.textTheme.labelMedium),
            ),
          Semantics(
            container: true,
            label: 'Copy recovery phrase',
            button: true,
            child: SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                key: const ValueKey('copy-phrase'),
                padding: EdgeInsets.zero,
                onPressed: _copyPhrase,
                icon: const Icon(Icons.copy),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: words.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: 40,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemBuilder: (context, index) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '${index + 1}',
                  style: theme.textTheme.labelSmall,
                ),
              ),
              Expanded(
                child: Text(
                  words[index],
                  key: ValueKey('phrase-word-$index'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => setState(() => _step = _OnboardingStep.confirm),
        child: const Text('Continue'),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const ValueKey('restore-instead'),
        onPressed: () => setState(() {
          _step = _OnboardingStep.restore;
          _error = null;
        }),
        child: const Text('I already have a recovery phrase'),
      ),
    ];
  }

  List<Widget> _restoreStep(BuildContext context) {
    final theme = Theme.of(context);
    return [
      Text(
        'Enter the 24 words of your recovery phrase, separated by spaces.',
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('restore-phrase'),
        controller: _restoreInput,
        minLines: 3,
        maxLines: 6,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: 'Recovery phrase',
          border: OutlineInputBorder(),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
      ],
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _saving ? null : _restoreVault,
        child: Text(_saving ? 'Saving...' : 'Restore vault'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _saving
            ? null
            : () => setState(() {
                  _step = _OnboardingStep.phrase;
                  _error = null;
                }),
        child: const Text('Back'),
      ),
    ];
  }

  List<Widget> _confirmStep(BuildContext context) {
    final theme = Theme.of(context);
    return [
      Text(
        'Enter the three requested words to prove you saved the phrase.',
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: 20),
      for (var i = 0; i < _positions.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            key: ValueKey('confirm-word-$i'),
            controller: _answers[i],
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Word ${_positions[i]}',
              border: const OutlineInputBorder(),
            ),
          ),
        ),
      if (_error != null) ...[
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        const SizedBox(height: 12),
      ],
      FilledButton(
        onPressed: _saving ? null : _createVault,
        child: Text(_saving ? 'Saving...' : 'Create vault'),
      ),
      TextButton(
        onPressed: _saving
            ? null
            : () => setState(() => _step = _OnboardingStep.phrase),
        child: const Text('Back to phrase'),
      ),
    ];
  }
}
