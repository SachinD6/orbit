import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';

class _FakeTransport implements TdlibTransport {
  final List<String> sent = [];
  final List<String> incoming = [];
  bool closed = false;

  @override
  void send(String request) => sent.add(request);

  @override
  String? receive({double timeoutSeconds = 1.0}) =>
      incoming.isEmpty ? null : incoming.removeAt(0);

  @override
  String? execute(String request) => null;

  @override
  void close() => closed = true;

  Map<String, dynamic> get last =>
      jsonDecode(sent.last) as Map<String, dynamic>;
}

const _parameters = TdlibParameters(
  apiId: 4242,
  apiHash: 'api-hash-secret',
  databaseDirectory: '/tmp/orbit/db',
  filesDirectory: '/tmp/orbit/files',
  databaseEncryptionKey: 'db-key-secret',
  useFileDatabase: true,
  useChatInfoDatabase: true,
  useMessageDatabase: true,
);

TdlibAuth _auth(_FakeTransport transport) =>
    TdlibAuth(transport: transport, parameters: _parameters);

void _emit(TdlibAuth auth, Map<String, dynamic> state) {
  auth.handleUpdate({
    '@type': 'updateAuthorizationState',
    'authorization_state': state,
  });
}

void _emitSimple(TdlibAuth auth, String type) {
  _emit(auth, {'@type': type});
}

void _emitConnection(TdlibAuth auth, String type) {
  auth.handleUpdate({
    '@type': 'updateConnectionState',
    'state': {'@type': type},
  });
}

void main() {
  test('phone flow sends each request once and ends authenticated', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    expect(auth.state, isA<AuthInitial>());
    expect(auth.isAuthenticated, isFalse);

    _emitSimple(auth, 'authorizationStateWaitTdlibParameters');
    expect(auth.state, isA<AuthWaitTdlibParameters>());
    auth.startTdlib();
    expect(transport.sent, hasLength(1));
    expect(transport.last, {
      '@type': 'setTdlibParameters',
      'use_test_dc': false,
      'database_directory': '/tmp/orbit/db',
      'files_directory': '/tmp/orbit/files',
      'database_encryption_key': 'db-key-secret',
      'use_file_database': true,
      'use_chat_info_database': true,
      'use_message_database': true,
      'use_secret_chats': false,
      'api_id': 4242,
      'api_hash': 'api-hash-secret',
      'system_language_code': 'en',
      'device_model': 'Orbit',
      'system_version': '',
      'application_version': '1.0.0',
    });

    _emitSimple(auth, 'authorizationStateWaitPhoneNumber');
    auth.submitPhoneNumber('+1 555-123-4567');
    expect(transport.last['@type'], 'setAuthenticationPhoneNumber');
    expect(transport.last['phone_number'], '+15551234567');
    final settings = transport.last['settings'] as Map<String, dynamic>;
    expect(settings['@type'], 'phoneNumberAuthenticationSettings');
    expect(settings['allow_flash_call'], isFalse);

    _emit(auth, {
      '@type': 'authorizationStateWaitCode',
      'code_info': {
        '@type': 'authenticationCodeInfo',
        'phone_number': '15551234567',
        'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
        'next_type': null,
        'timeout': 60,
      },
    });
    final waitCode = auth.state as AuthWaitCode;
    expect(waitCode.codeInfo.codeType, 'authenticationCodeTypeSms');
    expect(waitCode.codeInfo.codeLength, 5);
    expect(waitCode.codeInfo.timeoutSeconds, 60);
    expect(waitCode.codeInfo.nextCodeType, isNull);

    auth.submitCode('12345');
    expect(transport.last, {
      '@type': 'checkAuthenticationCode',
      'code': '12345',
    });

    _emit(auth, {
      '@type': 'authorizationStateWaitPassword',
      'password_hint': 'pet name',
      'has_recovery_email_address': true,
      'has_passport_data': false,
      'recovery_email_address_pattern': 'a***@example.com',
    });
    final waitPassword = auth.state as AuthWaitPassword;
    expect(waitPassword.passwordHint, 'pet name');
    expect(waitPassword.hasRecoveryEmailAddress, isTrue);
    expect(waitPassword.recoveryEmailAddressPattern, 'a***@example.com');

    auth.submitPassword('correct horse');
    expect(transport.last, {
      '@type': 'checkAuthenticationPassword',
      'password': 'correct horse',
    });

    _emitSimple(auth, 'authorizationStateReady');
    expect(auth.state, isA<AuthReady>());
    expect(auth.isAuthenticated, isTrue);
    expect(transport.sent, hasLength(4));
  });

  test('wrong-state calls throw and send nothing', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);
    final calls = <void Function()>[
      auth.startTdlib,
      () => auth.submitPhoneNumber('+15551234567'),
      () => auth.submitCode('12345'),
      auth.resendCode,
      () => auth.submitPassword('password'),
      auth.requestPasswordRecovery,
      () => auth.submitRecoveryCode('12345'),
      () => auth.register('Ada', 'Lovelace'),
      auth.requestQrLogin,
    ];

    for (final call in calls) {
      expect(call, throwsA(isA<TdlibAuthException>()));
    }
    expect(transport.sent, isEmpty);

    _emitSimple(auth, 'authorizationStateWaitPhoneNumber');
    expect(auth.startTdlib, throwsA(isA<TdlibAuthException>()));
    expect(() => auth.submitCode('12345'), throwsA(isA<TdlibAuthException>()));
    expect(
      () => auth.submitPassword('password'),
      throwsA(isA<TdlibAuthException>()),
    );
    expect(
      () => auth.register('Ada', 'Lovelace'),
      throwsA(isA<TdlibAuthException>()),
    );
    expect(transport.sent, isEmpty);
  });

  test('resendCode sends the user-request reason', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    _emit(auth, {
      '@type': 'authorizationStateWaitCode',
      'code_info': {
        '@type': 'authenticationCodeInfo',
        'phone_number': '15551234567',
        'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
        'next_type': {'@type': 'authenticationCodeTypeCall', 'length': 4},
        'timeout': 60,
      },
    });
    expect(
      (auth.state as AuthWaitCode).codeInfo.nextCodeType,
      'authenticationCodeTypeCall',
    );

    auth.resendCode();
    expect(transport.last, {
      '@type': 'resendAuthenticationCode',
      'reason': {'@type': 'resendCodeReasonUserRequest'},
    });
    expect(transport.sent, hasLength(1));
  });

  test('QR login sends the request and rotates the link revision', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    _emitSimple(auth, 'authorizationStateWaitPhoneNumber');
    auth.requestQrLogin();
    expect(transport.last, {
      '@type': 'requestQrCodeAuthentication',
      'other_user_ids': <int>[],
    });

    _emit(auth, {
      '@type': 'authorizationStateWaitOtherDeviceConfirmation',
      'link': 'tg://login?token=first',
    });
    var state = auth.state as AuthWaitOtherDeviceConfirmation;
    expect(state.link, 'tg://login?token=first');
    expect(state.revision, 1);
    expect(auth.isAuthenticated, isFalse);

    _emit(auth, {
      '@type': 'authorizationStateWaitOtherDeviceConfirmation',
      'link': 'tg://login?token=second',
    });
    state = auth.state as AuthWaitOtherDeviceConfirmation;
    expect(state.link, 'tg://login?token=second');
    expect(state.revision, 2);
    expect(transport.sent, hasLength(1));
  });

  test('registration exposes terms and sends registerUser', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    _emitSimple(auth, 'authorizationStateWaitRegistration');
    expect((auth.state as AuthWaitRegistration).termsOfService, isNull);

    _emit(auth, {
      '@type': 'authorizationStateWaitRegistration',
      'terms_of_service': {
        '@type': 'termsOfService',
        'text': {
          '@type': 'formattedText',
          'text': 'Be kind to one another.',
          'entities': <Object>[],
        },
        'min_user_age': 16,
        'show_popup': true,
      },
    });
    final state = auth.state as AuthWaitRegistration;
    expect(state.termsOfService?.text, 'Be kind to one another.');
    expect(state.termsOfService?.minUserAge, 16);
    expect(state.termsOfService?.showPopup, isTrue);

    auth.register('Ada', 'Lovelace', disableNotification: true);
    expect(transport.last, {
      '@type': 'registerUser',
      'first_name': 'Ada',
      'last_name': 'Lovelace',
      'disable_notification': true,
    });
  });

  test('2FA recovery sends both documented requests', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    _emit(auth, {
      '@type': 'authorizationStateWaitPassword',
      'password_hint': 'hint',
      'has_recovery_email_address': true,
      'has_passport_data': false,
      'recovery_email_address_pattern': 'a***@example.com',
    });

    auth.requestPasswordRecovery();
    expect(transport.last, {'@type': 'requestAuthenticationPasswordRecovery'});

    auth.submitRecoveryCode('123456');
    expect(transport.last, {
      '@type': 'checkAuthenticationPasswordRecoveryCode',
      'recovery_code': '123456',
    });
    expect(transport.sent, hasLength(2));
  });

  test('secrets never reach toString', () {
    final transport = _FakeTransport();
    const params = TdlibParameters(
      apiId: 1,
      apiHash: 'hash-secret-xyz',
      databaseDirectory: '/tmp/db',
      filesDirectory: '/tmp/files',
      databaseEncryptionKey: 'key-secret-xyz',
    );
    final auth = TdlibAuth(transport: transport, parameters: params);

    expect(params.toString(), isNot(contains('hash-secret-xyz')));
    expect(params.toString(), isNot(contains('key-secret-xyz')));
    expect(auth.toString(), isNot(contains('hash-secret-xyz')));
    expect(auth.toString(), isNot(contains('key-secret-xyz')));

    _emit(auth, {
      '@type': 'authorizationStateWaitPassword',
      'password_hint': 'password-secret-xyz',
      'has_recovery_email_address': true,
      'recovery_email_address_pattern': 'a***@example.com',
    });
    auth.submitPassword('password-secret-xyz');
    expect(auth.state.toString(), isNot(contains('password-secret-xyz')));
    expect(auth.toString(), isNot(contains('password-secret-xyz')));

    _emit(auth, {
      '@type': 'authorizationStateWaitCode',
      'code_info': {
        '@type': 'authenticationCodeInfo',
        'phone_number': '15551234567',
        'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
        'timeout': 60,
      },
    });
    auth.submitCode('code-secret-xyz');
    expect(auth.state.toString(), isNot(contains('code-secret-xyz')));

    _emit(auth, {
      '@type': 'authorizationStateWaitOtherDeviceConfirmation',
      'link': 'tg://login?token=qr-secret-xyz',
    });
    expect(auth.state.toString(), isNot(contains('qr-secret-xyz')));
  });

  test('normalizePhoneNumber keeps the plus and strips spaces and dashes', () {
    expect(TdlibAuth.normalizePhoneNumber('+1 555-123-4567'), '+15551234567');
    expect(TdlibAuth.normalizePhoneNumber(' +49-30-1234 '), '+49301234');
    expect(TdlibAuth.normalizePhoneNumber('555 123 4567'), '5551234567');
    expect(
      () => TdlibAuth.normalizePhoneNumber(' - - '),
      throwsA(isA<TdlibAuthException>()),
    );
    expect(
      () => TdlibAuth.normalizePhoneNumber(''),
      throwsA(isA<TdlibAuthException>()),
    );
  });

  test('logOut sends once and terminal states surface', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    _emitSimple(auth, 'authorizationStateReady');
    auth.logOut();
    expect(transport.last, {'@type': 'logOut'});

    _emitSimple(auth, 'authorizationStateLoggingOut');
    expect(auth.state, isA<AuthLoggingOut>());
    _emitSimple(auth, 'authorizationStateClosing');
    expect(auth.state, isA<AuthClosing>());
    _emitSimple(auth, 'authorizationStateClosed');
    expect(auth.state, isA<AuthClosed>());
    expect(auth.isAuthenticated, isFalse);

    expect(auth.logOut, throwsA(isA<TdlibAuthException>()));
    expect(
      () => auth.submitPhoneNumber('+15551234567'),
      throwsA(isA<TdlibAuthException>()),
    );
    expect(transport.sent, hasLength(1));
  });

  test('connection state is tracked separately from authorization', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    expect(auth.connectionState, TdlibConnectionState.unknown);
    _emitConnection(auth, 'connectionStateWaitingForNetwork');
    expect(auth.connectionState, TdlibConnectionState.waitingForNetwork);
    _emitConnection(auth, 'connectionStateConnecting');
    expect(auth.connectionState, TdlibConnectionState.connecting);
    _emitConnection(auth, 'connectionStateConnectingToProxy');
    expect(auth.connectionState, TdlibConnectionState.connecting);
    _emitConnection(auth, 'connectionStateUpdating');
    expect(auth.connectionState, TdlibConnectionState.updating);
    _emitConnection(auth, 'connectionStateReady');
    expect(auth.connectionState, TdlibConnectionState.ready);
    _emitConnection(auth, 'connectionStateNewInFuture');
    expect(auth.connectionState, TdlibConnectionState.unknown);
    expect(auth.state, isA<AuthInitial>());
    expect(transport.sent, isEmpty);
  });

  test('state changes stream emits every authorization transition', () async {
    final transport = _FakeTransport();
    final auth = _auth(transport);
    final states = <AuthState>[];
    final subscription = auth.stateChanges.listen(states.add);

    _emitSimple(auth, 'authorizationStateWaitTdlibParameters');
    _emitSimple(auth, 'authorizationStateWaitPhoneNumber');
    _emit(auth, {
      '@type': 'authorizationStateWaitOtherDeviceConfirmation',
      'link': 'tg://login?token=first',
    });
    _emit(auth, {
      '@type': 'authorizationStateWaitOtherDeviceConfirmation',
      'link': 'tg://login?token=second',
    });

    expect(states, hasLength(4));
    expect(states[0], isA<AuthWaitTdlibParameters>());
    expect(states[1], isA<AuthWaitPhoneNumber>());
    expect((states[2] as AuthWaitOtherDeviceConfirmation).revision, 1);
    expect((states[3] as AuthWaitOtherDeviceConfirmation).revision, 2);
    await subscription.cancel();
  });

  test('unknown updates and unlisted authorization states are ignored', () {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    _emitSimple(auth, 'authorizationStateWaitPhoneNumber');
    auth.handleUpdate({'@type': 'updateSomethingNew'});
    _emitSimple(auth, 'authorizationStateWaitEmailAddress');
    _emitSimple(auth, 'authorizationStateWaitPremiumPurchase');

    expect(auth.state, isA<AuthWaitPhoneNumber>());
    expect(transport.sent, isEmpty);
  });

  test('dispose closes the transport and rejects later calls', () async {
    final transport = _FakeTransport();
    final auth = _auth(transport);

    await auth.dispose();
    expect(transport.closed, isTrue);
    expect(auth.startTdlib, throwsA(isA<TdlibAuthException>()));

    await auth.dispose();
    _emitSimple(auth, 'authorizationStateReady');
    expect(auth.state, isA<AuthInitial>());
  });
}
