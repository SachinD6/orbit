/// A single satisfiable HTTP byte range. [endInclusive] is inclusive.
class ByteRange {
  const ByteRange(this.start, this.endInclusive)
      : assert(start >= 0),
        assert(endInclusive >= start);

  final int start;
  final int endInclusive;

  int get length => endInclusive - start + 1;

  @override
  bool operator ==(Object other) =>
      other is ByteRange &&
      other.start == start &&
      other.endInclusive == endInclusive;

  @override
  int get hashCode => Object.hash(start, endInclusive);

  @override
  String toString() => 'ByteRange($start, $endInclusive)';
}

/// Raised for a range that cannot be served with the file size at hand.
/// Multiple ranges fall here too: the server supports the single range form
/// only, and answers 416 rather than silently dropping all but one.
class RangeNotSatisfiable implements Exception {
  const RangeNotSatisfiable(this.reason);

  final String reason;

  @override
  String toString() => 'RangeNotSatisfiable($reason)';
}

final RegExp _rangeSpec = RegExp(r'^(\d*)-(\d*)$');

/// Parse a single-range `Range` header against [totalSize].
///
/// Returns null when the header is absent or malformed, in which case the
/// caller serves the full 200 response. Throws [RangeNotSatisfiable] for a
/// multiple range header or a range with no byte inside the file.
ByteRange? parseRangeHeader(String? header, int totalSize) {
  if (totalSize < 0) {
    throw ArgumentError.value(totalSize, 'totalSize');
  }
  if (header == null) return null;
  final equals = header.indexOf('=');
  if (equals <= 0) return null;
  if (header.substring(0, equals).trim().toLowerCase() != 'bytes') {
    return null;
  }
  final spec = header.substring(equals + 1).trim();
  if (spec.contains(',')) {
    throw const RangeNotSatisfiable('multiple ranges');
  }
  final match = _rangeSpec.firstMatch(spec);
  if (match == null) return null;
  final startText = match.group(1)!;
  final endText = match.group(2)!;
  if (startText.isEmpty) {
    if (endText.isEmpty) return null;
    return _parseSuffix(endText, totalSize);
  }
  return _parseStartEnd(startText, endText, totalSize);
}

ByteRange? _parseStartEnd(String startText, String endText, int totalSize) {
  final start = int.tryParse(startText);
  if (start == null) return null;
  if (totalSize == 0 || start >= totalSize) {
    throw const RangeNotSatisfiable('start beyond file');
  }
  if (endText.isEmpty) return ByteRange(start, totalSize - 1);
  final end = int.tryParse(endText);
  if (end == null || end < start) return null;
  return ByteRange(start, end >= totalSize ? totalSize - 1 : end);
}

ByteRange? _parseSuffix(String suffixText, int totalSize) {
  final suffix = int.tryParse(suffixText);
  if (suffix == null) return null;
  if (suffix == 0) {
    throw const RangeNotSatisfiable('zero length suffix');
  }
  if (totalSize == 0) {
    throw const RangeNotSatisfiable('empty file');
  }
  final start = suffix >= totalSize ? 0 : totalSize - suffix;
  return ByteRange(start, totalSize - 1);
}

String buildContentRange(int start, int endInclusive, int totalSize) =>
    'bytes $start-$endInclusive/$totalSize';

String buildUnsatisfiedContentRange(int totalSize) => 'bytes */$totalSize';
