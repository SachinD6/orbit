import 'dart:math';
import 'dart:typed_data';

import 'package:bip39/bip39.dart' as bip39;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/vault/recovery_phrase.dart';

// Official vectors from github.com/trezor/python-mnemonic vectors.json.
const _zero128Phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon about';
const _zero256Phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon abandon abandon art';

void main() {
  test('official zero entropy vectors match', () {
    expect(bip39.entropyToMnemonic('00' * 16), _zero128Phrase);
    expect(encodePhrase(Uint8List(32)), _zero256Phrase);
  });

  test('random master key round trips through the phrase', () {
    final key = generateMasterKey(random: Random(42));
    final phrase = encodePhrase(key);
    expect(phrase.split(' ').length, 24);
    expect(phrase, phrase.toLowerCase());
    expect(phrase.split('  '), hasLength(1));
    expect(decodePhrase(phrase), key);
  });

  test('decode collapses whitespace and accepts uppercase', () {
    final key = generateMasterKey(random: Random(7));
    final phrase = encodePhrase(key);
    final messy = '  ${phrase.toUpperCase().replaceAll(' ', ' \n ')}  ';
    expect(decodePhrase(messy), key);
  });

  test('wrong checksum fails', () {
    final words = _zero256Phrase.split(' ');
    words[23] = 'abandon';
    expect(
      () => decodePhrase(words.join(' ')),
      throwsA(
        isA<RecoveryPhraseError>().having(
          (e) => e.kind,
          'kind',
          RecoveryPhraseErrorKind.badChecksum,
        ),
      ),
    );
  });

  test('wrong word count fails', () {
    expect(
      () => decodePhrase(_zero128Phrase),
      throwsA(
        isA<RecoveryPhraseError>().having(
          (e) => e.kind,
          'kind',
          RecoveryPhraseErrorKind.wrongWordCount,
        ),
      ),
    );
    expect(
      () => decodePhrase('   '),
      throwsA(isA<RecoveryPhraseError>()),
    );
  });

  test('unknown word fails before checksum', () {
    final words = _zero256Phrase.split(' ');
    words[3] = 'notaword';
    expect(
      () => decodePhrase(words.join(' ')),
      throwsA(
        isA<RecoveryPhraseError>().having(
          (e) => e.kind,
          'kind',
          RecoveryPhraseErrorKind.unknownWord,
        ),
      ),
    );
  });

  test('confirmation picks three distinct valid positions', () {
    final positions = pickConfirmationWords(_zero256Phrase, Random(5));
    expect(positions, hasLength(3));
    expect(positions.toSet(), hasLength(3));
    for (final position in positions) {
      expect(position, inInclusiveRange(1, 24));
    }
  });

  test('confirmation is deterministic for an injected random', () {
    expect(
      pickConfirmationWords(_zero256Phrase, Random(9)),
      pickConfirmationWords(_zero256Phrase, Random(9)),
    );
  });

  test('confirmation accepts case-insensitive answers and rejects a miss', () {
    final words = _zero256Phrase.split(' ');
    final positions = [1, 12, 24];
    final answers = [words[0].toUpperCase(), words[11], words[23]];
    expect(confirmWords(_zero256Phrase, positions, answers), isTrue);
    expect(
      confirmWords(_zero256Phrase, positions, [words[0], words[11], 'wrong']),
      isFalse,
    );
  });

  test('generated keys are 32 random bytes', () {
    final first = generateMasterKey();
    final second = generateMasterKey();
    expect(first, hasLength(masterKeyLength));
    expect(first, isNot(second));
  });
}
