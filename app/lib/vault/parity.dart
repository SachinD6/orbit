import 'dart:typed_data';

/// Parts per erasure stripe when parity is generated.
const int parityGroupSize = 4;

/// Parity shards per stripe when parity is generated.
const int parityShardCount = 2;

/// Repair failed because too few shards remain, or the selected shard
/// matrix is singular. Missing shards are an expected repair outcome,
/// so callers report this instead of treating it as corruption.
class ParityRepairException implements Exception {
  const ParityRepairException(this.message);

  final String message;

  @override
  String toString() => 'ParityRepairException: $message';
}

/// GF(256) arithmetic with primitive polynomial 0x11d and generator 2.
abstract final class Gf256 {
  static final Uint8List _expTable = _buildExpTable();
  static final Uint8List _logTable = _buildLogTable();

  static Uint8List _buildExpTable() {
    final table = Uint8List(512);
    var value = 1;
    for (var i = 0; i < 255; i++) {
      table[i] = value;
      value = _multiplyRaw(value, 2);
    }
    for (var i = 255; i < table.length; i++) {
      table[i] = table[i - 255];
    }
    return table;
  }

  static Uint8List _buildLogTable() {
    final table = Uint8List(256);
    var value = 1;
    for (var i = 0; i < 255; i++) {
      table[value] = i;
      value = _multiplyRaw(value, 2);
    }
    return table;
  }

  static int _multiplyRaw(int a, int b) {
    var result = 0;
    var left = a;
    var right = b;
    while (right > 0) {
      if (right & 1 != 0) result ^= left;
      right >>= 1;
      left <<= 1;
      if (left & 0x100 != 0) left ^= 0x11d;
    }
    return result & 0xff;
  }

  static void _checkByte(int value, String name) {
    if (value < 0 || value > 255) {
      throw ArgumentError.value(value, name);
    }
  }

  static int multiply(int a, int b) {
    _checkByte(a, 'a');
    _checkByte(b, 'b');
    if (a == 0 || b == 0) return 0;
    return _expTable[_logTable[a] + _logTable[b]];
  }

  static int divide(int a, int b) {
    _checkByte(a, 'a');
    _checkByte(b, 'b');
    if (b == 0) throw ArgumentError.value(b, 'b');
    if (a == 0) return 0;
    return _expTable[_logTable[a] - _logTable[b] + 255];
  }

  static int inverse(int a) {
    _checkByte(a, 'a');
    if (a == 0) throw ArgumentError.value(a, 'a');
    return _expTable[255 - _logTable[a]];
  }

  static int power(int a, int exponent) {
    _checkByte(a, 'a');
    if (exponent < 0) throw ArgumentError.value(exponent, 'exponent');
    if (exponent == 0) return 1;
    if (a == 0) return 0;
    return _expTable[(_logTable[a] * exponent) % 255];
  }
}

/// Systematic Reed-Solomon erasure coding over GF(256).
///
/// The first k encoded shards are the data shards themselves. Parity
/// shard i is a fixed coefficient row over the data shards, derived by
/// putting a Vandermonde matrix into systematic form, so any k of the
/// k + parity shards can rebuild the rest. Shard counts stay small on
/// purpose: at most [maxDataShards] data shards and [maxParityShards]
/// parity shards per stripe.
class ReedSolomon {
  const ReedSolomon();

  static const int maxDataShards = 16;
  static const int maxParityShards = 8;

  /// Returns [parityCount] parity shards for equally long [shards].
  List<Uint8List> encode(List<Uint8List> shards, int parityCount) {
    _checkDataCount(shards.length);
    _checkParityCount(parityCount);
    if (parityCount == 0) return const <Uint8List>[];
    final shardLength = shards.first.length;
    for (final shard in shards) {
      if (shard.length != shardLength) {
        throw ArgumentError('all shards must have the same length');
      }
    }
    final rows = _systematicRows(shards.length, shards.length + parityCount);
    return [
      for (var p = 0; p < parityCount; p++)
        _combine(rows[shards.length + p], shards),
    ];
  }

  /// Rebuilds all [totalCount] shards from [available], keyed by shard
  /// index in the encoded set. Throws [ParityRepairException] when fewer
  /// than [k] shards are present.
  List<Uint8List> decode(
    Map<int, Uint8List> available,
    int k,
    int totalCount,
    int shardLength,
  ) {
    _checkDataCount(k);
    if (totalCount < k || totalCount - k > maxParityShards) {
      throw ArgumentError.value(totalCount, 'totalCount');
    }
    if (shardLength < 0) {
      throw ArgumentError.value(shardLength, 'shardLength');
    }
    for (final entry in available.entries) {
      if (entry.key < 0 || entry.key >= totalCount) {
        throw ArgumentError.value(entry.key, 'available index');
      }
      if (entry.value.length != shardLength) {
        throw ArgumentError('available shards must have length $shardLength');
      }
    }
    if (available.length < k) {
      throw ParityRepairException(
        'need at least $k shards to repair, have ${available.length}',
      );
    }
    final rows = _systematicRows(k, totalCount);
    final selected = available.keys.toList()..sort();
    selected.length = k;
    final inverse = _invert([for (final index in selected) rows[index]]);
    final dataShards = [
      for (var j = 0; j < k; j++)
        _combine(inverse[j], [for (final index in selected) available[index]!]),
    ];
    return [
      ...dataShards,
      for (var index = k; index < totalCount; index++)
        _combine(rows[index], dataShards),
    ];
  }

  static void _checkDataCount(int k) {
    if (k < 1 || k > maxDataShards) {
      throw ArgumentError.value(k, 'k');
    }
  }

  static void _checkParityCount(int parityCount) {
    if (parityCount < 0 || parityCount > maxParityShards) {
      throw ArgumentError.value(parityCount, 'parityCount');
    }
  }

  static Uint8List _combine(List<int> coefficients, List<Uint8List> shards) {
    final length = shards.first.length;
    final result = Uint8List(length);
    for (var s = 0; s < shards.length; s++) {
      final coefficient = coefficients[s];
      if (coefficient == 0) continue;
      final shard = shards[s];
      if (coefficient == 1) {
        for (var i = 0; i < length; i++) {
          result[i] ^= shard[i];
        }
      } else {
        final table = _multiplicationTable(coefficient);
        for (var i = 0; i < length; i++) {
          result[i] ^= table[shard[i]];
        }
      }
    }
    return result;
  }

  static Uint8List _multiplicationTable(int coefficient) {
    final table = Uint8List(256);
    for (var value = 0; value < 256; value++) {
      table[value] = Gf256.multiply(coefficient, value);
    }
    return table;
  }

  /// Systematic generator rows: an identity block of k rows over a
  /// parity block. Built from a Vandermonde matrix with distinct
  /// nonzero x values, which keeps every k row subset invertible.
  static List<List<int>> _systematicRows(int k, int totalCount) {
    final vandermonde = [
      for (var row = 0; row < totalCount; row++)
        [for (var col = 0; col < k; col++) Gf256.power(row + 1, col)],
    ];
    final topInverse = _invert(vandermonde.sublist(0, k));
    return [
      for (final row in vandermonde) _multiplyRowByMatrix(row, topInverse),
    ];
  }

  static List<int> _multiplyRowByMatrix(
    List<int> row,
    List<List<int>> matrix,
  ) {
    final width = matrix.first.length;
    return [
      for (var col = 0; col < width; col++)
        _dot(row, [for (final entry in matrix) entry[col]]),
    ];
  }

  static int _dot(List<int> left, List<int> right) {
    var result = 0;
    for (var i = 0; i < left.length; i++) {
      result ^= Gf256.multiply(left[i], right[i]);
    }
    return result;
  }

  /// Inverts a square matrix over GF(256) by Gaussian elimination.
  static List<List<int>> _invert(List<List<int>> matrix) {
    final size = matrix.length;
    final rows = [
      for (var i = 0; i < size; i++)
        [...matrix[i], for (var j = 0; j < size; j++) i == j ? 1 : 0],
    ];
    for (var col = 0; col < size; col++) {
      _pivot(rows, col);
      _normalizeRow(rows[col], rows[col][col]);
      for (var row = 0; row < size; row++) {
        if (row == col || rows[row][col] == 0) continue;
        _eliminate(rows[row], rows[col], rows[row][col]);
      }
    }
    return [for (final row in rows) row.sublist(size)];
  }

  static void _pivot(List<List<int>> rows, int col) {
    for (var row = col; row < rows.length; row++) {
      if (rows[row][col] == 0) continue;
      if (row != col) {
        final swap = rows[col];
        rows[col] = rows[row];
        rows[row] = swap;
      }
      return;
    }
    throw const ParityRepairException('shard matrix is singular');
  }

  static void _normalizeRow(List<int> row, int pivot) {
    final scale = Gf256.inverse(pivot);
    if (scale == 1) return;
    for (var i = 0; i < row.length; i++) {
      row[i] = Gf256.multiply(row[i], scale);
    }
  }

  static void _eliminate(List<int> row, List<int> pivotRow, int factor) {
    for (var i = 0; i < row.length; i++) {
      row[i] ^= Gf256.multiply(factor, pivotRow[i]);
    }
  }
}

/// Part positions grouped into consecutive stripes of at most
/// [groupSize]. Parity protects a stripe, so a lost part is one lost
/// data shard inside its stripe.
List<List<int>> parityStripes(int partCount, int groupSize) {
  if (partCount < 0) throw ArgumentError.value(partCount, 'partCount');
  if (groupSize < 1 || groupSize > ReedSolomon.maxDataShards) {
    throw ArgumentError.value(groupSize, 'groupSize');
  }
  return [
    for (var start = 0; start < partCount; start += groupSize)
      [
        for (var position = start;
            position < partCount && position < start + groupSize;
            position++)
          position,
      ],
  ];
}

/// Copies [bytes] into a shard of [shardSize] bytes, zero padded.
Uint8List padToShardSize(List<int> bytes, int shardSize) {
  if (shardSize < 0) throw ArgumentError.value(shardSize, 'shardSize');
  if (bytes.length > shardSize) {
    throw ArgumentError('shard input is longer than $shardSize bytes');
  }
  final shard = Uint8List(shardSize);
  shard.setAll(0, bytes);
  return shard;
}

/// The first [length] bytes of a reconstructed [shard].
Uint8List trimShard(Uint8List shard, int length) {
  if (length < 0 || length > shard.length) {
    throw ArgumentError.value(length, 'length');
  }
  return Uint8List.sublistView(shard, 0, length);
}
