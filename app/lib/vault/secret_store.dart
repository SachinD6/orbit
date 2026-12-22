import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core_crypto/block_crypto.dart';

const String masterKeyStorageName = 'orbit_master_key_v1';

class SecretStoreError implements Exception {
  const SecretStoreError(this.message);

  final String message;

  @override
  String toString() => 'SecretStoreError: $message';
}

/// Storage for the 32 byte master key. Production uses the platform keystore.
abstract class SecretStore {
  Future<Uint8List?> readMasterKey();

  Future<void> writeMasterKey(List<int> key);

  Future<void> deleteMasterKey();

  Future<bool> exists();
}

class InMemorySecretStore implements SecretStore {
  Uint8List? _key;

  @override
  Future<Uint8List?> readMasterKey() async =>
      _key == null ? null : Uint8List.fromList(_key!);

  @override
  Future<void> writeMasterKey(List<int> key) async {
    _key = Uint8List.fromList(key);
  }

  @override
  Future<void> deleteMasterKey() async {
    _key = null;
  }

  @override
  Future<bool> exists() async => _key != null;
}

/// Keystore backed store. Values are base64 so no raw bytes reach the
/// platform channel, and nothing here logs.
class SecureStorageSecretStore implements SecretStore {
  SecureStorageSecretStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<Uint8List?> readMasterKey() async {
    final encoded = await _storage.read(key: masterKeyStorageName);
    if (encoded == null) return null;
    try {
      final key = Uint8List.fromList(base64Decode(encoded));
      if (key.length != 32) {
        throw const SecretStoreError('stored master key is not 32 bytes');
      }
      return key;
    } on FormatException {
      throw const SecretStoreError('stored master key is not valid base64');
    }
  }

  @override
  Future<void> writeMasterKey(List<int> key) async {
    if (key.length != 32) {
      throw ArgumentError.value(key.length, 'key');
    }
    await _storage.write(
      key: masterKeyStorageName,
      value: base64Encode(key),
    );
  }

  @override
  Future<void> deleteMasterKey() => _storage.delete(key: masterKeyStorageName);

  @override
  Future<bool> exists() => _storage.containsKey(key: masterKeyStorageName);
}

const String telegramApiIdStorageKey = 'orbit_api_id_v1';
const String telegramApiHashStorageKey = 'orbit_api_hash_v1';
const String telegramChatIdStorageKey = 'orbit_telegram_chat_id_v1';
const String telegramParityChatIdStorageKey =
    'orbit_telegram_parity_chat_id_v1';
const String telegramBackendStorageKey = 'orbit_backend_v1';
const String telegramTdlibDbKeyStorageKey = 'orbit_tdlib_db_key_v1';
const String telegramPendingRestoreStorageKey = 'orbit_pending_restore_v1';

const String vaultBackendLocal = 'local';
const String vaultBackendTelegram = 'telegram';

enum VaultOpenIntent { createNew, restoreFromPhrase, reopen }

/// The user's own Telegram app credentials. The hash is a secret, so
/// [toString] never prints it.
class TelegramAppCredentials {
  const TelegramAppCredentials({required this.apiId, required this.apiHash});

  final int apiId;
  final String apiHash;

  @override
  String toString() =>
      'TelegramAppCredentials(apiId: $apiId, apiHash: <redacted>)';
}

/// Telegram sign-in storage on top of the same platform keystore as the
/// master key. Values are stored plainly under the keys above, and nothing
/// here logs. A missing or unreadable credential reads back as null so the
/// local path stays the default.
class TelegramCredentialStore {
  TelegramCredentialStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  Future<String?> readValue(String key) => _storage.read(key: key);

  Future<void> writeValue(String key, String value) =>
      _storage.write(key: key, value: value);

  Future<void> deleteValue(String key) => _storage.delete(key: key);

  Future<TelegramAppCredentials?> readCredentials() async {
    final apiIdText = await readValue(telegramApiIdStorageKey);
    final apiHash = await readValue(telegramApiHashStorageKey);
    final apiId = apiIdText == null ? null : int.tryParse(apiIdText);
    if (apiId == null || apiId <= 0 || apiHash == null || apiHash.isEmpty) {
      return null;
    }
    return TelegramAppCredentials(apiId: apiId, apiHash: apiHash);
  }

  Future<void> saveCredentials({
    required int apiId,
    required String apiHash,
    String? chatId,
    String? backend,
  }) async {
    await saveApiId(apiId);
    await saveApiHash(apiHash);
    if (chatId != null) await saveChatId(chatId);
    if (backend != null) await saveBackend(backend);
  }

  Future<int?> readApiId() async {
    final value = await readValue(telegramApiIdStorageKey);
    if (value == null) return null;
    final apiId = int.tryParse(value);
    return apiId != null && apiId > 0 ? apiId : null;
  }

  Future<void> saveApiId(int apiId) async {
    if (apiId <= 0) throw ArgumentError.value(apiId, 'apiId');
    await writeValue(telegramApiIdStorageKey, apiId.toString());
  }

  Future<String?> readApiHash() => readValue(telegramApiHashStorageKey);

  Future<void> saveApiHash(String apiHash) async {
    final trimmed = apiHash.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('apiHash must not be empty');
    }
    await writeValue(telegramApiHashStorageKey, trimmed);
  }

  Future<String?> readChatId() async {
    final value = await readValue(telegramChatIdStorageKey);
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> saveChatId(String chatId) async {
    final trimmed = chatId.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(chatId, 'chatId');
    await writeValue(telegramChatIdStorageKey, trimmed);
  }

  Future<void> clearChatId() => deleteValue(telegramChatIdStorageKey);

  Future<String?> readParityChatId() async {
    final value = await readValue(telegramParityChatIdStorageKey);
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> saveParityChatId(String chatId) async {
    final trimmed = chatId.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(chatId, 'chatId');
    await writeValue(telegramParityChatIdStorageKey, trimmed);
  }

  Future<void> clearParityChatId() =>
      deleteValue(telegramParityChatIdStorageKey);

  Future<String?> readBackend() async {
    final value = await readValue(telegramBackendStorageKey);
    return value == vaultBackendLocal || value == vaultBackendTelegram
        ? value
        : null;
  }

  Future<void> saveBackend(String backend) async {
    if (backend != vaultBackendLocal && backend != vaultBackendTelegram) {
      throw ArgumentError.value(backend, 'backend');
    }
    await writeValue(telegramBackendStorageKey, backend);
  }

  Future<bool> readPendingRestore() async =>
      await readValue(telegramPendingRestoreStorageKey) == '1';

  Future<void> setPendingRestore() =>
      writeValue(telegramPendingRestoreStorageKey, '1');

  Future<void> clearPendingRestore() =>
      deleteValue(telegramPendingRestoreStorageKey);

  /// Random 32 byte key for the TDLib database, generated once per install
  /// and stored as lowercase hex. It must stay stable across sign-in and
  /// later opens or TDLib cannot unlock its database. clear() keeps it on
  /// purpose so normal sign-in reopens the existing database. Start over
  /// deletes the TDLib folders and then calls [deleteTdlibDatabaseKey].
  Future<String> readOrCreateTdlibDatabaseKeyHex() async {
    final existing = await readValue(telegramTdlibDbKeyStorageKey);
    if (existing != null && _isHex64(existing)) return existing;
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      [for (var i = 0; i < 32; i++) random.nextInt(256)],
    );
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await writeValue(telegramTdlibDbKeyStorageKey, hex);
    return hex;
  }

  bool _isHex64(String value) =>
      value.length == 64 &&
      value.codeUnits.every(
        (unit) =>
            (unit >= 0x30 && unit <= 0x39) || (unit >= 0x61 && unit <= 0x66),
      );

  /// Deletes only the TDLib database key. Used together with removing the
  /// TDLib folders on a full local reset so no session material remains.
  Future<void> deleteTdlibDatabaseKey() =>
      deleteValue(telegramTdlibDbKeyStorageKey);

  Future<void> clear() async {
    await deleteValue(telegramApiIdStorageKey);
    await deleteValue(telegramApiHashStorageKey);
    await deleteValue(telegramChatIdStorageKey);
    await deleteValue(telegramParityChatIdStorageKey);
    await deleteValue(telegramBackendStorageKey);
    await deleteValue(telegramPendingRestoreStorageKey);
  }
}

/// In-memory [TelegramCredentialStore] for tests. [values] keeps the raw
/// stored strings so a test can assert which keys were written and when.
class InMemoryTelegramCredentialStore extends TelegramCredentialStore {
  InMemoryTelegramCredentialStore();

  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> readValue(String key) async => values[key];

  @override
  Future<void> writeValue(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> deleteValue(String key) async {
    values.remove(key);
  }

  @override
  Future<void> deleteTdlibDatabaseKey() async {
    values.remove(telegramTdlibDbKeyStorageKey);
  }
}

class VaultLockedError implements Exception {
  const VaultLockedError();

  @override
  String toString() => 'VaultLockedError';
}

/// In-memory vault keys. [lock] zeroes every buffer and closes the getters.
/// The vault id must be recoverable from the phrase alone, or a new device
/// cannot address the metadata channel. Derive it from the master key.
String deriveVaultId(List<int> masterKey) {
  if (masterKey.length != 32) {
    throw ArgumentError.value(masterKey.length, 'masterKey');
  }
  final derived = deriveOrbitKey(masterKey, 'vaultid').sublist(0, 16);
  return derived.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class VaultSession {
  VaultSession._(this._masterKey)
      : _metadataKey = deriveOrbitKey(_masterKey, 'metadata'),
        _snapshotKey = deriveOrbitKey(_masterKey, 'snapshot'),
        _filewrapKey = deriveOrbitKey(_masterKey, 'filewrap'),
        _dedupKey = deriveOrbitKey(_masterKey, 'dedup');

  factory VaultSession.fromMasterKey(List<int> masterKey) {
    if (masterKey.length != 32) {
      throw ArgumentError.value(masterKey.length, 'masterKey');
    }
    return VaultSession._(Uint8List.fromList(masterKey));
  }

  final Uint8List _masterKey;
  final Uint8List _metadataKey;
  final Uint8List _snapshotKey;
  final Uint8List _filewrapKey;
  final Uint8List _dedupKey;
  bool _locked = false;

  bool get isLocked => _locked;

  String get vaultId {
    _checkUnlocked();
    return deriveVaultId(_masterKey);
  }

  Uint8List get masterKey => _copy(_masterKey);
  Uint8List get metadataKey => _copy(_metadataKey);
  Uint8List get snapshotKey => _copy(_snapshotKey);
  Uint8List get filewrapKey => _copy(_filewrapKey);
  Uint8List get dedupKey => _copy(_dedupKey);

  void lock() {
    for (final buffer in [
      _masterKey,
      _metadataKey,
      _snapshotKey,
      _filewrapKey,
      _dedupKey,
    ]) {
      buffer.fillRange(0, buffer.length, 0);
    }
    _locked = true;
  }

  Uint8List _copy(Uint8List buffer) {
    _checkUnlocked();
    return Uint8List.fromList(buffer);
  }

  void _checkUnlocked() {
    if (_locked) throw const VaultLockedError();
  }
}
