import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../tdlib_spike/tdlib_ffi.dart';
import '../ui/theme.dart';
import '../telegram_gateway/tdlib_auth.dart';
import '../telegram_gateway/tdlib_transport.dart';
import '../vault/secret_store.dart';
import 'onboarding_theme.dart';

/// Builds a [TdlibAuth] for one sign-in attempt. Tests inject a factory
/// backed by a scripted fake transport.
typedef TelegramAuthFactory = TdlibAuth Function({
  required TdlibTransport transport,
  required int apiId,
  required String apiHash,
  required Directory supportDirectory,
});

/// Builds the transport a sign-in attempt runs over. Tests inject a fake.
typedef TelegramTransportFactory = TdlibTransport Function();

/// Parameters for the production TDLib client used by sign-in and by the
/// telegram vault environment.
///
/// [databaseEncryptionKeyBase64] is the per-install random key from
/// TelegramCredentialStore.readOrCreateTdlibDatabaseKeyHex, base64 encoded
/// for TDLib's bytes field. The same key must be used at sign-in and on
/// every later open or TDLib cannot unlock its database.
TdlibParameters telegramTdlibParameters({
  required int apiId,
  required String apiHash,
  required Directory supportDirectory,
  required String databaseEncryptionKeyBase64,
}) {
  final databaseDir = p.join(supportDirectory.path, 'orbit', 'telegram-tdlib');
  return TdlibParameters(
    apiId: apiId,
    apiHash: apiHash,
    databaseDirectory: databaseDir,
    filesDirectory: p.join(databaseDir, 'files'),
    databaseEncryptionKey: databaseEncryptionKeyBase64,
    useFileDatabase: true,
    useChatInfoDatabase: true,
    useMessageDatabase: true,
  );
}

/// Hex database key to the base64 form TDLib expects for a bytes field.
String hexToBase64(String hex) {
  final bytes = <int>[
    for (var i = 0; i + 1 < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  return base64Encode(bytes);
}

/// Returned to onboarding once authorization reaches ready. The hash is
/// redacted from [toString] so it can never surface in a widget tree dump.
class TelegramSignInResult {
  const TelegramSignInResult({
    required this.apiId,
    required this.apiHash,
    this.chatId,
  });

  final int apiId;
  final String apiHash;
  final String? chatId;

  @override
  String toString() => 'TelegramSignInResult(apiId: $apiId, '
      'apiHash: <redacted>, chatId: $chatId)';
}

const String telegramAppsPageUrl = 'https://my.telegram.org/apps';

/// Extracts an API ID and 32 hex API hash from text the user copied out of
/// my.telegram.org. Returns nulls for values that are not present.
({int? apiId, String? apiHash}) parseTelegramCredentialsFromClipboard(
  String text,
) {
  int? apiId;
  final labeledId = RegExp(
    r'api[_ -]?id[^0-9]{0,12}(\d{5,12})',
    caseSensitive: false,
  ).firstMatch(text);
  if (labeledId != null) apiId = int.tryParse(labeledId.group(1)!);
  if (apiId == null) {
    final trimmed = text.trim();
    // Avoid mistaking a 10+ digit phone number for an API ID.
    if (RegExp(r'^\d{6,9}$').hasMatch(trimmed)) {
      apiId = int.tryParse(trimmed);
    }
  }
  final hashMatch = RegExp(
    r'(?:^|[^0-9a-fA-F])([0-9a-fA-F]{32})(?![0-9a-fA-F])',
  ).firstMatch(text);
  return (apiId: apiId, apiHash: hashMatch?.group(1)?.toLowerCase());
}

Future<bool> _defaultOpenUrl(Uri uri) async {
  try {
    final opened = await const MethodChannel('orbit/share_inbox')
        .invokeMethod<bool>('openUrl', {'url': uri.toString()});
    return opened ?? false;
  } on Object {
    return false;
  }
}

/// Signs the user in to Telegram with their own app credentials, one
/// auth-state step at a time. Credentials are saved only after the state
/// reaches ready. Backing out at any earlier step saves nothing.
class TelegramSignInScreen extends StatefulWidget {
  const TelegramSignInScreen({
    super.key,
    required this.credentialStore,
    this.authFactory,
    this.transportFactory,
    this.supportDirectory,
    this.openUrl,
  });

  final TelegramCredentialStore credentialStore;
  final TelegramAuthFactory? authFactory;
  final TelegramTransportFactory? transportFactory;
  final Directory? supportDirectory;
  final Future<bool> Function(Uri uri)? openUrl;

  @override
  State<TelegramSignInScreen> createState() => _TelegramSignInScreenState();
}

class _TelegramSignInScreenState extends State<TelegramSignInScreen>
    with WidgetsBindingObserver {
  final TextEditingController _apiIdController = TextEditingController();
  final TextEditingController _apiHashController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  String? _autofillNote;
  String? _info;

  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<Map<String, dynamic>>? _routerSubscription;
  Timer? _pollTimer;
  TdlibAuth? _auth;
  UpdateRouter? _router;
  AuthState _authState = const AuthInitial();

  int? _pendingApiId;
  String? _pendingApiHash;
  String? _error;
  var _creatingAuth = false;
  var _completing = false;
  var _authDisposed = false;

  bool get _hasInjectedSeam =>
      widget.authFactory != null || widget.transportFactory != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_fillFromClipboard());
  }

  Future<void> _fillFromClipboard() async {
    if (!mounted || _auth != null) return;
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on Object {
      return;
    }
    if (text == null || text.trim().isEmpty) return;
    final parsed = parseTelegramCredentialsFromClipboard(text);
    if (!mounted) return;
    var filled = false;
    if (parsed.apiId != null && _apiIdController.text.trim().isEmpty) {
      _apiIdController.text = '${parsed.apiId}';
      filled = true;
    }
    if (parsed.apiHash != null && _apiHashController.text.trim().isEmpty) {
      _apiHashController.text = parsed.apiHash!;
      filled = true;
    }
    if (filled) {
      setState(() => _autofillNote = 'Filled from clipboard.');
    }
  }

  Future<void> _openApiPage() async {
    final launcher = widget.openUrl ?? _defaultOpenUrl;
    var opened = false;
    try {
      opened = await launcher(Uri.parse(telegramAppsPageUrl));
    } on Object {
      opened = false;
    }
    if (!mounted || opened) return;
    _setError('Could not open a browser. Visit my.telegram.org/apps');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    unawaited(_disposeAuth());
    _apiIdController.dispose();
    _apiHashController.dispose();
    _phoneController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _disposeAuth() async {
    if (_authDisposed) return;
    _authDisposed = true;
    await _authSubscription?.cancel();
    _authSubscription = null;
    await _routerSubscription?.cancel();
    _routerSubscription = null;
    _router?.close();
    _router = null;
    await _auth?.dispose();
    _auth = null;
  }

  void _goBack() {
    if (_completing) return;
    Navigator.of(context).pop(null);
  }

  void _setError(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _info = null;
    });
  }

  void _showError(Object error) {
    _setError(
      error is TdlibAuthException
          ? error.message
          : 'Telegram could not continue. Try again.',
    );
  }

  Future<void> _submitCredentials() async {
    if (_creatingAuth || _auth != null) return;
    final apiId = int.tryParse(_apiIdController.text.trim());
    if (apiId == null || apiId <= 0) {
      _setError('Enter a valid API ID.');
      return;
    }
    final apiHash = _apiHashController.text.trim();
    if (apiHash.isEmpty) {
      _setError('Enter your API hash.');
      return;
    }
    _pendingApiId = apiId;
    _pendingApiHash = apiHash;
    setState(() {
      _creatingAuth = true;
      _error = null;
    });
    await _createAuth(apiId, apiHash);
    if (mounted) setState(() => _creatingAuth = false);
  }

  Future<void> _createAuth(int apiId, String apiHash) async {
    TdlibTransport? transport;
    try {
      final support = await _resolveSupportDirectory();
      if (!mounted) return;
      transport = widget.transportFactory?.call() ??
          TdJsonTransport(client: TdJsonClient());
      final TdlibAuth auth;
      if (widget.authFactory != null) {
        auth = widget.authFactory!(
          transport: transport,
          apiId: apiId,
          apiHash: apiHash,
          supportDirectory: support,
        );
      } else {
        final keyHex =
            await widget.credentialStore.readOrCreateTdlibDatabaseKeyHex();
        if (!mounted) {
          try {
            transport.close();
          } on Object {
            // Best effort cleanup on a discarded sign-in attempt.
          }
          return;
        }
        auth = _productionAuth(
          transport,
          apiId,
          apiHash,
          support,
          databaseEncryptionKeyBase64: hexToBase64(keyHex),
        );
      }
      _auth = auth;
      _authSubscription = auth.stateChanges.listen(_onAuthState);
      if (widget.authFactory == null && widget.transportFactory == null) {
        // The production router polling already feeds handleUpdate.
      } else {
        _startPolling(transport);
      }
      _onAuthState(auth.state);
    } on Object catch (error) {
      if (_auth == null && transport != null) {
        try {
          transport.close();
        } on Object {
          // Nothing was saved; closing a failed transport is best effort.
        }
      }
      _showError(error);
    }
  }

  Future<Directory> _resolveSupportDirectory() async {
    final injected = widget.supportDirectory;
    if (injected != null) return injected;
    if (_hasInjectedSeam) return Directory.systemTemp;
    return getApplicationSupportDirectory();
  }

  TdlibAuth _productionAuth(
    TdlibTransport transport,
    int apiId,
    String apiHash,
    Directory support, {
    required String databaseEncryptionKeyBase64,
  }) {
    final parameters = telegramTdlibParameters(
      apiId: apiId,
      apiHash: apiHash,
      supportDirectory: support,
      databaseEncryptionKeyBase64: databaseEncryptionKeyBase64,
    );
    Directory(parameters.databaseDirectory).createSync(recursive: true);
    Directory(parameters.filesDirectory).createSync(recursive: true);
    final auth = TdlibAuth(transport: transport, parameters: parameters);
    _router = UpdateRouter.fromTransport(transport);
    _routerSubscription = _router!.updates.listen(auth.handleUpdate);
    return auth;
  }

  void _startPolling(TdlibTransport transport) {
    _pollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final auth = _auth;
      if (auth == null) return;
      final String? raw;
      try {
        raw = transport.receive(timeoutSeconds: 0.05);
      } on Object {
        return;
      }
      if (raw == null) return;
      final Object? decoded;
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        return;
      }
      if (decoded is Map) {
        auth.handleUpdate(Map<String, dynamic>.from(decoded));
      }
    });
  }

  void _onAuthState(AuthState state) {
    if (!mounted) return;
    setState(() {
      _authState = state;
      _error = null;
    });
    if (state is AuthWaitTdlibParameters) {
      try {
        _auth?.startTdlib();
      } on Object catch (error) {
        _showError(error);
      }
    } else if (state is AuthReady) {
      unawaited(_finishReady());
    }
  }

  Future<void> _finishReady() async {
    if (_completing) return;
    final apiId = _pendingApiId;
    final apiHash = _pendingApiHash;
    if (apiId == null || apiHash == null) {
      _setError('Telegram sign-in is missing its app credentials.');
      return;
    }
    _completing = true;
    try {
      await widget.credentialStore.saveCredentials(
        apiId: apiId,
        apiHash: apiHash,
        backend: vaultBackendTelegram,
      );
      // Keep any stored chat id. VaultEnvironment.open reuses it for this
      // account, and with none stored it finds the existing vault channel
      // by trial decryption before provisioning a new one.
    } on Object {
      _completing = false;
      _setError('Could not save your Telegram credentials. Try again.');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      TelegramSignInResult(apiId: apiId, apiHash: apiHash),
    );
  }

  void _submitPhoneNumber() {
    final auth = _auth;
    if (auth == null) return;
    final String normalized;
    try {
      normalized = TdlibAuth.normalizePhoneNumber(_phoneController.text);
    } on Object {
      _setError('Enter your phone number.');
      return;
    }
    try {
      auth.submitPhoneNumber(normalized);
    } on Object catch (error) {
      _showError(error);
    }
  }

  void _submitCode() {
    final auth = _auth;
    if (auth == null) return;
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      _setError('Enter the code Telegram sent.');
      return;
    }
    try {
      auth.submitCode(code);
    } on Object catch (error) {
      _showError(error);
    }
  }

  void _resendCode() {
    final auth = _auth;
    if (auth == null) return;
    try {
      auth.resendCode();
      setState(() {
        _error = null;
        _info = 'Code sent again. Check Telegram.';
      });
    } on Object catch (error) {
      _showError(error);
    }
  }

  void _submitPassword() {
    final auth = _auth;
    if (auth == null) return;
    if (_passwordController.text.isEmpty) {
      _setError('Enter your password.');
      return;
    }
    try {
      auth.submitPassword(_passwordController.text);
    } on Object catch (error) {
      _showError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: orbitOverlayStyle(dark: OrbitColors.isDark),
      child: Theme(
        data: orbitOnboardingTheme(),
        child: Scaffold(
          backgroundColor: OrbitColors.background,
          body: SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: _buildContent(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_auth == null) return _credentialsStep();
    final state = _authState;
    if (state is AuthWaitPhoneNumber) return _phoneStep();
    if (state is AuthWaitCode) return _codeStep();
    if (state is AuthWaitPassword) return _passwordStep(state);
    if (state is AuthWaitOtherDeviceConfirmation) {
      // QR sign-in is out of scope for this pass. The state carries a
      // one-time link this screen deliberately never renders.
      return _messageStep(
        title: 'Sign in another way',
        message: 'QR sign-in is not supported yet. '
            'Go back and sign in with a phone code.',
      );
    }
    if (state is AuthWaitRegistration) {
      return _messageStep(
        title: 'Registration needed',
        message: 'Telegram asked you to register this number. '
            'This version cannot finish registration. Go back and try '
            'another number.',
      );
    }
    if (state is AuthReady) {
      return _waitingStep('Finishing sign-in...');
    }
    if (state is AuthInitial ||
        state is AuthWaitTdlibParameters ||
        state is AuthLoggingOut ||
        state is AuthClosing ||
        state is AuthClosed) {
      if (state is AuthLoggingOut ||
          state is AuthClosing ||
          state is AuthClosed) {
        return _messageStep(
          title: 'Telegram sign-in ended',
          message: 'This sign-in attempt ended. Go back and try again.',
        );
      }
      return _waitingStep('Connecting to Telegram...');
    }
    return _waitingStep('Connecting to Telegram...');
  }

  Widget _credentialsStep() {
    final textTheme = Theme.of(context).textTheme;
    return _stepShell(
      title: 'Sign in with Telegram',
      subtitle: 'Orbit uses the Telegram API to store an encrypted vault in '
          'a channel you own. Orbit is not affiliated with Telegram.',
      children: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('telegram-open-api-page'),
            onPressed: _creatingAuth ? null : _openApiPage,
            icon: const Icon(Icons.open_in_browser, size: 18),
            label: const Text('Open my.telegram.org'),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '1. Sign in in the browser.\n'
          '2. Open API development tools and create an app.\n'
          '3. Copy the API ID, then the API hash. Orbit fills the boxes '
          'when you return.',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        _field(
          key: const ValueKey('telegram-api-id'),
          controller: _apiIdController,
          label: 'API ID',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 12),
        _field(
          key: const ValueKey('telegram-api-hash'),
          controller: _apiHashController,
          label: 'API Hash',
          obscure: true,
        ),
        const SizedBox(height: 8),
        Text(
          _autofillNote ?? 'Get these free at my.telegram.org for your own app',
          key: const ValueKey('telegram-autofill-note'),
          style: textTheme.bodySmall?.copyWith(
            color: _autofillNote == null
                ? OrbitColors.textSecondary
                : OrbitColors.success,
          ),
        ),
      ],
      primaryKey: const ValueKey('telegram-credentials-submit'),
      primaryLabel: 'Continue',
      onPrimary: _creatingAuth ? null : _submitCredentials,
      busy: _creatingAuth,
    );
  }

  Widget _phoneStep() {
    return _stepShell(
      title: 'Enter your phone number',
      subtitle: 'Telegram sends a code to this number.',
      children: [
        _field(
          key: const ValueKey('telegram-phone'),
          controller: _phoneController,
          label: 'Phone number',
          keyboardType: TextInputType.phone,
        ),
      ],
      primaryKey: const ValueKey('telegram-phone-submit'),
      primaryLabel: 'Send code',
      onPrimary: _submitPhoneNumber,
    );
  }

  Widget _codeStep() {
    return _stepShell(
      title: 'Enter the code',
      subtitle: 'Type the code Telegram sent you.',
      children: [
        _field(
          key: const ValueKey('telegram-code'),
          controller: _codeController,
          label: 'Code',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: OrbitSpacing.two),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('telegram-resend-code'),
            onPressed: _resendCode,
            child: const Text('Resend code'),
          ),
        ),
      ],
      primaryKey: const ValueKey('telegram-code-submit'),
      primaryLabel: 'Verify code',
      onPrimary: _submitCode,
    );
  }

  Widget _passwordStep(AuthWaitPassword state) {
    return _stepShell(
      title: 'Enter your password',
      subtitle: state.passwordHint.isEmpty
          ? 'Your account has a two-step password.'
          : 'Hint: ${state.passwordHint}',
      children: [
        _field(
          key: const ValueKey('telegram-password'),
          controller: _passwordController,
          label: 'Password',
          obscure: true,
        ),
      ],
      primaryKey: const ValueKey('telegram-password-submit'),
      primaryLabel: 'Sign in',
      onPrimary: _submitPassword,
    );
  }

  Widget _messageStep({required String title, required String message}) {
    return _stepShell(
      title: title,
      subtitle: message,
      children: const [],
      primaryKey: null,
      primaryLabel: null,
      onPrimary: null,
    );
  }

  Widget _waitingStep(String label) {
    return _stepShell(
      title: 'Sign in with Telegram',
      subtitle: label,
      children: [
        const Center(child: CircularProgressIndicator()),
      ],
      primaryKey: null,
      primaryLabel: null,
      onPrimary: null,
    );
  }

  Widget _stepShell({
    required String title,
    required String subtitle,
    required List<Widget> children,
    required Key? primaryKey,
    required String? primaryLabel,
    required VoidCallback? onPrimary,
    bool busy = false,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style:
              textTheme.bodyLarge?.copyWith(color: OrbitColors.textSecondary),
        ),
        const SizedBox(height: 24),
        ...children,
        if (_info != null) ...[
          const SizedBox(height: OrbitSpacing.two),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              _info!,
              key: const ValueKey('telegram-info'),
              style: textTheme.bodyMedium?.copyWith(
                color: OrbitColors.success,
              ),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              _error!,
              key: const ValueKey('telegram-error'),
              style: textTheme.bodyMedium?.copyWith(color: OrbitColors.danger),
            ),
          ),
        ],
        const SizedBox(height: 24),
        if (primaryLabel != null)
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: primaryKey,
              onPressed: busy ? null : onPrimary,
              child: busy
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 12),
                        Flexible(child: Text('Connecting...')),
                      ],
                    )
                  : Text(primaryLabel, textAlign: TextAlign.center),
            ),
          ),
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('telegram-back'),
          onPressed: _completing ? null : _goBack,
          child: const Text('Back'),
        ),
      ],
    );
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String label,
    bool obscure = false,
    TextInputType? keyboardType,
  }) {
    return TextField(
      key: key,
      controller: controller,
      obscureText: obscure,
      enableSuggestions: false,
      autocorrect: false,
      keyboardType: keyboardType,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(labelText: label),
    );
  }
}
