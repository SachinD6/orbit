import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../core_models/models.dart';
import 'sodium_crypto.dart';

/// One block AEAD. [seal] returns ciphertext || tag, without the nonce.
abstract interface class BlockCipher {
  String get name;

  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
    List<int> prefix = const <int>[],
  });

  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> ciphertext,
  });
}

class DartBlockCipher implements BlockCipher {
  const DartBlockCipher();

  static const int _tagBytes = 16;
  static const _cipher = DartXchacha20.poly1305Aead();

  @override
  String get name => 'dart';

  @override
  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
    List<int> prefix = const <int>[],
  }) {
    final box = _cipher.encryptSync(
      plaintext,
      secretKey: SecretKeyData(key),
      nonce: nonce,
      aad: aad,
    );
    final mac = box.mac.bytes;
    final out = Uint8List(
      prefix.length + box.cipherText.length + mac.length,
    );
    var offset = 0;
    if (prefix.isNotEmpty) {
      out.setAll(0, prefix);
      offset = prefix.length;
    }
    out.setAll(offset, box.cipherText);
    out.setAll(offset + box.cipherText.length, mac);
    return out;
  }

  @override
  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> ciphertext,
  }) {
    if (ciphertext.length < _tagBytes) {
      throw const CryptoFailure('dart ciphertext too short');
    }
    final body =
        ciphertext is Uint8List ? ciphertext : Uint8List.fromList(ciphertext);
    final split = body.length - _tagBytes;
    final box = SecretBox(
      Uint8List.sublistView(body, 0, split),
      nonce: nonce,
      mac: Mac(Uint8List.sublistView(body, split)),
    );
    try {
      return Uint8List.fromList(
        _cipher.decryptSync(box, secretKey: SecretKeyData(key), aad: aad),
      );
    } catch (_) {
      throw const CryptoFailure('dart decrypt failed');
    }
  }
}

/// Pick libsodium when it loads, fall back to Dart only when the library is
/// missing on desktop. Android has no fallback: a missing library throws.
BlockCipher selectBlockCipher(
  BlockCipher Function() loadSodium, {
  required bool isAndroid,
}) {
  try {
    return loadSodium();
  } on ArgumentError catch (error) {
    if (isAndroid) {
      throw CryptoFailure(
        'libsodium is required on Android but failed to load: $error',
      );
    }
    return const DartBlockCipher();
  }
}

BlockCipher selectDefaultBlockCipher() {
  if (!Platform.isAndroid && !Platform.isLinux) {
    return const DartBlockCipher();
  }
  return selectBlockCipher(
    () => SodiumCrypto(),
    isAndroid: Platform.isAndroid,
  );
}

final BlockCipher defaultBlockCipher = selectDefaultBlockCipher();
