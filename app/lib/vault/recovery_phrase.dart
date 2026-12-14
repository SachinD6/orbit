import 'dart:math';
import 'dart:typed_data';

import 'package:bip39/bip39.dart' as bip39;

/// Recovery phrase failures that callers can branch on.
enum RecoveryPhraseErrorKind {
  wrongWordCount,
  unknownWord,
  badChecksum,
}

class RecoveryPhraseError implements Exception {
  const RecoveryPhraseError(this.kind, this.message);

  final RecoveryPhraseErrorKind kind;
  final String message;

  @override
  String toString() => 'RecoveryPhraseError(${kind.name}): $message';
}

const int masterKeyLength = 32;
const int recoveryWordCount = 24;

/// 32 bytes from [Random.secure] by default. bip39's generateMnemonic is
/// avoided because it draws nextInt(255), which is biased and skips a byte.
Uint8List generateMasterKey({Random? random}) {
  final rng = random ?? Random.secure();
  final bytes = Uint8List(masterKeyLength);
  for (var i = 0; i < masterKeyLength; i++) {
    bytes[i] = rng.nextInt(256);
  }
  return bytes;
}

/// Encode a 32 byte master key as 24 lowercase BIP39 words.
String encodePhrase(List<int> masterKey) {
  if (masterKey.length != masterKeyLength) {
    throw ArgumentError.value(masterKey.length, 'masterKey');
  }
  return bip39.entropyToMnemonic(_hex(masterKey)).toLowerCase();
}

/// Decode and checksum a 24 word phrase back to the 32 byte master key.
Uint8List decodePhrase(String phrase) {
  final words = _words(phrase);
  if (words.length != recoveryWordCount) {
    throw RecoveryPhraseError(
      RecoveryPhraseErrorKind.wrongWordCount,
      'expected $recoveryWordCount words, got ${words.length}',
    );
  }
  try {
    final entropy = bip39.mnemonicToEntropy(words.join(' '));
    return Uint8List.fromList(_unhex(entropy));
  } on ArgumentError {
    throw const RecoveryPhraseError(
      RecoveryPhraseErrorKind.unknownWord,
      'phrase contains a word outside the BIP39 list',
    );
  } on StateError {
    throw const RecoveryPhraseError(
      RecoveryPhraseErrorKind.badChecksum,
      'phrase checksum does not match',
    );
  }
}

/// Three distinct 1-based word positions, drawn in the order they are asked.
List<int> pickConfirmationWords(String phrase, Random seed) {
  final words = _words(phrase);
  if (words.length != recoveryWordCount) {
    throw RecoveryPhraseError(
      RecoveryPhraseErrorKind.wrongWordCount,
      'expected $recoveryWordCount words, got ${words.length}',
    );
  }
  final remaining = List<int>.generate(recoveryWordCount, (i) => i + 1);
  final picks = <int>[];
  for (var i = 0; i < 3; i++) {
    final draw = i + seed.nextInt(recoveryWordCount - i);
    final chosen = remaining[draw];
    remaining[draw] = remaining[i];
    remaining[i] = chosen;
    picks.add(chosen);
  }
  return picks;
}

/// Case-insensitive exact match of the answers at [positions].
bool confirmWords(
  String phrase,
  List<int> positions,
  List<String> answers,
) {
  final words = _words(phrase);
  if (positions.length != answers.length) return false;
  for (var i = 0; i < positions.length; i++) {
    final position = positions[i];
    if (position < 1 || position > words.length) return false;
    if (answers[i].trim().toLowerCase() != words[position - 1]) {
      return false;
    }
  }
  return true;
}

List<String> _words(String phrase) =>
    phrase.trim().toLowerCase().split(RegExp(r'\s+'));

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _unhex(String hex) => [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
