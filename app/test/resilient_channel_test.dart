import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart' show cipherBlockOverhead;
import 'package:orbit/core_models/models.dart';
import 'package:orbit/vault/parity.dart';
import 'package:orbit/vault/resilient_channel.dart';

const _vaultId = '0123456789abcdef0123456789abcdef';
const _otherVaultId = 'fedcba9876543210fedcba9876543210';
const _primary = '-100111';
const _parity = '-100222';
const _otherPrimary = '-100333';
const _otherParity = '-100444';

final _key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
final _otherKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 100));

Map<String, Object?> _bindingPayload({
  Object? vaultId = _vaultId,
  Object? primary = _primary,
  Object? parity = _parity,
  Object? kind = parityBindingKind,
  Object? version = parityBindingFormatVersion,
}) =>
    {
      'vaultId': vaultId,
      'primaryChatId': primary,
      'parityChatId': parity,
      'kind': kind,
      'v': version,
    };

Uint8List _sealRaw(
  Object payload, {
  List<int>? key,
  String vaultId = _vaultId,
}) {
  final plaintext = utf8.encode(
    payload is String ? payload : jsonEncode(payload),
  );
  final nonce = Uint8List(parityBindingNonceLength);
  const cipher = DartXchacha20.poly1305Aead();
  final box = cipher.encryptSync(
    plaintext,
    secretKey: SecretKeyData(key ?? _key),
    nonce: nonce,
    aad: Uint8List.fromList([
      ...utf8.encode(parityBindingAadLabel),
      parityBindingFormatVersion,
      ...utf8.encode(vaultId),
    ]),
  );
  return Uint8List.fromList(box.concatenation());
}

bool _containsBytes(List<int> haystack, List<int> needle) {
  outer:
  for (var start = 0; start <= haystack.length - needle.length; start++) {
    for (var i = 0; i < needle.length; i++) {
      if (haystack[start + i] != needle[i]) continue outer;
    }
    return true;
  }
  return false;
}

void main() {
  test('binding round-trips and hides ids from ciphertext', () async {
    final sealed = await sealParityBinding(
      metadataKey: _key,
      vaultId: _vaultId,
      primaryChatId: _primary,
      parityChatId: _parity,
    );

    expect(
      tryOpenParityBinding(
        sealed,
        _key,
        vaultId: _vaultId,
        primaryChatId: _primary,
        parityChatId: _parity,
      ),
      _bindingPayload(),
    );
    expect(
      tryOpenParityBinding(
        sealed,
        _key,
        vaultId: _vaultId,
        primaryChatId: _primary,
      ),
      _bindingPayload(),
    );
    for (final value in [_vaultId, _primary, _parity, parityBindingKind]) {
      expect(
        _containsBytes(sealed, utf8.encode(value)),
        isFalse,
        reason: 'ciphertext leaked $value',
      );
    }

    final second = await sealParityBinding(
      metadataKey: _key,
      vaultId: _vaultId,
      primaryChatId: _primary,
      parityChatId: _parity,
    );
    expect(second, isNot(orderedEquals(sealed)));
  });

  test('binding rejects wrong key, vault, primary, or parity', () async {
    final sealed = await sealParityBinding(
      metadataKey: _key,
      vaultId: _vaultId,
      primaryChatId: _primary,
      parityChatId: _parity,
    );

    expect(
      tryOpenParityBinding(
        sealed,
        _otherKey,
        vaultId: _vaultId,
        primaryChatId: _primary,
      ),
      isNull,
    );
    expect(
      tryOpenParityBinding(
        sealed,
        _key,
        vaultId: _otherVaultId,
        primaryChatId: _primary,
      ),
      isNull,
    );
    expect(
      tryOpenParityBinding(
        sealed,
        _key,
        vaultId: _vaultId,
        primaryChatId: _otherPrimary,
      ),
      isNull,
    );
    expect(
      tryOpenParityBinding(
        sealed,
        _key,
        vaultId: _vaultId,
        primaryChatId: _primary,
        parityChatId: _otherParity,
      ),
      isNull,
    );
  });

  test('binding rejects tampered, truncated, and garbage bytes', () async {
    final sealed = await sealParityBinding(
      metadataKey: _key,
      vaultId: _vaultId,
      primaryChatId: _primary,
      parityChatId: _parity,
    );

    for (final index in [0, 23, 24, sealed.length - 1]) {
      final tampered = Uint8List.fromList(sealed);
      tampered[index] ^= 1;
      expect(
        tryOpenParityBinding(
          tampered,
          _key,
          vaultId: _vaultId,
          primaryChatId: _primary,
        ),
        isNull,
        reason: 'tampered byte $index was accepted',
      );
    }
    final truncated = Uint8List.sublistView(sealed, 0, sealed.length - 10);
    expect(
      tryOpenParityBinding(
        truncated,
        _key,
        vaultId: _vaultId,
        primaryChatId: _primary,
      ),
      isNull,
    );
    final extended = Uint8List.fromList([...sealed, 0]);
    expect(
      tryOpenParityBinding(
        extended,
        _key,
        vaultId: _vaultId,
        primaryChatId: _primary,
      ),
      isNull,
    );
    for (final garbage in [
      <int>[],
      Uint8List(40),
      Uint8List(24 + 16 + parityBindingMaxPlaintextBytes + 1),
      utf8.encode(jsonEncode(_bindingPayload())),
    ]) {
      expect(
        tryOpenParityBinding(
          garbage,
          _key,
          vaultId: _vaultId,
          primaryChatId: _primary,
        ),
        isNull,
      );
    }
  });

  test('binding rejects authenticated malformed payloads', () async {
    final malformed = <String, Object>{
      'not json': 'not json',
      'json array': <Object?>[_bindingPayload()],
      'missing field': {
        'vaultId': _vaultId,
        'primaryChatId': _primary,
        'parityChatId': _parity,
        'kind': parityBindingKind,
      },
      'extra field': {..._bindingPayload(), 'extra': true},
      'wrong version': _bindingPayload(version: 2),
      'wrong kind': _bindingPayload(kind: 'op'),
      'wrong vault': _bindingPayload(vaultId: _otherVaultId),
      'wrong primary': _bindingPayload(primary: _otherPrimary),
      'bad chat id': _bindingPayload(parity: 'not-a-chat'),
      'zero chat id': _bindingPayload(parity: '0'),
      'equal chats': _bindingPayload(parity: _primary),
      'string version': _bindingPayload(version: '1'),
      'null field': _bindingPayload(vaultId: null),
      'oversized': 'a' * (parityBindingMaxPlaintextBytes + 1),
    };
    for (final entry in malformed.entries) {
      final message = _sealRaw(entry.value);
      expect(
        tryOpenParityBinding(
          message,
          _key,
          vaultId: _vaultId,
          primaryChatId: _primary,
        ),
        isNull,
        reason: entry.key,
      );
    }
  });

  test('sealParityBinding validates inputs', () async {
    Future<Uint8List> seal({
      List<int>? key,
      String vaultId = _vaultId,
      String primary = _primary,
      String parity = _parity,
    }) =>
        sealParityBinding(
          metadataKey: key ?? _key,
          vaultId: vaultId,
          primaryChatId: primary,
          parityChatId: parity,
        );

    await expectLater(seal(key: Uint8List(31)), throwsArgumentError);
    await expectLater(seal(vaultId: 'bad-vault'), throwsArgumentError);
    await expectLater(seal(primary: 'not-a-chat'), throwsArgumentError);
    await expectLater(seal(primary: '001'), throwsArgumentError);
    await expectLater(seal(parity: '0'), throwsArgumentError);
    await expectLater(seal(parity: _primary), throwsArgumentError);
  });

  test('parity helpers validate and number shards from one', () {
    expect(orbitParityChannelTitle, 'Orbit Parity');
    expect(resilientModeSettingKey, 'resilient_mode_v1');
    expect(parityBindingFormatVersion, 1);
    final uploadId = parityUploadIdFor('version-abc_123');
    expect(uploadId, 'afb339ce073caf6a2d45f0ad766d617d');
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(uploadId), isTrue);
    expect(parityUploadIdFor('version-abc_123'), uploadId);
    expect(
      parityUploadIdFor('version-other'),
      isNot(uploadId),
    );
    expect(isSafeParityVersionId('version-abc'), isTrue);
    for (final bad in [
      '',
      '.',
      '..',
      '../escape',
      'a/b',
      r'a\b',
      'a..b',
      'bad\x00id',
      'a' * (parityVersionIdMaxLength + 1),
    ]) {
      expect(() => parityUploadIdFor(bad), throwsArgumentError, reason: bad);
      expect(isSafeParityVersionId(bad), isFalse, reason: bad);
    }

    expect(parityShardPartNumber(0), 1);
    expect(parityShardPartNumber(2), 3);
    expect(parityShardPartNumbers(3), [1, 2, 3]);
    expect(() => parityShardPartNumber(-1), throwsArgumentError);
    expect(() => parityShardPartNumbers(0), throwsArgumentError);
  });

  test('parity geometry helpers match generation and derive from versions', () {
    final parts = [
      for (var i = 0; i < 4; i++)
        PartRef(
          versionId: 'version-abc',
          partNumber: i + 1,
          chatId: '-1001',
          messageId: i + 1,
          remoteFileId: 'file-$i',
          remoteUniqueId: 'unique-$i',
          offset: i * 336,
          size: i == 3 ? 312 : 336,
          blockCount: 2,
        ),
    ];
    final partGeometry = parityGeometryForParts(parts);
    expect(partGeometry.k, parityGroupSize);
    expect(partGeometry.parityCount, parityShardCount);
    expect(partGeometry.shardSize, 336);
    expect(partGeometry.totalSize, 336 * 3 + 312);

    const clock = HybridClock(
      physicalMillis: 1700000000000,
      counter: 1,
      deviceId: 'geometry-test',
    );
    final version = FileVersion(
      id: 'version-abc',
      nodeId: 'node-1',
      size: 1000,
      blockSize: 128,
      partBlockCount: 2,
      totalBlocks: 8,
      wrappedFileKey: Uint8List(56),
      dedupHash: 'dedup',
      createdClock: clock,
    );
    final versionGeometry = parityGeometryForVersion(version, partCount: 4);
    expect(versionGeometry.k, parityGroupSize);
    expect(versionGeometry.parityCount, parityShardCount);
    expect(versionGeometry.shardSize, partGeometry.shardSize);
    expect(versionGeometry.totalSize, partGeometry.totalSize);

    expect(
      () => parityGeometryForVersion(version, partCount: 3),
      throwsArgumentError,
    );
    final noParity = parityGeometryForVersion(
      FileVersion(
        id: 'version-small',
        nodeId: 'node-1',
        size: 10,
        blockSize: 128,
        partBlockCount: 2,
        totalBlocks: 1,
        wrappedFileKey: Uint8List(56),
        dedupHash: 'dedup',
        createdClock: clock,
      ),
      partCount: 1,
    );
    expect(noParity.k, 1);
    expect(noParity.totalSize, 10 + cipherBlockOverhead);
  });
}
