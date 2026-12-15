import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/vault/parity.dart';

Uint8List _randomBytes(Random random, int length) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) random.nextInt(256)]);

List<Uint8List> _randomShards(Random random, int count, int length) =>
    [for (var i = 0; i < count; i++) _randomBytes(random, length)];

void main() {
  group('GF(256)', () {
    test('multiply by 1 is identity and by 0 is 0', () {
      for (var value = 0; value < 256; value++) {
        expect(Gf256.multiply(value, 1), value);
        expect(Gf256.multiply(value, 0), 0);
      }
    });

    test('every nonzero value is its own inverse pair', () {
      for (var value = 1; value < 256; value++) {
        expect(Gf256.multiply(value, Gf256.inverse(value)), 1);
        expect(Gf256.divide(value, value), 1);
        expect(Gf256.multiply(Gf256.divide(value, 7), 7), value);
      }
    });

    test('known products from polynomial 0x11d', () {
      // Doubling 128 overflows one bit, which the reduction folds back.
      expect(Gf256.multiply(2, 128), 0x1d);
      expect(Gf256.multiply(3, 3), 5);
      expect(Gf256.inverse(1), 1);
      expect(Gf256.inverse(2), 0x8e);
    });

    test('zero has no inverse or divisor', () {
      expect(() => Gf256.inverse(0), throwsArgumentError);
      expect(() => Gf256.divide(1, 0), throwsArgumentError);
      expect(() => Gf256.multiply(256, 1), throwsArgumentError);
    });
  });

  group('Reed-Solomon', () {
    const codec = ReedSolomon();
    final cases = <(int, int)>[
      (1, 2),
      (2, 2),
      (3, 1),
      (4, 2),
      (4, 3),
      (6, 3),
      (8, 4),
      (16, 8),
    ];

    for (final (k, parityCount) in cases) {
      test('k=$k parity=$parityCount survives losing any $parityCount shards',
          () {
        final random = Random(1000 + k * 31 + parityCount);
        for (var trial = 0; trial < 12; trial++) {
          final data = _randomShards(random, k, 41);
          final parity = codec.encode(data, parityCount);
          expect(parity, hasLength(parityCount));
          for (final shard in parity) {
            expect(shard.length, 41);
          }
          final all = [...data, ...parity];
          final total = all.length;
          final lost = <int>{
            for (var i = 0; i < parityCount; i++) random.nextInt(total),
          };
          while (lost.length < parityCount) {
            lost.add(random.nextInt(total));
          }
          final available = <int, Uint8List>{
            for (var i = 0; i < total; i++)
              if (!lost.contains(i)) i: all[i],
          };
          final repaired = codec.decode(available, k, total, 41);
          expect(repaired, all);
        }
      });

      test('k=$k parity=$parityCount fails below k shards', () {
        final random = Random(77 + k);
        final data = _randomShards(random, k, 9);
        final all = [...data, ...codec.encode(data, parityCount)];
        if (all.length < k + 1) return;
        final available = <int, Uint8List>{
          for (var i = 1; i < k; i++) i: all[i],
        };
        expect(
          () => codec.decode(available, k, all.length, 9),
          throwsA(isA<ParityRepairException>()),
        );
      });
    }

    test('decode with surplus shards rebuilds byte exact', () {
      final random = Random(5);
      final data = _randomShards(random, 4, 64);
      final all = [...data, ...codec.encode(data, 2)];
      final repaired = codec.decode(
        {for (var i = 0; i < all.length; i++) i: all[i]},
        4,
        all.length,
        64,
      );
      expect(repaired, all);
    });

    test('encode rejects ragged shards and oversized stripes', () {
      expect(
        () => codec.encode([Uint8List(3), Uint8List(4)], 2),
        throwsArgumentError,
      );
      expect(
        () => codec.encode(_randomShards(Random(1), 17, 4), 2),
        throwsArgumentError,
      );
      expect(
        () => codec.encode(_randomShards(Random(1), 4, 4), 9),
        throwsArgumentError,
      );
      expect(() => codec.encode(const [], 2), throwsArgumentError);
    });

    test('decode rejects wrong shard lengths and indexes', () {
      final data = _randomShards(Random(2), 2, 8);
      final all = [...data, ...codec.encode(data, 2)];
      expect(
        () => codec.decode({0: Uint8List(7), 1: all[1]}, 2, 4, 8),
        throwsArgumentError,
      );
      expect(
        () => codec.decode({9: all[0], 1: all[1]}, 2, 4, 8),
        throwsArgumentError,
      );
    });

    test('zero length shards round trip', () {
      final data = [Uint8List(0), Uint8List(0)];
      final parity = codec.encode(data, 2);
      expect(parity.map((shard) => shard.length), [0, 0]);
      final repaired = codec.decode({2: parity[0], 3: parity[1]}, 2, 4, 0);
      expect(repaired.map((shard) => shard.length), [0, 0, 0, 0]);
    });
  });

  test('parityStripes groups positions in consecutive stripes', () {
    expect(parityStripes(0, 4), isEmpty);
    expect(parityStripes(2, 4), [
      [0, 1],
    ]);
    expect(parityStripes(5, 4), [
      [0, 1, 2, 3],
      [4],
    ]);
    expect(parityStripes(8, 4), [
      [0, 1, 2, 3],
      [4, 5, 6, 7],
    ]);
  });

  test('pad and trim round trip a short shard', () {
    final shard = padToShardSize([1, 2, 3], 5);
    expect(shard, [1, 2, 3, 0, 0]);
    expect(trimShard(shard, 3), [1, 2, 3]);
    expect(() => padToShardSize([1, 2, 3, 4], 3), throwsArgumentError);
  });
}
