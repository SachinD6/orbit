import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/onboarding/onboarding_screen.dart';
import 'package:orbit/onboarding/telegram_signin_screen.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';
import 'package:orbit/vault/secret_store.dart';

const _apiHash = 'super-secret-api-hash';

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

/// Transport scripted through phone, code, password, and ready. Each sent
/// request queues the next authorization update; the screen polling loop in
/// the injected path delivers one queued update per tick.
class _ScriptedTransport implements TdlibTransport {
  _ScriptedTransport() {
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

class _Harness {
  final _ScriptedTransport transport = _ScriptedTransport();
  final InMemoryTelegramCredentialStore credentials =
      InMemoryTelegramCredentialStore();
  final Directory support =
      Directory.systemTemp.createTempSync('orbit-telegram-signin-');
  TdlibAuth? auth;
  TelegramSignInResult? result;
  var returned = false;

  TelegramTransportFactory get transportFactory => () => transport;

  TelegramAuthFactory get authFactory => (
          {required transport,
          required apiId,
          required apiHash,
          required supportDirectory}) {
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

  Future<void> disposeDir() async {
    if (support.existsSync()) support.deleteSync(recursive: true);
  }
}

Future<_Harness> _pumpSignIn(
  WidgetTester tester, {
  required InMemoryTelegramCredentialStore credentials,
  _Harness? harness,
}) async {
  final h = harness ?? _Harness();
  tester.view.physicalSize = const Size(600, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(h.disposeDir);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const ValueKey('open-signin'),
            onPressed: () async {
              final result =
                  await Navigator.of(context).push<TelegramSignInResult>(
                MaterialPageRoute<TelegramSignInResult>(
                  builder: (_) => TelegramSignInScreen(
                    credentialStore: credentials,
                    authFactory: h.authFactory,
                    transportFactory: h.transportFactory,
                    supportDirectory: h.support,
                  ),
                ),
              );
              h.result = result;
              h.returned = true;
            },
            child: const Text('Open sign-in'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-signin')));
  await tester.pumpAndSettle();
  return h;
}

Future<void> _stop(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder,
) async {
  for (var i = 0; i < 40 && !tester.any(finder); i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _submitCredentials(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('telegram-api-id')),
    '424242',
  );
  await tester.enterText(
    find.byKey(const ValueKey('telegram-api-hash')),
    _apiHash,
  );
  await tester.tap(find.byKey(const ValueKey('telegram-credentials-submit')));
  await tester.pump();
}

Future<void> _driveToPhone(WidgetTester tester) async {
  await _submitCredentials(tester);
  await _pumpUntil(tester, find.byKey(const ValueKey('telegram-phone')));
}

void _expectNoHashInTextWidgets(WidgetTester tester) {
  for (final widget in tester.widgetList<Text>(find.byType(Text))) {
    expect(widget.data ?? '', isNot(contains(_apiHash)));
  }
}

void main() {
  group('TelegramCredentialStore', () {
    test('round trips credentials and backend under the documented keys',
        () async {
      final store = InMemoryTelegramCredentialStore();
      expect(await store.readCredentials(), isNull);
      expect(await store.readBackend(), isNull);

      await store.saveCredentials(
        apiId: 4242,
        apiHash: _apiHash,
        chatId: '777',
        backend: vaultBackendTelegram,
      );

      expect(store.values.keys.toSet(), {
        telegramApiIdStorageKey,
        telegramApiHashStorageKey,
        telegramChatIdStorageKey,
        telegramBackendStorageKey,
      });
      expect(store.values[telegramApiIdStorageKey], '4242');
      expect(store.values[telegramBackendStorageKey], 'telegram');
      final credentials = await store.readCredentials();
      expect(credentials!.apiId, 4242);
      expect(credentials.apiHash, _apiHash);
      expect(credentials.toString(), isNot(contains(_apiHash)));
      expect(await store.readChatId(), '777');

      expect(
        () => store.saveBackend('carrier-pigeon'),
        throwsArgumentError,
      );
      store.values[telegramBackendStorageKey] = 'bogus';
      expect(await store.readBackend(), isNull);
    });
  });

  testWidgets('scripted sign-in saves credentials only after ready',
      (tester) async {
    final credentials = InMemoryTelegramCredentialStore();
    await credentials.saveChatId('stored-chat');
    final harness = await _pumpSignIn(tester, credentials: credentials);

    expect(
      find.text('Get these free at my.telegram.org for your own app'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('telegram-api-hash')))
          .obscureText,
      isTrue,
    );

    await _driveToPhone(tester);
    expect(
      find.byKey(const ValueKey('telegram-phone')),
      findsOneWidget,
    );
    expect(credentials.values.keys, {telegramChatIdStorageKey});
    _expectNoHashInTextWidgets(tester);
    expect(
      harness.transport.sent.map((request) => request['@type']).toList(),
      ['setTdlibParameters'],
    );
    expect(harness.transport.sent.single['api_id'], 424242);

    await tester.enterText(
      find.byKey(const ValueKey('telegram-phone')),
      '+1 555-123-4567',
    );
    await tester.tap(find.byKey(const ValueKey('telegram-phone-submit')));
    await tester.pump();
    await _pumpUntil(tester, find.byKey(const ValueKey('telegram-code')));
    expect(find.byKey(const ValueKey('telegram-code')), findsOneWidget);
    expect(credentials.values.keys, {telegramChatIdStorageKey});
    expect(harness.transport.sent.last['phone_number'], '+15551234567');

    await tester.enterText(
      find.byKey(const ValueKey('telegram-code')),
      '12345',
    );
    await tester.tap(find.byKey(const ValueKey('telegram-code-submit')));
    await tester.pump();
    await _pumpUntil(tester, find.byKey(const ValueKey('telegram-password')));
    expect(find.byKey(const ValueKey('telegram-password')), findsOneWidget);
    expect(credentials.values.keys, {telegramChatIdStorageKey});
    _expectNoHashInTextWidgets(tester);

    await tester.enterText(
      find.byKey(const ValueKey('telegram-password')),
      'correct horse',
    );
    await tester.tap(find.byKey(const ValueKey('telegram-password-submit')));
    await tester.pump();
    await _pumpUntil(tester, find.byKey(const ValueKey('open-signin')));
    await tester.pumpAndSettle();

    expect(harness.returned, isTrue);
    expect(harness.result, isNotNull);
    expect(harness.result!.apiId, 424242);
    expect(harness.result!.apiHash, _apiHash);
    expect(harness.result.toString(), isNot(contains(_apiHash)));
    expect(credentials.values.keys.toSet(), {
      telegramApiIdStorageKey,
      telegramApiHashStorageKey,
      telegramChatIdStorageKey,
      telegramBackendStorageKey,
    });
    expect(credentials.values[telegramApiIdStorageKey], '424242');
    expect(credentials.values[telegramBackendStorageKey], 'telegram');
    // Ready keeps a stored chat id. The vault opener reuses it, or finds
    // the channel by trial decryption when nothing is stored.
    expect(credentials.values[telegramChatIdStorageKey], 'stored-chat');
    expect(
      harness.transport.sent.map((request) => request['@type']).toList(),
      [
        'setTdlibParameters',
        'setAuthenticationPhoneNumber',
        'checkAuthenticationCode',
        'checkAuthenticationPassword',
      ],
    );

    await _stop(tester);
  });

  testWidgets('backing out before ready saves nothing', (tester) async {
    final credentials = InMemoryTelegramCredentialStore();
    final harness = await _pumpSignIn(tester, credentials: credentials);

    await tester.tap(find.byKey(const ValueKey('telegram-back')));
    await tester.pumpAndSettle();
    expect(harness.returned, isTrue);
    expect(harness.result, isNull);
    expect(credentials.values, isEmpty);
    expect(harness.transport.sent, isEmpty);

    await _pumpSignIn(tester, credentials: credentials, harness: harness);
    await _driveToPhone(tester);
    expect(find.byKey(const ValueKey('telegram-phone')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('telegram-back')));
    await tester.tap(find.byKey(const ValueKey('telegram-back')));
    await tester.pumpAndSettle();
    expect(harness.result, isNull);
    expect(credentials.values, isEmpty);

    await _stop(tester);
  });

  testWidgets('invalid API ID shows an inline error and sends nothing',
      (tester) async {
    final credentials = InMemoryTelegramCredentialStore();
    final harness = await _pumpSignIn(tester, credentials: credentials);

    await tester.enterText(
      find.byKey(const ValueKey('telegram-api-id')),
      'not-a-number',
    );
    await tester.enterText(
      find.byKey(const ValueKey('telegram-api-hash')),
      _apiHash,
    );
    await tester.tap(find.byKey(const ValueKey('telegram-credentials-submit')));
    await tester.pump();

    expect(find.byKey(const ValueKey('telegram-error')), findsOneWidget);
    expect(find.text('Enter a valid API ID.'), findsOneWidget);
    expect(harness.transport.sent, isEmpty);
    expect(credentials.values, isEmpty);

    await _stop(tester);
  });

  testWidgets('a wrong-state submit shows the auth error inline',
      (tester) async {
    final credentials = InMemoryTelegramCredentialStore();
    final harness = await _pumpSignIn(tester, credentials: credentials);
    await _driveToPhone(tester);

    await tester.enterText(
      find.byKey(const ValueKey('telegram-phone')),
      '+15551234567',
    );
    // The state moves on before the already-built phone step is rebuilt.
    harness.auth!.handleUpdate(_waitCodeUpdate());
    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('telegram-phone-submit')),
        )
        .onPressed!();
    await tester.pump();

    expect(find.byKey(const ValueKey('telegram-error')), findsOneWidget);
    expect(find.textContaining('not allowed'), findsOneWidget);
    expect(credentials.values, isEmpty);

    await tester.tap(find.byKey(const ValueKey('telegram-back')));
    await tester.pumpAndSettle();
    await _stop(tester);
  });

  testWidgets('telegram sign-in continues into the phrase ceremony',
      (tester) async {
    final harness = _Harness();
    final credentials = harness.credentials;
    final secretStore = InMemorySecretStore();
    VaultSession? created;
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(harness.disposeDir);

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          secretStore: secretStore,
          onVaultCreated: (session) => created = session,
          telegramCredentialStore: credentials,
          telegramAuthFactory: harness.authFactory,
          telegramTransportFactory: harness.transportFactory,
          supportDirectory: harness.support,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('telegram-sign-in')), findsOneWidget);
    expect(find.text('Sign in with Telegram'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('telegram-sign-in')));
    await tester.tap(find.byKey(const ValueKey('telegram-sign-in')));
    await tester.pumpAndSettle();

    await _driveToPhone(tester);
    await tester.enterText(
      find.byKey(const ValueKey('telegram-phone')),
      '+15551234567',
    );
    await tester.tap(find.byKey(const ValueKey('telegram-phone-submit')));
    await tester.pump();
    await _pumpUntil(tester, find.byKey(const ValueKey('telegram-code')));
    await tester.enterText(
      find.byKey(const ValueKey('telegram-code')),
      '12345',
    );
    await tester.tap(find.byKey(const ValueKey('telegram-code-submit')));
    await tester.pump();
    await _pumpUntil(tester, find.byKey(const ValueKey('telegram-password')));
    await tester.enterText(
      find.byKey(const ValueKey('telegram-password')),
      'correct horse',
    );
    await tester.tap(find.byKey(const ValueKey('telegram-password-submit')));
    await tester.pump();
    await _pumpUntil(
      tester,
      find.byKey(const ValueKey('saved-phrase')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Save your recovery phrase'), findsOneWidget);

    final words = [
      for (var i = 0; i < 24; i++)
        tester.widget<Text>(find.byKey(ValueKey('phrase-word-$i'))).data!,
    ];
    await tester.ensureVisible(find.byKey(const ValueKey('saved-phrase')));
    await tester.tap(find.byKey(const ValueKey('saved-phrase')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      final field = tester.widget<TextField>(
        find.byKey(ValueKey('confirm-word-$i')),
      );
      final position = int.parse(
        RegExp(r'\d+').firstMatch(field.decoration!.labelText!)!.group(0)!,
      );
      await tester.enterText(
        find.byKey(ValueKey('confirm-word-$i')),
        words[position - 1],
      );
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('create-vault-submit')),
    );
    await tester.tap(find.byKey(const ValueKey('create-vault-submit')));
    // The standalone harness keeps onboarding mounted after creation, so
    // its busy spinner never settles. Bounded pumps flush the writes.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(created, isNotNull);
    expect(await secretStore.exists(), isTrue);
    expect(await credentials.readBackend(), vaultBackendTelegram);
    expect((await credentials.readCredentials())!.apiId, 424242);
    expect(await credentials.readChatId(), isNull);

    await _stop(tester);
  });
}
