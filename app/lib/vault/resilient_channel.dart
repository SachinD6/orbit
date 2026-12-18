import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../core_crypto/block_crypto.dart'
    show cipherBlockOverhead, totalBlocksFor;
import '../core_models/models.dart';
import '../db/database.dart';
import 'parity.dart';

/// Title of the separate Telegram channel that holds parity shards in
/// Resilient mode.
const String orbitParityChannelTitle = 'Orbit Parity';

/// Preferences key for the opt-in Resilient mode toggle.
const String resilientModeSettingKey = 'resilient_mode_v1';

/// Binding envelope format written by this build.
const int parityBindingFormatVersion = 1;

const String parityBindingKind = 'parity-binding';
const int parityBindingNonceLength = 24;
const int parityBindingMacLength = 16;
const int parityBindingMaxPlaintextBytes = 512;
const String parityBindingAadLabel = 'orbit-parity-binding';

const String parityUploadIdPrefix = 'parity-';
const int parityVersionIdMaxLength = 64;
const int parityShardFirstPartNumber = 1;

const _cipher = DartXchacha20.poly1305Aead();
final _secureRandom = Random.secure();
final RegExp _vaultIdPattern = RegExp(r'^[0-9a-f]{32}$');
const Set<String> _bindingKeys = {
  'vaultId',
  'primaryChatId',
  'parityChatId',
  'kind',
  'v',
};

/// Encrypts a binding between a vault's primary and parity channels.
///
/// Returns nonce || ciphertext || tag. The payload is JSON
/// `{vaultId, primaryChatId, parityChatId, kind, v}` and AAD includes the
/// vault id and a purpose/format label, so a binding cannot be reused by
/// another vault or confused with metadata messages.
Future<Uint8List> sealParityBinding({
  required List<int> metadataKey,
  required String vaultId,
  required String primaryChatId,
  required String parityChatId,
  Random? random,
}) async {
  _checkKey(metadataKey);
  _checkVaultId(vaultId);
  _checkChatId(primaryChatId, 'primaryChatId');
  _checkChatId(parityChatId, 'parityChatId');
  if (primaryChatId == parityChatId) {
    throw ArgumentError.value(
      parityChatId,
      'parityChatId',
      'must differ from primaryChatId',
    );
  }
  final payload = <String, Object?>{
    'vaultId': vaultId,
    'primaryChatId': primaryChatId,
    'parityChatId': parityChatId,
    'kind': parityBindingKind,
    'v': parityBindingFormatVersion,
  };
  final plaintext = utf8.encode(jsonEncode(payload));
  if (plaintext.length > parityBindingMaxPlaintextBytes) {
    throw ArgumentError.value(plaintext.length, 'payload');
  }
  final nonce = _randomNonce(random ?? _secureRandom);
  final box = _cipher.encryptSync(
    plaintext,
    secretKey: SecretKeyData(metadataKey),
    nonce: nonce,
    aad: _parityBindingAad(vaultId),
  );
  return Uint8List.fromList(box.concatenation());
}

/// Opens and authenticates a parity binding message.
///
/// Returns null on authentication failure, malformed payload, or mismatch
/// with [vaultId], [primaryChatId], or [parityChatId] when supplied.
Map<String, Object?>? tryOpenParityBinding(
  List<int> message,
  List<int> metadataKey, {
  required String vaultId,
  required String primaryChatId,
  String? parityChatId,
}) {
  _checkKey(metadataKey);
  _checkVaultId(vaultId);
  _checkChatId(primaryChatId, 'primaryChatId');
  if (parityChatId != null) _checkChatId(parityChatId, 'parityChatId');

  const minLength = parityBindingNonceLength + parityBindingMacLength + 2;
  const maxLength = parityBindingNonceLength +
      parityBindingMacLength +
      parityBindingMaxPlaintextBytes;
  if (message.length < minLength || message.length > maxLength) return null;

  final bytes = message is Uint8List ? message : Uint8List.fromList(message);
  final Uint8List plaintext;
  try {
    final box = SecretBox.fromConcatenation(
      bytes,
      nonceLength: parityBindingNonceLength,
      macLength: parityBindingMacLength,
    );
    plaintext = Uint8List.fromList(
      _cipher.decryptSync(
        box,
        secretKey: SecretKeyData(metadataKey),
        aad: _parityBindingAad(vaultId),
      ),
    );
  } on Object {
    return null;
  }
  if (plaintext.length > parityBindingMaxPlaintextBytes) return null;

  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(plaintext));
  } on Object {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  return _openPayload(
    decoded,
    vaultId: vaultId,
    primaryChatId: primaryChatId,
    parityChatId: parityChatId,
  );
}

Map<String, Object?>? _openPayload(
  Map<String, dynamic> decoded, {
  required String vaultId,
  required String primaryChatId,
  String? parityChatId,
}) {
  if (decoded.length != _bindingKeys.length) return null;
  for (final key in _bindingKeys) {
    if (!decoded.containsKey(key)) return null;
  }
  final version = decoded['v'];
  if (version is! int || version != parityBindingFormatVersion) return null;
  if (decoded['kind'] != parityBindingKind) return null;
  final boundVault = decoded['vaultId'];
  final boundPrimary = decoded['primaryChatId'];
  final boundParity = decoded['parityChatId'];
  if (boundVault is! String ||
      boundPrimary is! String ||
      boundParity is! String) {
    return null;
  }
  if (!_isVaultId(boundVault) ||
      !_isChatId(boundPrimary) ||
      !_isChatId(boundParity)) {
    return null;
  }
  if (boundVault != vaultId ||
      boundPrimary != primaryChatId ||
      boundPrimary == boundParity) {
    return null;
  }
  if (parityChatId != null && boundParity != parityChatId) return null;
  return <String, Object?>{
    'vaultId': boundVault,
    'primaryChatId': boundPrimary,
    'parityChatId': boundParity,
    'kind': parityBindingKind,
    'v': parityBindingFormatVersion,
  };
}

/// Upload id used for a version's parity shards in the parity channel.
///
/// The id is 32 lowercase hex characters so it fits the TDLib [PartHeader]
/// uploadId/fileId layout. Hashing the version id keeps it stable across
/// restores without exposing the version id or colliding with file uploads.
String parityUploadIdFor(String versionId) {
  if (!isSafeParityVersionId(versionId)) {
    throw ArgumentError.value(versionId, 'versionId');
  }
  final digest =
      crypto.sha256.convert(utf8.encode('orbit-parity:$versionId')).toString();
  return digest.substring(0, 32);
}

/// True when [versionId] is safe as a parity upload id component.
bool isSafeParityVersionId(String versionId) {
  if (versionId.isEmpty ||
      versionId.length > parityVersionIdMaxLength ||
      versionId == '.' ||
      versionId.contains('..') ||
      versionId.contains('/') ||
      versionId.contains('\\')) {
    return false;
  }
  for (final unit in versionId.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return false;
  }
  return true;
}

/// 1-based parity shard part number for a 0-based shard index.
int parityShardPartNumber(int shardIndex) {
  if (shardIndex < 0) {
    throw ArgumentError.value(shardIndex, 'shardIndex');
  }
  return parityShardFirstPartNumber + shardIndex;
}

/// 1-based part numbers for [shardCount] parity shards.
List<int> parityShardPartNumbers(int shardCount) {
  if (shardCount < 1) {
    throw ArgumentError.value(shardCount, 'shardCount');
  }
  return [
    for (var index = 0; index < shardCount; index++)
      parityShardPartNumber(index),
  ];
}

Uint8List _parityBindingAad(String vaultId) => Uint8List.fromList([
      ...utf8.encode(parityBindingAadLabel),
      parityBindingFormatVersion,
      ...utf8.encode(vaultId),
    ]);

Uint8List _randomNonce(Random random) => Uint8List.fromList(
      [for (var i = 0; i < parityBindingNonceLength; i++) random.nextInt(256)],
    );

void _checkKey(List<int> key) {
  if (key.length != 32) {
    throw ArgumentError.value(key.length, 'metadataKey');
  }
}

void _checkVaultId(String vaultId) {
  if (!_isVaultId(vaultId)) {
    throw ArgumentError.value(vaultId, 'vaultId');
  }
}

bool _isVaultId(String vaultId) => _vaultIdPattern.hasMatch(vaultId);

void _checkChatId(String chatId, String name) {
  if (!_isChatId(chatId)) {
    throw ArgumentError.value(chatId, name);
  }
}

bool _isChatId(String chatId) {
  final parsed = int.tryParse(chatId);
  return parsed != null && parsed != 0 && parsed.toString() == chatId;
}

/// Parity stripe geometry shared by parity generation and repair.
class ParityGeometry {
  const ParityGeometry({
    required this.k,
    required this.parityCount,
    required this.shardSize,
    required this.totalSize,
  });

  final int k;
  final int parityCount;
  final int shardSize;
  final int totalSize;
}

/// Geometry of an already encrypted set of parts.
ParityGeometry parityGeometryForParts(List<PartRef> parts) {
  if (parts.isEmpty) {
    throw ArgumentError.value(parts.length, 'parts');
  }
  var shardSize = 0;
  var totalSize = 0;
  for (final part in parts) {
    if (part.size < 0) {
      throw ArgumentError.value(part.size, 'part.size');
    }
    if (part.size > shardSize) shardSize = part.size;
    totalSize += part.size;
  }
  return ParityGeometry(
    k: min(parityGroupSize, parts.length),
    parityCount: parityShardCount,
    shardSize: shardSize,
    totalSize: totalSize,
  );
}

/// Geometry VaultService would record for a version, derived from its
/// FileVersion when the local parity row is missing after a restore.
ParityGeometry parityGeometryForVersion(
  FileVersion version, {
  required int partCount,
}) {
  if (version.blockSize <= 0 || version.partBlockCount <= 0) {
    throw ArgumentError('invalid version block geometry');
  }
  final totalBlocks = totalBlocksFor(version.size, version.blockSize);
  if (version.totalBlocks != totalBlocks) {
    throw ArgumentError('version block count does not match its size');
  }
  final expectedParts =
      (totalBlocks + version.partBlockCount - 1) ~/ version.partBlockCount;
  if (partCount < 1 || partCount != expectedParts) {
    throw ArgumentError.value(partCount, 'partCount');
  }
  return ParityGeometry(
    k: min(parityGroupSize, partCount),
    parityCount: parityShardCount,
    shardSize:
        version.partBlockCount * (version.blockSize + cipherBlockOverhead),
    totalSize: version.size + totalBlocks * cipherBlockOverhead,
  );
}

/// True when [value] enables Resilient mode in the settings table.
bool decodeResilientMode(String? value) => value == '1' || value == 'true';

String encodeResilientMode(bool enabled) => enabled ? '1' : '0';

/// Persists the opt-in Resilient mode toggle in the encrypted settings table.
/// Off by default.
class ResilientModeStore {
  ResilientModeStore(this._db);

  final OrbitDatabase _db;

  Future<bool> load() async {
    final row = await (_db.select(_db.settings)
          ..where((table) => table.key.equals(resilientModeSettingKey)))
        .getSingleOrNull();
    return decodeResilientMode(row?.value);
  }

  Stream<bool> watch() {
    final query = _db.select(_db.settings)
      ..where((table) => table.key.equals(resilientModeSettingKey));
    return query.watch().map(
          (rows) => decodeResilientMode(rows.isEmpty ? null : rows.first.value),
        );
  }

  Future<void> save(bool enabled) {
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: resilientModeSettingKey,
            value: encodeResilientMode(enabled),
          ),
        );
  }
}
