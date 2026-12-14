import 'dart:convert';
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
