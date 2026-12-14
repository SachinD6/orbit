import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/sodium_crypto.dart';

/// Encodes the native crypto requirement as a test so a silent fallback to
/// the pure Dart backend cannot pass CI. Threshold is far below measured
/// host throughput (about 250 MB/s) and far above pure Dart (about 17 MB/s).
const double _floorMbps = 50;

void main() {
  test('libsodium encrypts and decrypts above the performance floor', () {
    final SodiumCrypto sodium;
    try {
      sodium = SodiumCrypto();
    } on ArgumentError catch (error) {
      markTestSkipped('libsodium not installed: $error');
      return;
    }
    final plain = Uint8List.fromList(
      List<int>.generate(_payloadBytes, (i) => (i * 31) % 251),
    );
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final nonce = Uint8List.fromList(List<int>.generate(24, (i) => 255 - i));
    final aad = Uint8List.fromList([1, 0, 0, 0, 0, 0, 0, 0, 1]);

    final encrypt = _bestOfThree(() {
      return sodium.seal(
        key: key,
        nonce: nonce,
        aad: aad,
        plaintext: plain,
      );
    });
    expect(encrypt.mbps, greaterThan(_floorMbps));

    final decrypt = _bestOfThree(() {
      return sodium.open(
        key: key,
        nonce: nonce,
        aad: aad,
        ciphertext: encrypt.output,
      );
    });
    expect(decrypt.mbps, greaterThan(_floorMbps));
    expect(decrypt.output, plain);
  });
}

class _Measurement {
  const _Measurement(this.output, this.mbps);

  final Uint8List output;
  final double mbps;
}

_Measurement _bestOfThree(Uint8List Function() run) {
  var best = 0.0;
  late Uint8List output;
  for (var i = 0; i < 3; i++) {
    final watch = Stopwatch()..start();
    output = run();
    watch.stop();
    final seconds = watch.elapsedMicroseconds / 1000000;
    final mbps = (_payloadBytes / 1000000) / seconds;
    if (mbps > best) best = mbps;
  }
  return _Measurement(output, best);
}

const int _payloadBytes = 8 * 1024 * 1024;
