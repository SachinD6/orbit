import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/onboarding/telegram_signin_screen.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';
import 'package:orbit/vault/secret_store.dart';

const testTelegramApiId = 424242;
const testTelegramApiHash = 'super-secret-api-hash';

Map<String, dynamic> _authUpdate(String stateType) => {
      '@type': 'updateAuthorizationState',
      'authorization_state': {'@type': stateType},
    };

Map<String, dynamic> _waitCodeUpdate() => {
      '@type': 'updateAuthorizationState',
      'authorization_state': {
        '@type': 'authorizationStateWaitCode',
        'code_info': {
          '@type': 'authenticationCodeInfo',
          'phone_number': '+15551234567',
          'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
          'timeout': 60,
        },
      },
    };

Map<String, dynamic> _waitPasswordUpdate() => {
      '@type': 'updateAuthorizationState',
      'authorization_state': {
        '@type': 'authorizationStateWaitPassword',
        'password_hint': 'pet name',
        'has_recovery_email_address': false,
        'recovery_email_address_pattern': '',
      },
    };

class ScriptedTelegramTransport implements TdlibTransport {
  ScriptedTelegramTransport() {
    _incoming
        .add(jsonEncode(_authUpdate('authorizationStateWaitTdlibParameters')));
  }

  final List<Map<String, dynamic>> sent = [];
  final List<String> _incoming = [];
  var closed = false;

  @override
  void send(String request) {
    final decoded = jsonDecode(request) as Map<String, dynamic>;
    sent.add(decoded);
    switch (decoded['@type']) {
      case 'setTdlibParameters':
        _enqueue(_authUpdate('authorizationStateWaitPhoneNumber'));
      case 'setAuthenticationPhoneNumber':
        _enqueue(_waitCodeUpdate());
      case 'checkAuthenticationCode':
        _enqueue(_waitPasswordUpdate());
      case 'checkAuthenticationPassword':
        _enqueue(_authUpdate('authorizationStateReady'));
    }
  }

  void _enqueue(Map<String, dynamic> update) {
    _incoming.add(jsonEncode(update));
  }

  @override
  String? receive({double timeoutSeconds = 1.0}) =>
      _incoming.isEmpty ? null : _incoming.removeAt(0);

  @override
  String? execute(String request) => null;

  @override
  void close() => closed = true;
}

class TelegramSignInHarness {
  final transport = ScriptedTelegramTransport();
  final credentials = InMemoryTelegramCredentialStore();
  final Directory support =
      Directory.systemTemp.createTempSync('orbit-tg-harness-');
  TdlibAuth? auth;
  int? requestedApiId;
  String? requestedApiHash;

  TelegramTransportFactory get transportFactory => () => transport;

  TelegramAuthFactory get authFactory => ({
        required transport,
        required apiId,
        required apiHash,
        required supportDirectory,
      }) {
        requestedApiId = apiId;
        requestedApiHash = apiHash;
        final created = TdlibAuth(
          transport: transport,
          parameters: TdlibParameters(
            apiId: apiId,
            apiHash: apiHash,
            databaseDirectory: supportDirectory.path,
            filesDirectory: supportDirectory.path,
            databaseEncryptionKey: '',
          ),
        );
        auth = created;
        return created;
      };

  Future<void> dispose() async {
    if (support.existsSync()) support.deleteSync(recursive: true);
  }
}

Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int polls = 40,
}) async {
  for (var i = 0; i < polls && !tester.any(finder); i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> driveTelegramSignIn(
  WidgetTester tester, {
  bool settle = true,
}) async {
  if (find.byKey(const ValueKey('telegram-api-id')).evaluate().isNotEmpty) {
    await tester.enterText(
      find.byKey(const ValueKey('telegram-api-id')),
      '$testTelegramApiId',
    );
    await tester.enterText(
      find.byKey(const ValueKey('telegram-api-hash')),
      testTelegramApiHash,
    );
    await tester.tap(find.byKey(const ValueKey('telegram-credentials-submit')));
    await tester.pump();
  }
  await pumpUntilFound(tester, find.byKey(const ValueKey('telegram-phone')));
  await tester.enterText(
    find.byKey(const ValueKey('telegram-phone')),
    '+15551234567',
  );
  await tester.tap(find.byKey(const ValueKey('telegram-phone-submit')));
  await tester.pump();
  await pumpUntilFound(tester, find.byKey(const ValueKey('telegram-code')));
  await tester.enterText(
    find.byKey(const ValueKey('telegram-code')),
    '12345',
  );
  await tester.tap(find.byKey(const ValueKey('telegram-code-submit')));
  await tester.pump();
  await pumpUntilFound(tester, find.byKey(const ValueKey('telegram-password')));
  await tester.enterText(
    find.byKey(const ValueKey('telegram-password')),
    'correct horse',
  );
  await tester.tap(find.byKey(const ValueKey('telegram-password-submit')));
  await tester.pump();
  for (var i = 0;
      i < 40 && tester.any(find.byKey(const ValueKey('telegram-password')));
      i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 300));
  }
}
