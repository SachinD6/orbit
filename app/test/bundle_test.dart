import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';

void main() {
  test('pack three files and read each back by range', () {
    final packed = packBundle([
      BundleInput(
        versionId: 'v1',
        bytes: Uint8List.fromList('alpha'.codeUnits),
      ),
      BundleInput(
        versionId: 'v2',
        bytes: Uint8List.fromList('bravo!'.codeUnits),
      ),
      BundleInput(
        versionId: 'v3',
        bytes: Uint8List.fromList('charlie'.codeUnits),
      ),
    ]);
    expect(packed.entries.map((e) => e.bundleOffset), [0, 5, 11]);
    expect(
      unpackBundleRange(packed.bytes, packed.entries[0], 0, 5),
      'alpha'.codeUnits,
    );
    expect(
      unpackBundleRange(packed.bytes, packed.entries[1], 1, 3),
      'rav'.codeUnits,
    );
    expect(
      unpackBundleRange(packed.bytes, packed.entries[2], 0, 7),
      'charlie'.codeUnits,
    );
  });

  test('slice crossing a file boundary inside the bundle', () {
    final packed = packBundle([
      BundleInput(
        versionId: 'v1',
        bytes: Uint8List.fromList('alpha'.codeUnits),
      ),
      BundleInput(
        versionId: 'v2',
        bytes: Uint8List.fromList('bravo!'.codeUnits),
      ),
    ]);
    // Last 2 bytes of file one plus first 3 bytes of file two.
    expect(bundleRange(packed.bytes, 3, 5), 'habra'.codeUnits);
  });
}
