import 'dart:typed_data';

const int maxLegacyChars = 200000;
const int maxLegacySlides = 200;
const int maxLegacyStreamBytes = 64 * 1024 * 1024;

const String legacyParsedNotice =
    'Legacy format. Showing extracted text. Formatting and media may be missing.';
const String legacyRecoveredNotice =
    'Legacy format. Showing recovered text. Formatting and some content may be missing.';

const List<int> _cp1252High = [
  0x20AC,
  0x0081,
  0x201A,
  0x0192,
  0x201E,
  0x2026,
  0x2020,
  0x2021,
  0x02C6,
  0x2030,
  0x0160,
  0x2039,
  0x0152,
  0x008D,
  0x017D,
  0x008F,
  0x0090,
  0x2018,
  0x2019,
  0x201C,
  0x201D,
  0x2022,
  0x2013,
  0x2014,
  0x02DC,
  0x2122,
  0x0161,
  0x203A,
  0x0153,
  0x009D,
  0x017E,
  0x0178,
];

int cp1252CodeUnit(int byte) {
  if (byte >= 0x80 && byte <= 0x9F) return _cp1252High[byte - 0x80];
  return byte & 0xFF;
}

String decodeCp1252(Uint8List bytes, {int start = 0, int? end}) {
  final limit = end == null
      ? bytes.length
      : (end > bytes.length ? bytes.length : end);
  final out = StringBuffer();
  for (var index = start; index < limit; index++) {
    out.writeCharCode(cp1252CodeUnit(bytes[index]));
  }
  return out.toString();
}

class LegacyOfficeResult {
  const LegacyOfficeResult({
    this.text,
    this.message,
    this.detail,
    this.notice,
    this.format,
  });

  final String? text;
  final String? message;
  final String? detail;
  final String? notice;
  final String? format;
}

bool hasCompoundFileSignature(Uint8List bytes) {
  if (bytes.length < 8) return false;
  return bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0 &&
      bytes[4] == 0xA1 &&
      bytes[5] == 0xB1 &&
      bytes[6] == 0x1A &&
      bytes[7] == 0xE1;
}

String? sniffCompoundFileFormat(Uint8List bytes) {
  if (!hasCompoundFileSignature(bytes)) return null;
  try {
    final cfb = _CompoundFile.parse(bytes);
    if (cfb.encrypted) return 'encrypted';
    return cfb.kind;
  } on Object {
    return null;
  }
}

LegacyOfficeResult readLegacyOffice(String extensionOrKind, Uint8List bytes) {
  final hint = _legacyHint(extensionOrKind);
  if (hasCompoundFileSignature(bytes)) {
    try {
      final cfb = _CompoundFile.parse(bytes);
      if (cfb.encrypted) {
        return const LegacyOfficeResult(
          message: 'This document is password-protected',
          detail: 'Remove the password to preview it.',
          format: 'encrypted',
        );
      }
      final kind = cfb.kind ?? hint;
      switch (kind) {
        case 'ppt':
          return _extractLegacyPpt(cfb, bytes);
        case 'doc':
          return _extractLegacyDoc(cfb, bytes);
        case 'xls':
          return _extractLegacyXls(cfb, bytes);
      }
    } on Object {
      // Malformed compound file: fall through to recovered text scanning.
    }
  }
  return _fallbackLegacy(bytes, hint);
}

String _legacyHint(String raw) {
  var value = raw.toLowerCase();
  if (value.startsWith('.')) value = value.substring(1);
  return switch (value) {
    'ppt' || 'pps' || 'pot' => 'ppt',
    'doc' || 'dot' => 'doc',
    'xls' || 'xlt' => 'xls',
    _ => value,
  };
}

LegacyOfficeResult _fallbackLegacy(Uint8List bytes, String hint) {
  final lines = _recoverTextRuns(bytes);
  if (lines.isEmpty) {
    return LegacyOfficeResult(
      message: 'No readable text was found in this legacy file.',
      detail: 'Legacy formats can only be partially previewed.',
      format: hint,
    );
  }
  return _resultFromText(
    lines.join('\n'),
    notice: legacyRecoveredNotice,
    format: hint,
  );
}

LegacyOfficeResult _resultFromText(
  String text, {
  required String notice,
  required String format,
}) {
  final capped = _capLegacyText(text);
  final fullNotice = capped.truncated
      ? '$notice Preview truncated at $maxLegacyChars characters.'
      : notice;
  return LegacyOfficeResult(
    text: capped.text,
    notice: fullNotice,
    format: format,
  );
}

({String text, bool truncated}) _capLegacyText(String text) {
  if (text.length <= maxLegacyChars) {
    return (text: text, truncated: false);
  }
  return (
    text: text.substring(0, maxLegacyChars),
    truncated: true,
  );
}

LegacyOfficeResult _extractLegacyPpt(_CompoundFile cfb, Uint8List raw) {
  final entry = cfb.findStream('PowerPoint Document');
  if (entry == null) return _fallbackLegacy(raw, 'ppt');
  final stream = cfb.readStream(entry);
  try {
    final parsed = _parsePptStream(stream);
    final slides = _selectPptSlides(parsed);
    if (slides.isEmpty) {
      return const LegacyOfficeResult(
        message: 'No readable text was found in this presentation.',
        detail: 'Legacy formats can only be partially previewed.',
        format: 'ppt',
      );
    }
    final formatted = _formatPptSlides(slides);
    final notices = <String>[
      legacyParsedNotice,
      if (parsed.omitted) 'Only the first $maxLegacySlides slides were extracted.',
    ];
    return _resultFromText(
      formatted,
      notice: notices.join(' '),
      format: 'ppt',
    );
  } on _PptParseException {
    final lines = _recoverTextRuns(stream);
    if (lines.isNotEmpty) {
      return _resultFromText(
        lines.join('\n'),
        notice: legacyRecoveredNotice,
        format: 'ppt',
      );
    }
    return _fallbackLegacy(raw, 'ppt');
  }
}

LegacyOfficeResult _extractLegacyDoc(_CompoundFile cfb, Uint8List raw) {
  final entry = cfb.findStream('WordDocument');
  if (entry == null) return _fallbackLegacy(raw, 'doc');
  final wordDoc = cfb.readStream(entry);
  List<String>? pieceLines;
  try {
    pieceLines = _extractWordPieceLines(cfb, wordDoc);
  } on Object {
    pieceLines = null;
  }
  if (pieceLines != null && pieceLines.isNotEmpty) {
    return _resultFromText(
      pieceLines.join('\n'),
      notice: legacyParsedNotice,
      format: 'doc',
    );
  }
  final lines = _recoverTextRuns(wordDoc);
  if (lines.isEmpty) {
    return const LegacyOfficeResult(
      message: 'No readable text was found in this legacy file.',
      detail: 'Legacy formats can only be partially previewed.',
      format: 'doc',
    );
  }
  return _resultFromText(
    lines.join('\n'),
    notice: legacyRecoveredNotice,
    format: 'doc',
  );
}

LegacyOfficeResult _extractLegacyXls(_CompoundFile cfb, Uint8List raw) {
  final entry =
      cfb.findStream('Workbook') ?? cfb.findStream('Book');
  if (entry == null) return _fallbackLegacy(raw, 'xls');
  final stream = cfb.readStream(entry);
  final lines = _recoverTextRuns(stream);
  if (lines.isEmpty) {
    return const LegacyOfficeResult(
      message: 'No readable text was found in this legacy file.',
      detail: 'Legacy formats can only be partially previewed.',
      format: 'xls',
    );
  }
  return _resultFromText(
    lines.join('\n'),
    notice: legacyParsedNotice,
    format: 'xls',
  );
}

// Compound File Binary (OLE2)

const int _maxCfbDirectoryEntries = 8192;
const int _maxFatEntries = 1 << 22;
const int _maxRecordDepth = 64;
const int _maxPptRecords = 500000;

class _CfbException implements Exception {
  const _CfbException();
}

int _u16(Uint8List bytes, int offset) =>
    bytes[offset] | (bytes[offset + 1] << 8);

int _u32(Uint8List bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);

int _u64(Uint8List bytes, int offset) {
  final low = _u32(bytes, offset);
  final high = _u32(bytes, offset + 4);
  if (high > 0x001FFFFF) return 0x7FFFFFFFFFFFFFFF;
  return (high << 32) | low;
}

Uint8List _sectorBytes(
  Uint8List bytes,
  int sectorId,
  int sectorSize,
  int totalSectors,
) {
  if (sectorId < 0 || sectorId >= totalSectors) {
    throw const _CfbException();
  }
  final start = (sectorId + 1) * sectorSize;
  final end = start + sectorSize;
  if (end > bytes.length) throw const _CfbException();
  return Uint8List.sublistView(bytes, start, end);
}

Uint8List _readFatChain(
  Uint8List bytes,
  List<int> fat,
  int startSector,
  int sectorSize,
  int totalSectors, {
  required int byteLimit,
}) {
  if (byteLimit <= 0) return Uint8List(0);
  if (startSector > 0xFFFFFFFA) return Uint8List(0);
  final out = BytesBuilder(copy: false);
  final seen = <int>{};
  var sectorId = startSector;
  while (sectorId <= 0xFFFFFFFA) {
    if (!seen.add(sectorId) || seen.length > fat.length + 1) {
      throw const _CfbException();
    }
    final sector = _sectorBytes(bytes, sectorId, sectorSize, totalSectors);
    final remaining = byteLimit - out.length;
    if (remaining <= 0) break;
    if (sector.length > remaining) {
      out.add(Uint8List.sublistView(sector, 0, remaining));
      break;
    }
    out.add(sector);
    if (out.length >= byteLimit) break;
    if (sectorId >= fat.length) throw const _CfbException();
    sectorId = fat[sectorId];
  }
  return out.takeBytes();
}

int _u16leOrThrow(Uint8List bytes, int offset) => _u16(bytes, offset);

class _CfbEntry {
  const _CfbEntry({
    required this.name,
    required this.type,
    required this.startSector,
    required this.size,
  });

  final String name;
  final int type;
  final int startSector;
  final int size;
}

class _CompoundFile {
  _CompoundFile._({
    required this.bytes,
    required this.sectorSize,
    required this.miniSectorSize,
    required this.miniCutoff,
    required this.totalSectors,
    required List<int> fat,
    required List<int> miniFat,
    required Uint8List miniStream,
    required List<_CfbEntry> entries,
  })  : _fat = fat,
        _miniFat = miniFat,
        _miniStream = miniStream,
        _entries = entries;

  final Uint8List bytes;
  final int sectorSize;
  final int miniSectorSize;
  final int miniCutoff;
  final int totalSectors;
  final List<int> _fat;
  final List<int> _miniFat;
  final Uint8List _miniStream;
  final List<_CfbEntry> _entries;

  static _CompoundFile parse(Uint8List bytes) {
    if (!hasCompoundFileSignature(bytes) || bytes.length < 512) {
      throw const _CfbException();
    }
    final majorVersion = _u16(bytes, 26);
    final sectorShift = _u16(bytes, 30);
    final miniSectorShift = _u16(bytes, 32);
    if (sectorShift < 9 || sectorShift > 12) throw const _CfbException();
    if (miniSectorShift != 6) throw const _CfbException();
    final sectorSize = 1 << sectorShift;
    final miniSectorSize = 1 << miniSectorShift;
    if (bytes.length < sectorSize * 2) throw const _CfbException();
    final totalSectors = bytes.length ~/ sectorSize - 1;
    if (totalSectors <= 0) throw const _CfbException();

    final numFatSectors = _u32(bytes, 44);
    final firstDirSector = _u32(bytes, 48);
    final rawMiniCutoff = _u32(bytes, 56);
    final miniCutoff = rawMiniCutoff == 0 ? 4096 : rawMiniCutoff;
    final firstMiniFatSector = _u32(bytes, 60);
    final numMiniFatSectors = _u32(bytes, 64);
    final firstDifatSector = _u32(bytes, 68);
    final numDifatSectors = _u32(bytes, 72);
    if (numFatSectors > _maxFatEntries ||
        numMiniFatSectors > _maxFatEntries ||
        numDifatSectors > _maxFatEntries) {
      throw const _CfbException();
    }

    final fatSectorIds = <int>[];
    for (var i = 0; i < 109; i++) {
      final sectorId = _u32(bytes, 76 + i * 4);
      if (sectorId <= 0xFFFFFFFA) fatSectorIds.add(sectorId);
    }
    _collectDifatSectors(
      bytes,
      sectorSize,
      totalSectors,
      firstDifatSector,
      fatSectorIds,
    );

    final wantedFat = numFatSectors > 0 && numFatSectors < fatSectorIds.length
        ? numFatSectors
        : fatSectorIds.length;
    if (wantedFat <= 0 || wantedFat > _maxFatEntries) {
      throw const _CfbException();
    }
    final fat = <int>[];
    for (var i = 0; i < wantedFat; i++) {
      final sector = _sectorBytes(
        bytes,
        fatSectorIds[i],
        sectorSize,
        totalSectors,
      );
      final count = sectorSize ~/ 4;
      for (var j = 0; j < count; j++) {
        fat.add(_u32(sector, j * 4));
      }
      if (fat.length > _maxFatEntries) throw const _CfbException();
    }
    if (fat.isEmpty) throw const _CfbException();

    final directoryBytes = _readFatChain(
      bytes,
      fat,
      firstDirSector,
      sectorSize,
      totalSectors,
      byteLimit: _maxCfbDirectoryEntries * 128,
    );
    if (directoryBytes.isEmpty) throw const _CfbException();
    final entries = _parseDirectoryEntries(
      directoryBytes,
      majorVersion,
    );
    if (entries.isEmpty) throw const _CfbException();

    final miniFat = <int>[];
    if (firstMiniFatSector <= 0xFFFFFFFA && numMiniFatSectors > 0) {
      final limitSectors = numMiniFatSectors > 4096
          ? 4096
          : numMiniFatSectors;
      final miniFatBytes = _readFatChain(
        bytes,
        fat,
        firstMiniFatSector,
        sectorSize,
        totalSectors,
        byteLimit: limitSectors * sectorSize,
      );
      for (var offset = 0; offset + 4 <= miniFatBytes.length; offset += 4) {
        miniFat.add(_u32(miniFatBytes, offset));
        if (miniFat.length > _maxFatEntries) throw const _CfbException();
      }
    }

    _CfbEntry? root;
    for (final entry in entries) {
      if (entry.type == 5) {
        root = entry;
        break;
      }
    }
    var miniStream = Uint8List(0);
    if (root != null && root.size > 0) {
      if (root.size > maxLegacyStreamBytes) throw const _CfbException();
      miniStream = _readFatChain(
        bytes,
        fat,
        root.startSector,
        sectorSize,
        totalSectors,
        byteLimit: root.size,
      );
      if (miniStream.isEmpty) throw const _CfbException();
    }
    if (miniFat.isNotEmpty && miniStream.isEmpty) {
      throw const _CfbException();
    }

    return _CompoundFile._(
      bytes: bytes,
      sectorSize: sectorSize,
      miniSectorSize: miniSectorSize,
      miniCutoff: miniCutoff,
      totalSectors: totalSectors,
      fat: fat,
      miniFat: miniFat,
      miniStream: miniStream,
      entries: entries,
    );
  }

  static void _collectDifatSectors(
    Uint8List bytes,
    int sectorSize,
    int totalSectors,
    int firstDifatSector,
    List<int> fatSectorIds,
  ) {
    var difatSector = firstDifatSector;
    final seen = <int>{};
    while (difatSector <= 0xFFFFFFFA) {
      if (!seen.add(difatSector) || seen.length > 4096) {
        throw const _CfbException();
      }
      final sector = _sectorBytes(
        bytes,
        difatSector,
        sectorSize,
        totalSectors,
      );
      final entries = sectorSize ~/ 4 - 1;
      for (var i = 0; i < entries; i++) {
        final id = _u32(sector, i * 4);
        if (id <= 0xFFFFFFFA) fatSectorIds.add(id);
        if (fatSectorIds.length > _maxFatEntries) {
          throw const _CfbException();
        }
      }
      difatSector = _u32(sector, entries * 4);
    }
  }

  static List<_CfbEntry> _parseDirectoryEntries(
    Uint8List directory,
    int majorVersion,
  ) {
    final entries = <_CfbEntry>[];
    for (var offset = 0; offset + 128 <= directory.length; offset += 128) {
      if (entries.length >= _maxCfbDirectoryEntries) {
        throw const _CfbException();
      }
      final type = directory[offset + 66];
      if (type == 0) continue;
      final nameLength = _u16(directory, offset + 64);
      final units = nameLength >= 2 ? nameLength ~/ 2 - 1 : 0;
      final nameUnits = <int>[];
      for (var i = 0; i < units && i < 32; i++) {
        final unit = _u16(directory, offset + i * 2);
        if (unit == 0) break;
        nameUnits.add(unit);
      }
      final name = String.fromCharCodes(nameUnits);
      final startSector = _u32(directory, offset + 116);
      final size = majorVersion >= 4
          ? _u64(directory, offset + 120)
          : _u32(directory, offset + 120);
      entries.add(
        _CfbEntry(
          name: name,
          type: type,
          startSector: startSector,
          size: size,
        ),
      );
    }
    return entries;
  }

  bool get encrypted =>
      findStream('EncryptionInfo') != null ||
      findStream('EncryptedPackage') != null;

  String? get kind {
    if (findStream('PowerPoint Document') != null) return 'ppt';
    if (findStream('WordDocument') != null) return 'doc';
    if (findStream('Workbook') != null || findStream('Book') != null) {
      return 'xls';
    }
    return null;
  }

  _CfbEntry? findStream(String name) {
    final wanted = name.toLowerCase();
    for (final entry in _entries) {
      if (entry.type == 2 && entry.name.toLowerCase() == wanted) {
        return entry;
      }
    }
    return null;
  }

  Uint8List readStream(
    _CfbEntry entry, {
    int maxBytes = maxLegacyStreamBytes,
  }) {
    final limit = entry.size < maxBytes ? entry.size : maxBytes;
    if (limit <= 0) return Uint8List(0);
    if (entry.size < miniCutoff) {
      return _readMiniStream(entry, limit);
    }
    return _readFatChain(
      bytes,
      _fat,
      entry.startSector,
      sectorSize,
      totalSectors,
      byteLimit: limit,
    );
  }

  Uint8List _readMiniStream(_CfbEntry entry, int limit) {
    if (_miniStream.isEmpty || _miniFat.isEmpty) {
      throw const _CfbException();
    }
    final out = BytesBuilder(copy: false);
    final seen = <int>{};
    var sectorId = entry.startSector;
    while (sectorId <= 0xFFFFFFFA && out.length < limit) {
      if (!seen.add(sectorId) || seen.length > _miniFat.length + 1) {
        throw const _CfbException();
      }
      final offset = sectorId * miniSectorSize;
      if (offset < 0 || offset >= _miniStream.length) {
        throw const _CfbException();
      }
      final end = offset + miniSectorSize;
      final takeEnd =
          end <= _miniStream.length ? end : _miniStream.length;
      var chunk = Uint8List.sublistView(_miniStream, offset, takeEnd);
      final remaining = limit - out.length;
      if (chunk.length > remaining) {
        chunk = Uint8List.sublistView(chunk, 0, remaining);
      }
      out.add(chunk);
      if (out.length >= limit) break;
      if (sectorId >= _miniFat.length) throw const _CfbException();
      sectorId = _miniFat[sectorId];
    }
    return out.takeBytes();
  }
}

// PowerPoint binary records

const int _rtSlide = 0x03EE;
const int _rtNotes = 0x03F0;
const int _rtMainMaster = 0x03F8;
const int _rtHandout = 0x0FC9;
const int _rtDocument = 0x03E8;
const int _rtSlidePersistAtom = 0x03F3;
const int _rtTextCharsAtom = 0x0FA0;
const int _rtTextBytesAtom = 0x0FA8;
const int _rtSlideListWithText = 0x0FF0;

class _PptParseException implements Exception {
  const _PptParseException();
}

class _PptHeader {
  const _PptHeader(this.ver, this.instance, this.type, this.length);

  final int ver;
  final int instance;
  final int type;
  final int length;
}

class _PptWalkState {
  int records = 0;
}

class _PptParsed {
  _PptParsed({
    required this.slideSlides,
    required this.outlineSlides,
    required this.omitted,
  });

  final List<List<String>> slideSlides;
  final List<List<String>> outlineSlides;
  final bool omitted;
}

_PptHeader _readPptHeader(Uint8List data, int offset, int end) {
  if (offset + 8 > end) throw const _PptParseException();
  final first = _u16leOrThrow(data, offset);
  final type = _u16leOrThrow(data, offset + 2);
  final length = _u32(data, offset + 4);
  final header = _PptHeader(first & 0xF, first >> 4, type, length);
  return header;
}

_PptParsed _parsePptStream(Uint8List stream) {
  final state = _PptWalkState();
  final slideSlides = <List<String>>[];
  final outlineSlides = <List<String>>[];
  var omitted = false;
  var offset = 0;
  while (offset + 8 <= stream.length) {
    final header = _readPptHeader(stream, offset, stream.length);
    state.records++;
    if (state.records > _maxPptRecords) throw const _PptParseException();
    final bodyStart = offset + 8;
    final bodyEnd = bodyStart + header.length;
    if (bodyEnd > stream.length) throw const _PptParseException();
    if (header.type == _rtSlide && header.ver == 0xF) {
      if (slideSlides.length >= maxLegacySlides) {
        omitted = true;
      } else {
        slideSlides.add(
          _collectSlideLines(stream, bodyStart, bodyEnd, state, 0),
        );
      }
    } else if (header.type == _rtDocument && header.ver == 0xF) {
      _findOutlineSlides(
        stream,
        bodyStart,
        bodyEnd,
        state,
        1,
        outlineSlides,
      );
    } else if (header.type == _rtSlideListWithText &&
        header.ver == 0xF &&
        header.instance == 0) {
      _parseOutlineSlideList(
        stream,
        bodyStart,
        bodyEnd,
        state,
        1,
        outlineSlides,
      );
    }
    offset = bodyEnd;
  }
  return _PptParsed(
    slideSlides: slideSlides,
    outlineSlides: outlineSlides,
    omitted: omitted,
  );
}

List<String> _collectSlideLines(
  Uint8List data,
  int start,
  int end,
  _PptWalkState state,
  int depth,
) {
  final lines = <String>[];
  _walkPptRecords(
    data,
    start,
    end,
    depth,
    state,
    (type, ver, bodyStart, bodyEnd) {
      if (type == _rtTextCharsAtom) {
        lines.addAll(
          _normalizeBinaryText(
            _decodeUtf16leBytes(
              Uint8List.sublistView(data, bodyStart, bodyEnd),
            ),
          ),
        );
      } else if (type == _rtTextBytesAtom) {
        lines.addAll(
          _normalizeBinaryText(
            decodeCp1252(
              data,
              start: bodyStart,
              end: bodyEnd,
            ),
          ),
        );
      }
    },
  );
  return lines;
}

void _walkPptRecords(
  Uint8List data,
  int start,
  int end,
  int depth,
  _PptWalkState state,
  void Function(int type, int ver, int bodyStart, int bodyEnd) onAtom,
) {
  if (depth > _maxRecordDepth) throw const _PptParseException();
  var offset = start;
  while (offset < end) {
    if (end - offset < 8) throw const _PptParseException();
    final header = _readPptHeader(data, offset, end);
    state.records++;
    if (state.records > _maxPptRecords) throw const _PptParseException();
    final bodyStart = offset + 8;
    final bodyEnd = bodyStart + header.length;
    if (bodyEnd > end) throw const _PptParseException();
    if (header.type == _rtNotes ||
        header.type == _rtMainMaster ||
        header.type == _rtHandout) {
      offset = bodyEnd;
      continue;
    }
    if (header.ver == 0xF) {
      _walkPptRecords(
        data,
        bodyStart,
        bodyEnd,
        depth + 1,
        state,
        onAtom,
      );
    } else {
      onAtom(header.type, header.ver, bodyStart, bodyEnd);
    }
    offset = bodyEnd;
  }
}

void _findOutlineSlides(
  Uint8List data,
  int start,
  int end,
  _PptWalkState state,
  int depth,
  List<List<String>> outlineSlides,
) {
  if (depth > _maxRecordDepth) throw const _PptParseException();
  var offset = start;
  while (offset < end) {
    if (end - offset < 8) throw const _PptParseException();
    final header = _readPptHeader(data, offset, end);
    state.records++;
    if (state.records > _maxPptRecords) throw const _PptParseException();
    final bodyStart = offset + 8;
    final bodyEnd = bodyStart + header.length;
    if (bodyEnd > end) throw const _PptParseException();
    if (header.type == _rtNotes ||
        header.type == _rtMainMaster ||
        header.type == _rtHandout) {
      offset = bodyEnd;
      continue;
    }
    if (header.type == _rtSlideListWithText &&
        header.ver == 0xF &&
        header.instance == 0) {
      _parseOutlineSlideList(
        data,
        bodyStart,
        bodyEnd,
        state,
        depth + 1,
        outlineSlides,
      );
    } else if (header.ver == 0xF) {
      _findOutlineSlides(
        data,
        bodyStart,
        bodyEnd,
        state,
        depth + 1,
        outlineSlides,
      );
    }
    offset = bodyEnd;
  }
}

void _parseOutlineSlideList(
  Uint8List data,
  int start,
  int end,
  _PptWalkState state,
  int depth,
  List<List<String>> outlineSlides,
) {
  if (depth > _maxRecordDepth) throw const _PptParseException();
  var offset = start;
  List<String>? current;
  while (offset < end) {
    if (end - offset < 8) throw const _PptParseException();
    final header = _readPptHeader(data, offset, end);
    state.records++;
    if (state.records > _maxPptRecords) throw const _PptParseException();
    final bodyStart = offset + 8;
    final bodyEnd = bodyStart + header.length;
    if (bodyEnd > end) throw const _PptParseException();
    if (header.type == _rtSlidePersistAtom) {
      final created = <String>[];
      current = created;
      if (outlineSlides.length < maxLegacySlides) {
        outlineSlides.add(created);
      }
    } else if (header.type == _rtTextCharsAtom) {
      current ??= _startOutlineSlide(outlineSlides);
      current?.addAll(
        _normalizeBinaryText(
          _decodeUtf16leBytes(
            Uint8List.sublistView(data, bodyStart, bodyEnd),
          ),
        ),
      );
    } else if (header.type == _rtTextBytesAtom) {
      current ??= _startOutlineSlide(outlineSlides);
      current?.addAll(
        _normalizeBinaryText(decodeCp1252(data, start: bodyStart, end: bodyEnd)),
      );
    } else if (header.ver == 0xF &&
        header.type != _rtNotes &&
        header.type != _rtMainMaster &&
        header.type != _rtHandout) {
      _walkPptRecords(
        data,
        bodyStart,
        bodyEnd,
        depth + 1,
        state,
        (type, ver, textStart, textEnd) {
          if (type == _rtTextCharsAtom || type == _rtTextBytesAtom) {
            current ??= _startOutlineSlide(outlineSlides);
            final text = type == _rtTextCharsAtom
                ? _decodeUtf16leBytes(
                    Uint8List.sublistView(data, textStart, textEnd),
                  )
                : decodeCp1252(data, start: textStart, end: textEnd);
            current?.addAll(_normalizeBinaryText(text));
          }
        },
      );
    }
    offset = bodyEnd;
  }
}

List<String>? _startOutlineSlide(List<List<String>> outlineSlides) {
  if (outlineSlides.length >= maxLegacySlides) return null;
  final lines = <String>[];
  outlineSlides.add(lines);
  return lines;
}

String _decodeUtf16leBytes(Uint8List bytes) {
  final out = StringBuffer();
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    out.writeCharCode(bytes[i] | (bytes[i + 1] << 8));
  }
  return out.toString();
}

List<String> _normalizeBinaryText(String raw) {
  final out = StringBuffer();
  for (final code in raw.codeUnits) {
    if (code == 0x0B || code == 0x0C || code == 0x0D) {
      out.write('\n');
    } else if (code == 0x0A) {
      out.write('\n');
    } else if (code == 0x09) {
      out.write('\t');
    } else if (code == 0x07) {
      out.write('\t');
    } else if (code < 0x20 || code == 0x7F) {
      continue;
    } else if (code >= 0x80 && code <= 0x9F) {
      continue;
    } else {
      out.writeCharCode(code);
    }
  }
  final lines = <String>[];
  for (final rawLine in out.toString().split('\n')) {
    final line = rawLine.trim();
    if (line.isNotEmpty) lines.add(line);
  }
  return lines;
}

List<List<String>> _selectPptSlides(_PptParsed parsed) {
  if (parsed.slideSlides.isNotEmpty) {
    final slides = <List<String>>[];
    for (var i = 0; i < parsed.slideSlides.length; i++) {
      final lines = parsed.slideSlides[i].isNotEmpty
          ? parsed.slideSlides[i]
          : (i < parsed.outlineSlides.length
              ? parsed.outlineSlides[i]
              : const <String>[]);
      if (lines.isNotEmpty) slides.add(lines);
    }
    if (slides.isNotEmpty) return slides;
  }
  return [
    for (final slide in parsed.outlineSlides)
      if (slide.isNotEmpty) slide,
  ];
}

String _formatPptSlides(List<List<String>> slides) {
  final out = StringBuffer();
  var slideNumber = 0;
  for (final lines in slides) {
    if (lines.isEmpty) continue;
    if (slideNumber > 0) out.writeln();
    slideNumber++;
    out.writeln('--- Slide $slideNumber ---');
    for (final line in lines) {
      out.writeln(line);
    }
  }
  return out.toString().trim();
}

// Word binary piece table

List<String>? _extractWordPieceLines(
  _CompoundFile cfb,
  Uint8List wordDoc,
) {
  if (wordDoc.length < 0x1AA) return null;
  if (_u16(wordDoc, 0) != 0xA5EC) return null;
  final nFib = _u16(wordDoc, 2);
  if (nFib < 0x00C1) return null;
  final flags = _u16(wordDoc, 0x0A);
  final tableName = (flags & 0x0200) != 0 ? '1Table' : '0Table';
  final tableEntry = cfb.findStream(tableName);
  if (tableEntry == null) return null;
  final table = cfb.readStream(tableEntry);
  const fcClxOffset = 0x01A2;
  final fcClx = _u32(wordDoc, fcClxOffset);
  final lcbClx = _u32(wordDoc, fcClxOffset + 4);
  if (lcbClx == 0 || lcbClx > table.length) return null;
  if (fcClx > table.length - lcbClx) return null;
  final clx = Uint8List.sublistView(table, fcClx, fcClx + lcbClx);
  final pcdt = _findPieceTable(clx);
  if (pcdt == null) return null;
  final plc = Uint8List.sublistView(clx, pcdt.offset, pcdt.offset + pcdt.length);
  if (plc.length < 4 || (plc.length - 4) % 12 != 0) return null;
  final count = (plc.length - 4) ~/ 12;
  if (count <= 0 || count > 100000) return null;
  final out = StringBuffer();
  final pcdBase = (count + 1) * 4;
  for (var i = 0; i < count; i++) {
    final cpStart = _u32(plc, i * 4);
    final cpEnd = _u32(plc, (i + 1) * 4);
    if (cpEnd < cpStart) return null;
    final charCount = cpEnd - cpStart;
    if (charCount == 0) continue;
    if (charCount > 5000000) return null;
    final pcdOffset = pcdBase + i * 8;
    final fcRaw = _u32(plc, pcdOffset + 2);
    final compressed = (fcRaw & 0x40000000) != 0;
    var fileOffset = fcRaw & 0x3FFFFFFF;
    if (compressed) fileOffset ~/= 2;
    final byteCount = compressed ? charCount : charCount * 2;
    if (fileOffset < 0 || fileOffset + byteCount > wordDoc.length) {
      return null;
    }
    final chunk = Uint8List.sublistView(
      wordDoc,
      fileOffset,
      fileOffset + byteCount,
    );
    out.write(
      compressed ? decodeCp1252(chunk) : _decodeUtf16leBytes(chunk),
    );
    if (out.length > maxLegacyChars * 2) break;
  }
  return _normalizeBinaryText(out.toString());
}

({int offset, int length})? _findPieceTable(Uint8List clx) {
  var offset = 0;
  while (offset < clx.length) {
    final marker = clx[offset];
    if (marker == 0x01) {
      if (offset + 3 > clx.length) return null;
      final size = _u16(clx, offset + 1);
      offset += 3 + size;
      if (offset > clx.length) return null;
    } else if (marker == 0x02) {
      if (offset + 5 > clx.length) return null;
      final length = _u32(clx, offset + 1);
      final start = offset + 5;
      if (length == 0 || start + length > clx.length) return null;
      return (offset: start, length: length);
    } else {
      return null;
    }
  }
  return null;
}

// Heuristic text recovery for malformed legacy files

List<String> recoverLegacyTextLines(Uint8List bytes) =>
    _recoverTextRuns(bytes);

List<String> _recoverTextRuns(Uint8List bytes) {
  final lines = <String>[];
  var index = 0;
  var total = 0;
  while (index < bytes.length && total < maxLegacyChars) {
    final run = _runAt(bytes, index);
    if (run == null) {
      index++;
      continue;
    }
    final parts = _normalizeBinaryText(run.text);
    for (final part in parts) {
      if (!_looksLikeText(part)) continue;
      lines.add(part);
      total += part.length + 1;
      if (total >= maxLegacyChars) break;
    }
    index = run.end > index ? run.end : index + 1;
  }
  return lines;
}

({String text, int end})? _runAt(Uint8List bytes, int start) {
  final little = _utf16RunAt(bytes, start, littleEndian: true);
  if (little != null) return little;
  final big = _utf16RunAt(bytes, start, littleEndian: false);
  if (big != null) return big;
  final cp = _cp1252RunAt(bytes, start);
  if (cp != null) return cp;
  return null;
}

({String text, int end})? _utf16RunAt(
  Uint8List bytes,
  int start, {
  required bool littleEndian,
}) {
  if (start + 3 >= bytes.length) return null;
  var index = start;
  var pairs = 0;
  var lowCodeUnits = 0;
  var highPairs = 0;
  var asciiBytePairs = 0;
  final out = StringBuffer();
  while (index + 1 < bytes.length) {
    final first = bytes[index];
    final second = bytes[index + 1];
    final code = littleEndian
        ? first | (second << 8)
        : (first << 8) | second;
    final allowed = _isPrintableUnit(code);
    if (!allowed) break;
    if (pairs == 0 && code > 0xFF) return null;
    if (code <= 0xFF) {
      lowCodeUnits++;
    } else {
      highPairs++;
      if (_isAsciiPrintableByte(first) && _isAsciiPrintableByte(second)) {
        asciiBytePairs++;
      }
    }
    out.writeCharCode(code);
    index += 2;
    pairs++;
  }
  if (pairs < 2 || lowCodeUnits < 2 || lowCodeUnits * 2 < pairs) return null;
  if (highPairs > 0 && asciiBytePairs * 2 > highPairs) return null;
  return (text: out.toString(), end: index);
}

bool _isAsciiPrintableByte(int byte) => byte >= 0x20 && byte <= 0x7E;

bool _isPrintableUnit(int code) {
  if (code == 0x09 ||
      code == 0x0A ||
      code == 0x0B ||
      code == 0x0C ||
      code == 0x0D) {
    return true;
  }
  if (code < 0x20 || code == 0x7F) return false;
  if (code >= 0x80 && code <= 0x9F) return false;
  if (code >= 0xD800 && code <= 0xDFFF) return false;
  if (code == 0xFFFD || code == 0xFEFF) return false;
  return true;
}

({String text, int end})? _cp1252RunAt(Uint8List bytes, int start) {
  if (start >= bytes.length) return null;
  var index = start;
  while (index < bytes.length) {
    final byte = bytes[index];
    final printable = (byte >= 0x20 && byte <= 0x7E) ||
        byte == 0x09 ||
        byte == 0x0A ||
        byte == 0x0D ||
        byte >= 0xA0 ||
        (byte >= 0x80 &&
            byte <= 0x9F &&
            byte != 0x81 &&
            byte != 0x8D &&
            byte != 0x8F &&
            byte != 0x90 &&
            byte != 0x9D);
    if (!printable) break;
    index++;
  }
  if (index - start < 3) return null;
  return (
    text: decodeCp1252(bytes, start: start, end: index),
    end: index,
  );
}

bool _looksLikeText(String text) {
  final trimmed = text.trim();
  if (trimmed.length < 4) return false;
  var letters = 0;
  var alphanumeric = 0;
  var nonSpace = 0;
  for (final code in trimmed.runes) {
    final isLetter = _isTextLetter(code);
    final isDigit = code >= 0x30 && code <= 0x39;
    if (isLetter) letters++;
    if (isLetter || isDigit) alphanumeric++;
    if (code != 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) {
      nonSpace++;
    }
  }
  return letters >= 2 && alphanumeric * 2 >= nonSpace;
}

bool _isTextLetter(int code) {
  if ((code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A)) {
    return true;
  }
  if (code >= 0xC0 && code <= 0x24F) return code != 0xD7 && code != 0xF7;
  if (code >= 0x370 && code <= 0x1FFF) return true;
  if (code >= 0x3040 && code <= 0xD7AF) return true;
  return false;
}
