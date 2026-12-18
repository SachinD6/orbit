import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/vault/recovery_phrase.dart';
import 'package:orbit/vault/secret_store.dart';

void main() {
  test('vault id is derived, stable, and unavailable after lock', () {
    final source = generateMasterKey(random: Random(12));
    final first = VaultSession.fromMasterKey(source);
    final second = VaultSession.fromMasterKey(
      Uint8List.fromList(source),
    );
    expect(first.vaultId, second.vaultId);
    expect(first.vaultId, hasLength(32));
    first.lock();
    expect(() => first.vaultId, throwsA(isA<VaultLockedError>()));
  });

  test('in-memory store round trips, copies, and deletes', () async {
    final store = InMemorySecretStore();
    expect(await store.exists(), isFalse);
    expect(await store.readMasterKey(), isNull);

    final key = generateMasterKey(random: Random(3));
    await store.writeMasterKey(key);
    expect(await store.exists(), isTrue);
    final read = await store.readMasterKey();
    expect(read, key);

    read![0] ^= 0xff;
    expect(await store.readMasterKey(), key);

    await store.deleteMasterKey();
    expect(await store.exists(), isFalse);
    expect(await store.readMasterKey(), isNull);
  });

  test('derived keys differ per label and are 32 bytes', () {
    final session = VaultSession.fromMasterKey(Uint8List(32));
    final keys = [
      session.metadataKey,
      session.snapshotKey,
      session.filewrapKey,
      session.dedupKey,
    ];
    for (final key in keys) {
      expect(key, hasLength(32));
    }
    expect(keys.map((k) => k.join(',')).toSet(), hasLength(4));
    expect(session.masterKey, Uint8List(32));
  });

  test('lock closes access to every key', () {
    final session = VaultSession.fromMasterKey(Uint8List(32));
    expect(session.isLocked, isFalse);
    expect(session.metadataKey, isNotEmpty);

    session.lock();
    expect(session.isLocked, isTrue);
    expect(() => session.masterKey, throwsA(isA<VaultLockedError>()));
    expect(() => session.metadataKey, throwsA(isA<VaultLockedError>()));
    expect(() => session.snapshotKey, throwsA(isA<VaultLockedError>()));
    expect(() => session.filewrapKey, throwsA(isA<VaultLockedError>()));
    expect(() => session.dedupKey, throwsA(isA<VaultLockedError>()));
  });

  test('tdlib database key is generated once and stays stable', () async {
    final store = InMemoryTelegramCredentialStore();
    final first = await store.readOrCreateTdlibDatabaseKeyHex();
    final second = await store.readOrCreateTdlibDatabaseKeyHex();
    expect(first, hasLength(64));
    expect(second, first);
    expect(store.values[telegramTdlibDbKeyStorageKey], first);

    // clear() keeps the database key so the TDLib database can reopen.
    await store.clear();
    expect(await store.readOrCreateTdlibDatabaseKeyHex(), first);
  });

  test('deleting the tdlib database key leaves other credentials intact',
      () async {
    final store = InMemoryTelegramCredentialStore();
    await store.saveCredentials(
      apiId: 4242,
      apiHash: 'hash',
      chatId: '777',
      backend: vaultBackendTelegram,
    );
    final key = await store.readOrCreateTdlibDatabaseKeyHex();
    expect(store.values[telegramTdlibDbKeyStorageKey], key);

    await store.deleteTdlibDatabaseKey();
    expect(store.values.containsKey(telegramTdlibDbKeyStorageKey), isFalse);
    expect(await store.readApiId(), 4242);
    expect(await store.readApiHash(), 'hash');
    expect(await store.readChatId(), '777');
    expect(await store.readBackend(), vaultBackendTelegram);

    final next = await store.readOrCreateTdlibDatabaseKeyHex();
    expect(next, hasLength(64));
    expect(next, isNot(key));
  });

  test('rejects a master key of the wrong length', () {
    expect(
      () => VaultSession.fromMasterKey([1, 2, 3]),
      throwsArgumentError,
    );
  });
}
