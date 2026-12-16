import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/theme.dart';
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

enum OnboardingStep { welcome, restore }

class _OnboardingScreenState extends State<OnboardingScreen> {
  TelegramSignInResult? _pendingTelegram;
  final TextEditingController _restoreInput = TextEditingController();

  var _step = OnboardingStep.welcome;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _restoreInput.dispose();
    super.dispose();
  }

  void _goTo(OnboardingStep next, {bool forward = false}) {
    if (_saving || next == _step) return;
    if (forward) HapticFeedback.lightImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = next;
      _error = null;
      if (next == OnboardingStep.welcome) _pendingTelegram = null;
    });
  }

  Future<void> _startLocalCreate() {
    _pendingTelegram = null;
    return _createVault();
  }

  Future<TelegramSignInResult?> _pushTelegramSignIn() {
    return Navigator.of(context).push<TelegramSignInResult>(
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
  }

  Future<void> _openTelegramSignIn() async {
    if (_saving) return;
    final result = await _pushTelegramSignIn();
    if (!mounted || result == null) return;
    _pendingTelegram = result;
    await _createVault();
  }

  Future<void> _connectTelegramForRestore() async {
    if (_saving) return;
    final result = await _pushTelegramSignIn();
    if (!mounted || result == null) return;
    setState(() => _pendingTelegram = result);
  }

  void _back() {
    if (_saving) return;
    switch (_step) {
      case OnboardingStep.welcome:
        break;
      case OnboardingStep.restore:
        _goTo(OnboardingStep.welcome);
    }
  }

  Future<void> _createVault() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final masterKey = generateMasterKey();
    try {
      await widget.secretStore.writeMasterKey(masterKey);
      await _saveBackendForCreatedVault();
      if (!mounted) return;
      widget.onVaultCreated(VaultSession.fromMasterKey(masterKey));
      if (mounted) setState(() => _saving = false);
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not create the vault. Try again.';
      });
    } finally {
      masterKey.fillRange(0, masterKey.length, 0);
    }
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
      await _saveBackendForCreatedVault();
      if (!mounted) return;
      widget.onVaultCreated(VaultSession.fromMasterKey(key));
      if (mounted) setState(() => _saving = false);
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the vault key. Try again.';
      });
    } finally {
      key.fillRange(0, key.length, 0);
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
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: orbitOverlayStyle(dark: OrbitColors.isDark),
      child: Theme(
        data: orbitOnboardingTheme(),
        child: PopScope<Object?>(
          canPop: _step == OnboardingStep.welcome && !_saving,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            backgroundColor: OrbitColors.background,
            body: Stack(
              children: [
                const Positioned.fill(child: _OnboardingBackdrop()),
                SafeArea(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 24),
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
              ],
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
            saving: _saving,
            error: _error,
          ),
        OnboardingStep.restore => RestoreStep(
            controller: _restoreInput,
            saving: _saving,
            error: _error,
            onBack: _back,
            onRestore: _restoreVault,
            telegramConnected: _pendingTelegram != null,
            onTelegramSignIn: _connectTelegramForRestore,
          ),
      };
}

/// Soft tonal light pools behind the onboarding steps. No blur, just two
/// radial gradients painted once.
class _OnboardingBackdrop extends StatelessWidget {
  const _OnboardingBackdrop();

  @override
  Widget build(BuildContext context) {
    final dark = OrbitColors.isDark;
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -120,
            right: -100,
            child: _Glow(
              size: 320,
              color: OrbitColors.accent.withOpacity(dark ? 0.26 : 0.14),
            ),
          ),
          Positioned(
            top: 260,
            left: -130,
            child: _Glow(
              size: 280,
              color: OrbitColors.accentAlt.withOpacity(dark ? 0.2 : 0.12),
            ),
          ),
          Positioned(
            bottom: -150,
            right: -120,
            child: _Glow(
              size: 320,
              color: OrbitColors.accentEdge.withOpacity(dark ? 0.14 : 0.1),
            ),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withOpacity(0)],
        ),
      ),
    );
  }
}
