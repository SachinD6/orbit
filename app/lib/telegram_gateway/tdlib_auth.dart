import 'dart:async';
import 'dart:convert';

/// Boundary between the authorization state machine and whatever moves JSON
/// to and from TDLib. The receive loop belongs to the transport owner.
abstract class TdlibTransport {
  void send(String request);

  String? receive({double timeoutSeconds = 1.0});

  String? execute(String request);

  void close();
}

/// Values for `setTdlibParameters`. [databaseEncryptionKey] is the
/// base64-encoded `bytes` value TDLib expects, not the raw key.
class TdlibParameters {
  const TdlibParameters({
    required this.apiId,
    required this.apiHash,
    required this.databaseDirectory,
    required this.filesDirectory,
    required this.databaseEncryptionKey,
    this.useTestDc = false,
    this.useFileDatabase = false,
    this.useChatInfoDatabase = false,
    this.useMessageDatabase = false,
    this.useSecretChats = false,
    this.systemLanguageCode = 'en',
    this.deviceModel = 'Orbit',
    this.systemVersion = '',
    this.applicationVersion = '1.0.0',
  });

  final int apiId;
  final String apiHash;
  final String databaseDirectory;
  final String filesDirectory;
  final String databaseEncryptionKey;
  final bool useTestDc;
  final bool useFileDatabase;
  final bool useChatInfoDatabase;
  final bool useMessageDatabase;
  final bool useSecretChats;
  final String systemLanguageCode;
  final String deviceModel;
  final String systemVersion;
  final String applicationVersion;

  Map<String, Object?> toJson() => {
        '@type': 'setTdlibParameters',
        'use_test_dc': useTestDc,
        'database_directory': databaseDirectory,
        'files_directory': filesDirectory,
        'database_encryption_key': databaseEncryptionKey,
        'use_file_database': useFileDatabase,
        'use_chat_info_database': useChatInfoDatabase,
        'use_message_database': useMessageDatabase,
        'use_secret_chats': useSecretChats,
        'api_id': apiId,
        'api_hash': apiHash,
        'system_language_code': systemLanguageCode,
        'device_model': deviceModel,
        'system_version': systemVersion,
        'application_version': applicationVersion,
      };

  @override
  String toString() => 'TdlibParameters(apiId: $apiId, '
      'apiHash: <redacted>, databaseEncryptionKey: <redacted>)';
}

/// Thrown when a request is not allowed in the current state, when input
/// cannot be normalized, or when the instance was already disposed.
class TdlibAuthException implements Exception {
  const TdlibAuthException(this.message, {this.state});

  final String message;
  final AuthState? state;

  @override
  String toString() => 'TdlibAuthException: $message';
}

/// TDLib authorization states this client handles. Payloads are parsed at the
/// update boundary, so impossible combinations cannot be built here.
sealed class AuthState {
  const AuthState();
}

/// No authorization update has arrived yet.
final class AuthInitial extends AuthState {
  const AuthInitial();

  @override
  String toString() => 'AuthInitial';
}

final class AuthWaitTdlibParameters extends AuthState {
  const AuthWaitTdlibParameters();

  @override
  String toString() => 'AuthWaitTdlibParameters';
}

final class AuthWaitPhoneNumber extends AuthState {
  const AuthWaitPhoneNumber();

  @override
  String toString() => 'AuthWaitPhoneNumber';
}

final class AuthWaitCode extends AuthState {
  const AuthWaitCode(this.codeInfo);

  final TdlibCodeInfo codeInfo;

  @override
  String toString() => 'AuthWaitCode($codeInfo)';
}

final class AuthWaitPassword extends AuthState {
  const AuthWaitPassword({
    required this.passwordHint,
    required this.hasRecoveryEmailAddress,
    required this.recoveryEmailAddressPattern,
  });

  final String passwordHint;
  final bool hasRecoveryEmailAddress;
  final String recoveryEmailAddressPattern;

  @override
  String toString() => 'AuthWaitPassword('
      'hasRecoveryEmailAddress: $hasRecoveryEmailAddress)';
}

final class AuthWaitRegistration extends AuthState {
  const AuthWaitRegistration(this.termsOfService);

  final TdlibTermsOfService? termsOfService;

  @override
  String toString() =>
      'AuthWaitRegistration(hasTerms: ${termsOfService != null})';
}

final class AuthWaitOtherDeviceConfirmation extends AuthState {
  const AuthWaitOtherDeviceConfirmation({
    required this.link,
    required this.revision,
  });

  /// tg:// link to render as a QR code. It grants login, so it never reaches
  /// [toString].
  final String link;

  /// Starts at 1 and increases on every rotation while this state is active.
  final int revision;

  @override
  String toString() =>
      'AuthWaitOtherDeviceConfirmation(revision: $revision, link: <redacted>)';
}

final class AuthReady extends AuthState {
  const AuthReady();

  @override
  String toString() => 'AuthReady';
}

final class AuthLoggingOut extends AuthState {
  const AuthLoggingOut();

  @override
  String toString() => 'AuthLoggingOut';
}

final class AuthClosing extends AuthState {
  const AuthClosing();

  @override
  String toString() => 'AuthClosing';
}

final class AuthClosed extends AuthState {
  const AuthClosed();

  @override
  String toString() => 'AuthClosed';
}

class TdlibCodeInfo {
  const TdlibCodeInfo({
    required this.phoneNumber,
    required this.codeType,
    required this.timeoutSeconds,
    this.codeLength,
    this.nextCodeType,
  });

  final String phoneNumber;
  final String codeType;
  final int? codeLength;
  final String? nextCodeType;
  final int timeoutSeconds;

  @override
  String toString() {
    return 'TdlibCodeInfo(codeType: $codeType, codeLength: $codeLength, '
        'nextCodeType: $nextCodeType, timeoutSeconds: $timeoutSeconds)';
  }
}

class TdlibTermsOfService {
  const TdlibTermsOfService({
    required this.text,
    required this.minUserAge,
    required this.showPopup,
  });

  final String text;
  final int minUserAge;
  final bool showPopup;
}

enum TdlibConnectionState {
  waitingForNetwork,
  connecting,
  updating,
  ready,
  unknown,
}

class TdlibAuth {
  TdlibAuth({
    required TdlibTransport transport,
    required TdlibParameters parameters,
  })  : _transport = transport,
        _parameters = parameters;

  static const JsonCodec _codec = JsonCodec();
  static const Map<String, Object?> _phoneSettings = {
    '@type': 'phoneNumberAuthenticationSettings',
    'allow_flash_call': false,
    'is_current_phone_number': false,
    'allow_sms_retriever_api': false,
  };

  final TdlibTransport _transport;
  final TdlibParameters _parameters;
  final StreamController<AuthState> _stateChanges =
      StreamController<AuthState>.broadcast(sync: true);

  AuthState _state = const AuthInitial();
  TdlibConnectionState _connection = TdlibConnectionState.unknown;
  bool _disposed = false;

  AuthState get state => _state;

  TdlibConnectionState get connectionState => _connection;

  bool get isAuthenticated => _state is AuthReady;

  Stream<AuthState> get stateChanges => _stateChanges.stream;

  /// Feeds one decoded TDLib update. Other update types are ignored.
  void handleUpdate(Map<String, dynamic> update) {
    if (_disposed) return;
    switch (update['@type']) {
      case 'updateAuthorizationState':
        final raw = _asMap(update['authorization_state']);
        if (raw != null) _applyAuthorizationState(raw);
      case 'updateConnectionState':
        final raw = _asMap(update['state']);
        _connection = _connectionFromType(raw?['@type']);
    }
  }

  /// Sends setTdlibParameters. Only valid in [AuthWaitTdlibParameters].
  void startTdlib() {
    _require<AuthWaitTdlibParameters>('startTdlib');
    _send(_parameters.toJson());
  }

  void submitPhoneNumber(String phoneNumber) {
    _require<AuthWaitPhoneNumber>('submitPhoneNumber');
    _send({
      '@type': 'setAuthenticationPhoneNumber',
      'phone_number': normalizePhoneNumber(phoneNumber),
      'settings': _phoneSettings,
    });
  }

  void submitCode(String code) {
    _require<AuthWaitCode>('submitCode');
    _send({'@type': 'checkAuthenticationCode', 'code': code});
  }

  void resendCode() {
    _require<AuthWaitCode>('resendCode');
    _send({
      '@type': 'resendAuthenticationCode',
      'reason': const {'@type': 'resendCodeReasonUserRequest'},
    });
  }

  void submitPassword(String password) {
    _require<AuthWaitPassword>('submitPassword');
    _send({'@type': 'checkAuthenticationPassword', 'password': password});
  }

  void requestPasswordRecovery() {
    _require<AuthWaitPassword>('requestPasswordRecovery');
    _send(const {'@type': 'requestAuthenticationPasswordRecovery'});
  }

  void submitRecoveryCode(String recoveryCode) {
    _require<AuthWaitPassword>('submitRecoveryCode');
    _send({
      '@type': 'checkAuthenticationPasswordRecoveryCode',
      'recovery_code': recoveryCode,
    });
  }

  void register(
    String firstName,
    String lastName, {
    bool disableNotification = false,
  }) {
    _require<AuthWaitRegistration>('register');
    _send({
      '@type': 'registerUser',
      'first_name': firstName,
      'last_name': lastName,
      'disable_notification': disableNotification,
    });
  }

  void requestQrLogin() {
    _require<AuthWaitPhoneNumber>('requestQrLogin');
    _send(const {
      '@type': 'requestQrCodeAuthentication',
      'other_user_ids': <int>[],
    });
  }

  /// TDLib allows logOut before initialization and until it starts closing.
  void logOut() {
    _checkAlive('logOut');
    if (_state is AuthClosing || _state is AuthClosed) {
      throw TdlibAuthException('logOut is not allowed in $_state',
          state: _state);
    }
    _send(const {'@type': 'logOut'});
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      _transport.close();
    } finally {
      await _stateChanges.close();
    }
  }

  /// Keeps a leading plus and strips spaces and dashes. TDLib validates the
  /// digits, so only an empty result is rejected here.
  static String normalizePhoneNumber(String input) {
    final normalized = input.replaceAll(' ', '').replaceAll('-', '');
    if (normalized.isEmpty) {
      throw const TdlibAuthException(
        'Phone number is empty after normalization',
      );
    }
    return normalized;
  }

  @override
  String toString() => 'TdlibAuth(state: $_state, connection: $_connection)';

  void _applyAuthorizationState(Map<String, dynamic> raw) {
    AuthState? next;
    switch (raw['@type']) {
      case 'authorizationStateWaitTdlibParameters':
        next = const AuthWaitTdlibParameters();
      case 'authorizationStateWaitPhoneNumber':
        next = const AuthWaitPhoneNumber();
      case 'authorizationStateWaitCode':
        next = AuthWaitCode(_parseCodeInfo(raw['code_info']));
      case 'authorizationStateWaitPassword':
        next = AuthWaitPassword(
          passwordHint: _string(raw['password_hint']),
          hasRecoveryEmailAddress: _bool(raw['has_recovery_email_address']),
          recoveryEmailAddressPattern:
              _string(raw['recovery_email_address_pattern']),
        );
      case 'authorizationStateWaitRegistration':
        next = AuthWaitRegistration(_parseTerms(raw['terms_of_service']));
      case 'authorizationStateWaitOtherDeviceConfirmation':
        final previous = _state;
        next = AuthWaitOtherDeviceConfirmation(
          link: _string(raw['link']),
          revision: previous is AuthWaitOtherDeviceConfirmation
              ? previous.revision + 1
              : 1,
        );
      case 'authorizationStateReady':
        next = const AuthReady();
      case 'authorizationStateLoggingOut':
        next = const AuthLoggingOut();
      case 'authorizationStateClosing':
        next = const AuthClosing();
      case 'authorizationStateClosed':
        next = const AuthClosed();
    }
    if (next != null) {
      _state = next;
      _stateChanges.add(next);
    }
  }

  void _send(Map<String, Object?> request) {
    _transport.send(_codec.encode(request));
  }

  void _require<T extends AuthState>(String operation) {
    _checkAlive(operation);
    if (_state is! T) {
      throw TdlibAuthException(
        '$operation is not allowed in $_state',
        state: _state,
      );
    }
  }

  void _checkAlive(String operation) {
    if (_disposed) {
      throw TdlibAuthException('$operation called after dispose');
    }
  }
}

TdlibConnectionState _connectionFromType(Object? type) {
  switch (type) {
    case 'connectionStateWaitingForNetwork':
      return TdlibConnectionState.waitingForNetwork;
    case 'connectionStateConnecting':
    case 'connectionStateConnectingToProxy':
      return TdlibConnectionState.connecting;
    case 'connectionStateUpdating':
      return TdlibConnectionState.updating;
    case 'connectionStateReady':
      return TdlibConnectionState.ready;
    default:
      return TdlibConnectionState.unknown;
  }
}

TdlibCodeInfo _parseCodeInfo(Object? raw) {
  final info = _asMap(raw) ?? const <String, dynamic>{};
  final type = _asMap(info['type']);
  final nextType = _asMap(info['next_type']);
  final typeName = type?['@type'];
  final nextTypeName = nextType?['@type'];
  return TdlibCodeInfo(
    phoneNumber: _string(info['phone_number']),
    codeType: typeName is String ? typeName : '',
    codeLength: type?['length'] is int ? type!['length'] as int : null,
    nextCodeType: nextTypeName is String ? nextTypeName : null,
    timeoutSeconds: _int(info['timeout']),
  );
}

TdlibTermsOfService? _parseTerms(Object? raw) {
  final terms = _asMap(raw);
  if (terms == null) return null;
  final text = _asMap(terms['text']);
  return TdlibTermsOfService(
    text: _string(text?['text']),
    minUserAge: _int(terms['min_user_age']),
    showPopup: _bool(terms['show_popup']),
  );
}

Map<String, dynamic>? _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

String _string(Object? value) => value is String ? value : '';

int _int(Object? value) => value is int ? value : 0;

bool _bool(Object? value) => value is bool ? value : false;
