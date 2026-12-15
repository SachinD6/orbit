import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vault/recovery_phrase.dart';
import '../vault/secret_store.dart';
import 'onboarding_steps.dart';
import 'onboarding_theme.dart';
import 'telegram_signin_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.secretStore,
    required this.onVaultCreated,
    this.telegramCredentialStore,
    this.telegramAuthFactory,
    this.telegramTransportFactory,
    this.supportDirectory,
  });

  final SecretStore secretStore;
  final ValueChanged<VaultSession> onVaultCreated;
  final TelegramCredentialStore? telegramCredentialStore;
  final TelegramAuthFactory? telegramAuthFactory;
  final TelegramTransportFactory? telegramTransportFactory;
  final Directory? supportDirectory;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

enum OnboardingStep { welcome, phrase, confirm, restore }

class _OnboardingScreenState extends State<OnboardingScreen> {
  Uint8List? _masterKey;
  String? _phrase;
  TelegramSignInResult? _pendingTelegram;
  List<int> _positions = const <int>[];
  final List<TextEditingController> _answers = List.generate(
    3,
    (_) => TextEditingController(),
  );
  final TextEditingController _restoreInput = TextEditingController();

  var _step = OnboardingStep.welcome;
  var _saving = false;
  var _copied = false;
  String? _error;

  @override
  void dispose() {
    _masterKey?.fillRange(0, _masterKey!.length, 0);
    for (final controller in _answers) {
      controller.dispose();
    }
    _restoreInput.dispose();
    super.dispose();
  }

  /// Generate a key only after the user chooses to create a vault. A restore
  /// or a browse through welcome must not leave an unused random key around.
  void _startCreate() {
    if (_masterKey == null) {
      final key = generateMasterKey();
      _masterKey = key;
      _phrase = encodePhrase(key);
      _positions = pickConfirmationWords(_phrase!, Random.secure());
    }
    _goTo(OnboardingStep.phrase, forward: true);
  }

  void _goTo(OnboardingStep next, {bool forward = false}) {
    if (_saving || next == _step) return;
    if (forward) HapticFeedback.lightImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = next;
      _error = null;
      if (next == OnboardingStep.welcome) {
        _copied = false;
        _pendingTelegram = null;
      }
    });
  }

  void _startLocalCreate() {
    _pendingTelegram = null;
    _startCreate();
  }

  Future<void> _openTelegramSignIn() async {
    if (_saving) return;
    final result = await Navigator.of(context).push<TelegramSignInResult>(
      MaterialPageRoute<TelegramSignInResult>(
        builder: (_) => TelegramSignInScreen(
          credentialStore:
              widget.telegramCredentialStore ?? TelegramCredentialStore(),
          authFactory: widget.telegramAuthFactory,
          transportFactory: widget.telegramTransportFactory,
          supportDirectory: widget.supportDirectory,
        ),
      ),
    );
    if (!mounted || result == null) return;
    _pendingTelegram = result;
    _startCreate();
  }

  void _back() {
    if (_saving) return;
    switch (_step) {
      case OnboardingStep.welcome:
        break;
      case OnboardingStep.phrase:
        _goTo(OnboardingStep.welcome);
      case OnboardingStep.confirm:
        _goTo(OnboardingStep.phrase);
      case OnboardingStep.restore:
        _goTo(OnboardingStep.welcome);
    }
  }

  Future<void> _copyPhrase() async {
    final phrase = _phrase;
    if (phrase == null) return;
    await Clipboard.setData(ClipboardData(text: phrase));
    if (!mounted) return;
    HapticFeedback.selectionClick();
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
    final masterKey = _masterKey;
    final phrase = _phrase;
    if (masterKey == null || phrase == null) return;
    final answers = [for (final controller in _answers) controller.text];
    if (!confirmWords(phrase, _positions, answers)) {
      setState(() => _error = 'Those words do not match. Try again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.secretStore.writeMasterKey(masterKey);
      await _saveBackendForCreatedVault();
      if (!mounted) return;
      widget.onVaultCreated(VaultSession.fromMasterKey(masterKey));
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the vault key. Try again.';
      });
    }
  }

  Future<void> _saveBackendForCreatedVault() async {
    final telegram = _pendingTelegram;
    final store = widget.telegramCredentialStore;
    if (telegram != null) {
      await (store ?? TelegramCredentialStore()).saveCredentials(
        apiId: telegram.apiId,
        apiHash: telegram.apiHash,
        chatId: telegram.chatId,
        backend: vaultBackendTelegram,
      );
    } else if (store != null) {
      await store.saveBackend(vaultBackendLocal);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Theme(
      data: orbitOnboardingTheme(),
      child: PopScope<Object?>(
        canPop: _step == OnboardingStep.welcome && !_saving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: OrbitColors.background,
          body: SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        ...previous,
                        if (current != null) current,
                      ],
                    ),
                    transitionBuilder: (child, animation) {
                      if (reduceMotion) return child;
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.02),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey(_step),
                      child: _buildStep(),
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

  Widget _buildStep() => switch (_step) {
        OnboardingStep.welcome => WelcomeStep(
            onCreateVault: _startLocalCreate,
            onRestore: () => _goTo(OnboardingStep.restore, forward: true),
            onTelegramSignIn: _openTelegramSignIn,
          ),
        OnboardingStep.phrase => PhraseStep(
            words: (_phrase ?? '').split(' '),
            copied: _copied,
            onCopy: _copyPhrase,
            onBack: _back,
            onContinue: () => _goTo(OnboardingStep.confirm, forward: true),
          ),
        OnboardingStep.confirm => ConfirmStep(
            controllers: _answers,
            positions: _positions,
            saving: _saving,
            error: _error,
            onBack: _back,
            onCreate: _createVault,
          ),
        OnboardingStep.restore => RestoreStep(
            controller: _restoreInput,
            saving: _saving,
            error: _error,
            onBack: _back,
            onRestore: _restoreVault,
          ),
      };
}
