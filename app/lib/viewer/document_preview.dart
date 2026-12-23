import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'legacy_office.dart';

const int maxTextPreviewBytes = 1024 * 1024;
// Compressed container size limit. Decompression remains capped per part by
// maxArchiveEntryBytes and in total by maxExtractedChars.
const int maxArchiveBytes = 256 * 1024 * 1024;
const int maxArchiveEntries = 4000;
const int maxArchiveEntryBytes = 8 * 1024 * 1024;
const int maxExtractedChars = 200000;
const int maxSpreadsheetRows = 300;
const int maxSpreadsheetColumns = 100;
const int maxSpreadsheetCells = 5000;
const int maxSpreadsheetSheets = 40;
const int maxSlides = 200;
const int maxEpubChapters = 200;
const int maxHexPreviewBytes = 512;

const Set<String> textPreviewExtensions = {
  '.txt',
  '.md',
  '.markdown',
  '.log',
  '.csv',
  '.tsv',
  '.json',
  '.jsonc',
  '.yaml',
  '.yml',
  '.xml',
  '.svg',
  '.dart',
  '.js',
  '.mjs',
  '.cjs',
  '.jsx',
  '.ts',
  '.tsx',
  '.html',
  '.htm',
  '.css',
  '.scss',
  '.sass',
  '.less',
  '.py',
  '.java',
  '.kt',
  '.kts',
  '.c',
  '.h',
  '.cpp',
  '.cc',
  '.cxx',
  '.hpp',
  '.cs',
  '.go',
  '.rs',
  '.rb',
  '.php',
  '.sh',
  '.bash',
  '.zsh',
  '.ps1',
  '.sql',
  '.toml',
  '.ini',
  '.cfg',
  '.conf',
  '.properties',
  '.gradle',
  '.tex',
  '.rst',
  '.adoc',
  '.srt',
  '.vtt',
  '.m3u',
  '.ics',
  '.vcf',
};

const Set<String> _dotfileTextNames = {
  '.env',
  '.gitignore',
  '.gitattributes',
  '.editorconfig',
  '.dockerignore',
  '.npmrc',
  '.prettierrc',
  '.babelrc',
};

const Set<String> _proseExtensions = {
  '.txt',
  '.md',
  '.markdown',
  '.log',
  '.rst',
  '.adoc',
};

const Map<String, String> _documentKindsByExtension = {
  '.docx': 'docx',
  '.docm': 'docx',
  '.dotx': 'docx',
  '.dotm': 'docx',
  '.xlsx': 'xlsx',
  '.xlsm': 'xlsx',
  '.xltx': 'xlsx',
  '.xlsb': 'xlsb',
  '.pptx': 'pptx',
  '.pptm': 'pptx',
  '.ppsx': 'pptx',
  '.potx': 'pptx',
  '.doc': 'doc',
  '.xls': 'xls',
  '.ppt': 'ppt',
  '.pps': 'ppt',
  '.pot': 'ppt',
  '.odt': 'odt',
  '.ods': 'ods',
  '.odp': 'odp',
  '.odg': 'odg',
  '.ott': 'odt',
  '.ots': 'ods',
  '.otp': 'odp',
  '.fodt': 'fodt',
  '.fods': 'fods',
  '.fodp': 'fodp',
  '.fodg': 'fodg',
  '.rtf': 'rtf',
  '.epub': 'epub',
};

const Set<String> _odfKinds = {
  'odt',
  'ods',
  'odp',
  'odg',
  'fodt',
  'fods',
  'fodp',
  'fodg',
};

const Set<String> _flatOdfKinds = {'fodt', 'fods', 'fodp', 'fodg'};
const Set<String> _spreadsheetOdfKinds = {'ods', 'fods'};
const Set<String> _legacyKinds = {'doc', 'xls', 'ppt'};

class DocumentPreview {
  const DocumentPreview({
    required this.badge,
    this.text,
    this.message,
    this.detail,
    this.notice,
    this.monospace = false,
  });

  final String badge;
  final String? text;
  final String? message;
  final String? detail;
  final String? notice;
  final bool monospace;
}

class _PreviewFailure implements Exception {
  const _PreviewFailure(this.message);

  final String message;
}

class _TextSink {
  final StringBuffer _buffer = StringBuffer();
  int _length = 0;
  bool clipped = false;

  bool get isEmpty => _length == 0;

  void write(String text) {
    if (text.isEmpty) return;
    if (_length >= maxExtractedChars) {
      clipped = true;
      return;
    }
    final remaining = maxExtractedChars - _length;
    if (text.length > remaining) {
      _buffer.write(text.substring(0, remaining));
      _length = maxExtractedChars;
      clipped = true;
    } else {
      _buffer.write(text);
      _length += text.length;
    }
  }

  void line([String text = '']) {
    write(text);
    write('\n');
  }

  String take() => _buffer.toString().trim();
}

bool isSvgPreviewName(String name) => p.extension(name).toLowerCase() == '.svg';

bool isTextPreviewName(String name) {
  final base = p.basename(name).toLowerCase();
  if (_dotfileTextNames.contains(base) || base.startsWith('.env.')) {
    return true;
  }
  final extension = p.extension(base);
  if (textPreviewExtensions.contains(extension)) return true;
  if (extension.isEmpty) return true;
  if (base.startsWith('.') && !base.substring(1).contains('.')) return true;
  return false;
}

class _SniffResult {
  const _SniffResult(this.kind, {this.archive});

  final String kind;
  final Archive? archive;
}

DocumentPreview buildDocumentPreview(String fileName, Uint8List bytes) {
  final extension = p.extension(fileName).toLowerCase();
  final originalBadge = _badgeFor(fileName, extension);
  final base = p.basename(fileName).toLowerCase();
  try {
    final extensionKind = _documentKindsByExtension[extension];
    final sniffed = _sniffBytes(bytes, extensionKind);
    String? kind = extensionKind;
    var badge = originalBadge;
    String? sniffNotice;
    if (sniffed != null) {
      if (sniffed.kind == 'encrypted') {
        return DocumentPreview(
          badge: originalBadge,
          message: 'This document is password-protected',
          detail: 'Remove the password to preview it.',
        );
      }
      if (extensionKind == null ||
          !_sameKindFamily(extensionKind, sniffed.kind)) {
        kind = sniffed.kind;
        badge = _badgeForKind(sniffed.kind);
        sniffNotice =
            'Detected ${_displayNameForKind(sniffed.kind)} from file contents.';
      } else {
        kind = extensionKind;
      }
    }
    if (kind == null) {
      final knownTextExtension = extension.isNotEmpty &&
          (textPreviewExtensions.contains(extension) ||
              _dotfileTextNames.contains(base) ||
              base.startsWith('.env.'));
      if (isTextPreviewName(fileName) &&
          (knownTextExtension || _looksLikeTextBytes(bytes))) {
        kind = 'text';
      } else {
        kind = 'unknown';
      }
    }
    final preview = _extractByKind(
      kind,
      extension,
      fileName,
      badge,
      bytes,
      archive: sniffed?.archive,
    );
    return _attachNotice(preview, sniffNotice);
  } on _PreviewFailure catch (error) {
    return DocumentPreview(
      badge: originalBadge,
      message: error.message,
      detail: 'The file is still safe in your vault.',
    );
  } on Object {
    return DocumentPreview(
      badge: originalBadge,
      message: 'Could not read this file.',
      detail: 'The file is still safe in your vault.',
    );
  }
}

DocumentPreview _attachNotice(DocumentPreview preview, String? extra) {
  if (extra == null) return preview;
  final notice = preview.notice == null || preview.notice!.isEmpty
      ? extra
      : '$extra ${preview.notice}';
  return DocumentPreview(
    badge: preview.badge,
    text: preview.text,
    message: preview.message,
    detail: preview.detail,
    notice: notice,
    monospace: preview.monospace,
  );
}

DocumentPreview _extractByKind(
  String kind,
  String extension,
  String fileName,
  String badge,
  Uint8List bytes, {
  Archive? archive,
}) {
  if (_legacyKinds.contains(kind)) {
    final result = readLegacyOffice(kind, bytes);
    if (result.text == null) {
      return DocumentPreview(
        badge: badge,
        message: result.message ?? 'No readable text was found.',
        detail: result.detail,
        notice: result.notice,
      );
    }
    return DocumentPreview(
      badge: badge,
      text: result.text,
      notice: result.notice,
    );
  }
  switch (kind) {
    case 'docx':
      return _extractDocx(badge, bytes, archive: archive);
    case 'xlsx':
      return _extractXlsx(badge, bytes, archive: archive);
    case 'xlsb':
      return _extractXlsb(badge, bytes, archive: archive);
    case 'pptx':
      return _extractPptx(badge, bytes, archive: archive);
    case 'rtf':
      return _extractRtf(badge, bytes);
    case 'epub':
      return _extractEpub(badge, bytes, archive: archive);
    case 'text':
      return _extractText(fileName, extension, badge, bytes);
  }
  if (_flatOdfKinds.contains(kind)) {
    return _extractOdf(kind, badge, bytes, flat: true);
  }
  if (_odfKinds.contains(kind)) {
    return _extractOdf(kind, badge, bytes, flat: false, archive: archive);
  }
  return _extractUnknown(extension, badge, bytes);
}

_SniffResult? _sniffBytes(Uint8List bytes, String? extensionKind) {
  if (hasCompoundFileSignature(bytes)) {
    final format = sniffCompoundFileFormat(bytes);
    if (format != null) return _SniffResult(format);
    return null;
  }
  if (_hasZipSignature(bytes)) {
    final Archive archive;
    try {
      archive = _openArchive(bytes);
    } on _PreviewFailure {
      return null;
    }
    String? kind;
    try {
      kind = _classifyArchive(archive);
    } on Object {
      return null;
    }
    if (kind != null) return _SniffResult(kind, archive: archive);
    return null;
  }
  if (_hasRtfSignature(bytes)) return const _SniffResult('rtf');
  if (extensionKind != null && _flatOdfKinds.contains(extensionKind)) {
    return _SniffResult(extensionKind);
  }
  final flat = _detectFlatOdf(bytes);
  if (flat != null) return _SniffResult(flat);
  return null;
}

String? _classifyArchive(Archive archive) {
  if (_findEntry(archive, 'META-INF/container.xml') != null) {
    return 'epub';
  }
  final mimeEntry = _findEntry(archive, 'mimetype');
  if (mimeEntry != null && mimeEntry.size <= 512) {
    try {
      final mime = utf8
          .decode(_readEntry(mimeEntry, maxBytes: 512), allowMalformed: true)
          .trim()
          .toLowerCase();
      if (mime == 'application/epub+zip') return 'epub';
      final odf = _odfKindForMime(mime);
      if (odf != null) return odf;
    } on Object {
      // Fall through to folder and relationship detection.
    }
  }
  final names = [
    for (final file in archive.files)
      if (file.isFile) _normalizeZipPath(file.name).toLowerCase(),
  ];
  if (names.any((name) =>
      name == 'xl/workbook.bin' ||
      (name.startsWith('xl/') && name.endsWith('/workbook.bin')))) {
    return 'xlsb';
  }
  final contentTypes = _findEntry(archive, '[Content_Types].xml');
  if (contentTypes != null) {
    try {
      final raw = _decodeTextBytes(
        _readEntry(contentTypes, maxBytes: 512 * 1024),
      ).toLowerCase();
      if (raw.contains('wordprocessingml') ||
          raw.contains('application/vnd.ms-word')) {
        return 'docx';
      }
      if (raw.contains('spreadsheetml') ||
          raw.contains('application/vnd.ms-excel')) {
        return 'xlsx';
      }
      if (raw.contains('presentationml') ||
          raw.contains('application/vnd.ms-powerpoint')) {
        return 'pptx';
      }
    } on Object {
      // Fall through to relationship and folder detection.
    }
  }
  final rootRels = _parseRelationshipEntries(archive, '_rels/.rels', '');
  for (final rel in rootRels.values) {
    if (!_relTypeIs(rel.type, 'officeDocument')) continue;
    final target = rel.target.toLowerCase();
    if (target.startsWith('word/')) return 'docx';
    if (target.startsWith('xl/')) {
      return target.endsWith('.bin') ? 'xlsb' : 'xlsx';
    }
    if (target.startsWith('ppt/')) return 'pptx';
  }
  for (final name in names) {
    if (name.startsWith('word/')) return 'docx';
    if (name.startsWith('xl/')) return 'xlsx';
    if (name.startsWith('ppt/')) return 'pptx';
  }
  if (_findEntry(archive, 'content.xml') != null) return 'odt';
  return null;
}

String? _odfKindForMime(String mime) {
  if (mime.contains('opendocument.text')) return 'odt';
  if (mime.contains('opendocument.spreadsheet')) return 'ods';
  if (mime.contains('opendocument.presentation')) return 'odp';
  if (mime.contains('opendocument.graphics')) return 'odg';
  return null;
}

String? _detectFlatOdf(Uint8List bytes) {
  if (bytes.isEmpty) return null;
  final sampleBytes =
      bytes.length > 8192 ? Uint8List.sublistView(bytes, 0, 8192) : bytes;
  final String sample;
  try {
    sample = _decodeTextBytes(sampleBytes);
  } on Object {
    return null;
  }
  if (!sample.contains('urn:oasis:names:tc:opendocument')) return null;
  if (!sample.contains('<office:document')) return null;
  final lower = sample.toLowerCase();
  if (lower.contains('<office:spreadsheet')) return 'fods';
  if (lower.contains('<office:presentation')) return 'fodp';
  if (lower.contains('<office:drawing')) return 'fodg';
  if (lower.contains('<office:text')) return 'fodt';
  return null;
}

bool _sameKindFamily(String left, String right) {
  if (left == right) return true;
  if (_odfKinds.contains(left) && _odfKinds.contains(right)) {
    return _flatOdfKinds.contains(left) == _flatOdfKinds.contains(right);
  }
  return false;
}

String _badgeForKind(String kind) => switch (kind) {
      'docx' => 'DOCX',
      'xlsx' => 'XLSX',
      'xlsb' => 'XLSB',
      'pptx' => 'PPTX',
      'odt' => 'ODT',
      'ods' => 'ODS',
      'odp' => 'ODP',
      'odg' => 'ODG',
      'fodt' => 'FODT',
      'fods' => 'FODS',
      'fodp' => 'FODP',
      'fodg' => 'FODG',
      'rtf' => 'RTF',
      'epub' => 'EPUB',
      'ppt' => 'PPT',
      'doc' => 'DOC',
      'xls' => 'XLS',
      _ => 'FILE',
    };

String _displayNameForKind(String kind) => _badgeForKind(kind);

bool _hasZipSignature(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
    return false;
  }
  return (bytes[2] == 0x03 && bytes[3] == 0x04) ||
      (bytes[2] == 0x05 && bytes[3] == 0x06) ||
      (bytes[2] == 0x07 && bytes[3] == 0x08);
}

bool _hasRtfSignature(Uint8List bytes) {
  var index = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    index = 3;
  }
  while (index < bytes.length &&
      (bytes[index] == 0x20 ||
          bytes[index] == 0x09 ||
          bytes[index] == 0x0A ||
          bytes[index] == 0x0D)) {
    index++;
  }
  if (index + 5 > bytes.length) return false;
  return bytes[index] == 0x7B &&
      bytes[index + 1] == 0x5C &&
      (bytes[index + 2] == 0x72 || bytes[index + 2] == 0x52) &&
      (bytes[index + 3] == 0x74 || bytes[index + 3] == 0x54) &&
      (bytes[index + 4] == 0x66 || bytes[index + 4] == 0x46);
}

bool _looksLikeTextBytes(Uint8List bytes) {
  if (bytes.isEmpty) return true;
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
          (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
    return true;
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return true;
  }
  final sample = bytes.length > 4096 ? 4096 : bytes.length;
  var printable = 0;
  for (var i = 0; i < sample; i++) {
    final byte = bytes[i];
    if (byte == 0) return false;
    if (byte == 0x09 || byte == 0x0A || byte == 0x0D) {
      printable++;
    } else if (byte >= 0x20 && byte != 0x7F) {
      printable++;
    }
  }
  return printable * 10 >= sample * 8;
}

String _badgeFor(String fileName, String extension) {
  if (extension.isEmpty || extension == '.') {
    final base = p.basename(fileName).replaceAll('.', '').toUpperCase();
    return base.isEmpty ? 'FILE' : base.substring(0, base.length.clamp(0, 8));
  }
  final badge = extension.substring(1).toUpperCase();
  return badge.isEmpty ? 'FILE' : badge;
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _decodeTextBytes(Uint8List bytes) {
  if (bytes.isEmpty) return '';
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes, 2, littleEndian: true);
    }
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes, 2, littleEndian: false);
    }
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    final content = Uint8List.sublistView(bytes, 3);
    try {
      return utf8.decode(content);
    } on FormatException {
      return decodeCp1252(content);
    }
  }
  final heuristic = _detectUtf16Endianness(bytes);
  if (heuristic == 1) return _decodeUtf16(bytes, 0, littleEndian: true);
  if (heuristic == 2) return _decodeUtf16(bytes, 0, littleEndian: false);
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return decodeCp1252(bytes);
  }
}

// 1 = little endian, 2 = big endian, 0 = not UTF-16.
int _detectUtf16Endianness(Uint8List bytes) {
  if (bytes.length < 4) return 0;
  final sample = bytes.length > 512 ? 512 : bytes.length;
  var evenZeros = 0;
  var oddZeros = 0;
  for (var i = 0; i < sample; i++) {
    if (bytes[i] == 0) {
      if (i.isEven) {
        evenZeros++;
      } else {
        oddZeros++;
      }
    }
  }
  final threshold = sample ~/ 4;
  if (oddZeros > threshold && oddZeros > evenZeros * 2) return 1;
  if (evenZeros > threshold && evenZeros > oddZeros * 2) return 2;
  return 0;
}

String _decodeUtf16(
  Uint8List bytes,
  int start, {
  required bool littleEndian,
}) {
  final out = StringBuffer();
  var index = start;
  while (index + 1 < bytes.length) {
    final code = littleEndian
        ? bytes[index] | (bytes[index + 1] << 8)
        : (bytes[index] << 8) | bytes[index + 1];
    if (code >= 0xD800 && code <= 0xDBFF && index + 3 < bytes.length) {
      final low = littleEndian
          ? bytes[index + 2] | (bytes[index + 3] << 8)
          : (bytes[index + 2] << 8) | bytes[index + 3];
      if (low >= 0xDC00 && low <= 0xDFFF) {
        out.writeCharCode(
          0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00),
        );
        index += 4;
        continue;
      }
    }
    if (code != 0xFEFF) out.writeCharCode(code);
    index += 2;
  }
  return out.toString();
}

String _decodeXmlText(Uint8List bytes) {
  if (bytes.isEmpty) return '';
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
          (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
    return _decodeTextBytes(bytes);
  }
  final endianness = _detectUtf16Endianness(bytes);
  if (endianness != 0) return _decodeTextBytes(bytes);
  final headerLength = bytes.length < 256 ? bytes.length : 256;
  final header = latin1.decode(
    Uint8List.sublistView(bytes, 0, headerLength),
    allowInvalid: true,
  );
  final match = RegExp(
    r'''encoding\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(header);
  final encoding = match?.group(1)?.toLowerCase().trim();
  if (encoding == 'iso-8859-1' ||
      encoding == 'windows-1252' ||
      encoding == 'cp1252' ||
      encoding == 'latin1') {
    return decodeCp1252(bytes);
  }
  if (encoding == 'utf-16le' ||
      encoding == 'utf-16be' ||
      encoding == 'utf-16') {
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
            (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      return _decodeTextBytes(bytes);
    }
    final little = encoding != 'utf-16be';
    return _decodeUtf16(bytes, 0, littleEndian: little);
  }
  final decoded = _decodeTextBytes(bytes);
  return decoded.startsWith('\uFEFF') ? decoded.substring(1) : decoded;
}

Uint8List _trimIncompleteUtf8(Uint8List bytes) {
  if (bytes.isEmpty) return bytes;
  bool isContinuation(int byte) => (byte & 0xC0) == 0x80;
  var index = bytes.length - 1;
  var continuations = 0;
  while (index >= 0 && continuations < 3 && isContinuation(bytes[index])) {
    index--;
    continuations++;
  }
  if (index < 0) return bytes;
  final lead = bytes[index];
  var needed = 0;
  if ((lead & 0xE0) == 0xC0) {
    needed = 2;
  } else if ((lead & 0xF0) == 0xE0) {
    needed = 3;
  } else if ((lead & 0xF8) == 0xF0) {
    needed = 4;
  }
  if (needed > 0 && continuations + 1 < needed) {
    return Uint8List.sublistView(bytes, 0, index);
  }
  return bytes;
}

DocumentPreview _extractText(
  String fileName,
  String extension,
  String badge,
  Uint8List bytes,
) {
  final truncated = bytes.length >= maxTextPreviewBytes;
  var source =
      truncated ? Uint8List.sublistView(bytes, 0, maxTextPreviewBytes) : bytes;
  if (truncated) source = _trimIncompleteUtf8(source);
  var text = _decodeTextBytes(source);
  if (text.trim().isEmpty) {
    return DocumentPreview(
      badge: badge,
      message: 'This file is empty.',
      detail: _formatSize(bytes.length),
    );
  }
  final isSvg = extension == '.svg';
  final monospace = isSvg || !_proseExtensions.contains(extension);
  final notices = <String>[
    if (isSvg) 'Showing SVG source.',
    if (truncated)
      'Showing the first ${_formatSize(maxTextPreviewBytes)} of '
          '${_formatSize(bytes.length)}.',
  ];
  if (text.length > maxExtractedChars) {
    text = text.substring(0, maxExtractedChars);
    notices.add('Preview truncated at $maxExtractedChars characters.');
  }
  return DocumentPreview(
    badge: badge,
    text: text,
    notice: notices.isEmpty ? null : notices.join(' '),
    monospace: monospace,
  );
}

DocumentPreview _extractUnknown(
  String extension,
  String badge,
  Uint8List bytes,
) {
  final type =
      extension.isEmpty || extension == '.' ? 'File' : extension.toUpperCase();
  final detail = '$type · ${_formatSize(bytes.length)}';
  if (bytes.isEmpty) {
    return DocumentPreview(
      badge: badge,
      message: 'Preview not available for this format',
      detail: '$detail · This file is empty.',
    );
  }
  return DocumentPreview(
    badge: badge,
    message: 'Preview not available for this format',
    detail: detail,
    notice: bytes.length > maxHexPreviewBytes
        ? 'Showing the first $maxHexPreviewBytes bytes as hex.'
        : 'Hex preview of the file header.',
    text: hexDump(bytes),
    monospace: true,
  );
}

String hexDump(Uint8List bytes, {int maxBytes = maxHexPreviewBytes}) {
  final length = bytes.length < maxBytes ? bytes.length : maxBytes;
  final out = StringBuffer();
  for (var offset = 0; offset < length; offset += 16) {
    final end = offset + 16 < length ? offset + 16 : length;
    final hex = StringBuffer();
    final ascii = StringBuffer();
    for (var i = offset; i < end; i++) {
      if (i > offset) hex.write(' ');
      final byte = bytes[i];
      hex.write(byte.toRadixString(16).padLeft(2, '0'));
      ascii.write(
          byte >= 0x20 && byte <= 0x7e ? String.fromCharCode(byte) : '.');
    }
    final padding = '   ' * (16 - (end - offset));
    out.writeln(
      '${offset.toRadixString(16).padLeft(8, '0')}  $hex$padding  $ascii',
    );
  }
  return out.toString().trimRight();
}

// Zip helpers

Archive _openArchive(Uint8List bytes) {
  if (bytes.length > maxArchiveBytes) {
    throw const _PreviewFailure('This file is too large to preview.');
  }
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } on Object {
    throw const _PreviewFailure(
      'Could not read this document. It may be damaged.',
    );
  }
  if (archive.files.length > maxArchiveEntries) {
    throw const _PreviewFailure('This file has too many parts to preview.');
  }
  return archive;
}

String _normalizeZipPath(String raw) {
  final parts = <String>[];
  for (final part in raw.replaceAll('\\', '/').split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}

ArchiveFile? _findEntry(Archive archive, String path) {
  final wanted = _normalizeZipPath(path).toLowerCase();
  for (final file in archive.files) {
    if (file.isFile && _normalizeZipPath(file.name).toLowerCase() == wanted) {
      return file;
    }
  }
  return null;
}

class _BoundedOutputStream extends OutputStream {
  _BoundedOutputStream(this.maxBytes)
      : _inner = OutputMemoryStream(byteOrder: ByteOrder.littleEndian),
        super(byteOrder: ByteOrder.littleEndian);

  final int maxBytes;
  final OutputMemoryStream _inner;

  Never _fail() =>
      throw const _PreviewFailure('This document is too large to preview.');

  void _checkAdd(int count) {
    if (count < 0 || _inner.length + count > maxBytes) _fail();
  }

  @override
  int get length => _inner.length;

  @override
  void clear() => _inner.clear();

  @override
  void flush() => _inner.flush();

  @override
  void reserve(int total) {
    if (total > 0) _inner.reserve(total < maxBytes ? total : maxBytes);
  }

  @override
  void writeByte(int value) {
    _checkAdd(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    _checkAdd(count);
    _inner.writeBytes(bytes, length: count);
  }

  @override
  void writeRange(Uint8List bytes, int start, int end) {
    _checkAdd(end - start);
    _inner.writeRange(bytes, start, end);
  }

  @override
  void writeStream(InputStream stream) {
    if (stream is InputMemoryStream) {
      _checkAdd(stream.length);
      _inner.writeStream(stream);
      return;
    }
    while (!stream.isEOS) {
      final remaining = maxBytes - _inner.length;
      final chunkSize = remaining < 32768 ? remaining + 1 : 32768;
      final chunk = stream.readBytes(chunkSize).toUint8List();
      if (chunk.isEmpty) break;
      writeBytes(chunk);
    }
  }

  @override
  void writeBackReference(int distance, int count) {
    _checkAdd(count);
    _inner.writeBackReference(distance, count);
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);

  @override
  Uint8List getBytes() => _inner.getBytes();
}

Uint8List _readEntry(ArchiveFile file, {int? maxBytes}) {
  final limit = maxBytes ?? maxArchiveEntryBytes;
  if (file.size > limit) {
    throw const _PreviewFailure('This document is too large to preview.');
  }
  final output = _BoundedOutputStream(limit);
  try {
    file.writeContent(output);
  } on _PreviewFailure {
    rethrow;
  } on Object {
    throw const _PreviewFailure(
      'Could not read this document. It may be damaged.',
    );
  }
  final data = output.getBytes();
  if (data.length > limit) {
    throw const _PreviewFailure('This document is too large to preview.');
  }
  return data;
}

String _resolveZipPath(String baseDir, String href) {
  var ref = href.split('#').first.split('?').first.replaceAll('\\', '/');
  try {
    ref = Uri.decodeFull(ref);
  } on Object {
    // Keep the raw path when percent escapes are malformed.
  }
  final base = _normalizeZipPath(baseDir);
  final joined = ref.startsWith('/')
      ? ref.substring(1)
      : (base.isEmpty ? ref : '$base/$ref');
  return _normalizeZipPath(joined);
}

DocumentPreview _finish(
  String badge,
  _TextSink sink, {
  String? extraNotice,
}) {
  final text = sink.take();
  final notices = <String>[
    if (extraNotice != null) extraNotice,
    if (sink.clipped) 'Preview truncated at $maxExtractedChars characters.',
  ];
  final notice = notices.isEmpty ? null : notices.join(' ');
  if (text.isEmpty) {
    return DocumentPreview(
      badge: badge,
      message: 'No readable text found.',
      detail: notice,
    );
  }
  return DocumentPreview(badge: badge, text: text, notice: notice);
}

// XML helpers

XmlDocument _parseXml(Uint8List bytes, {bool htmlEntities = false}) {
  final text = _decodeXmlText(bytes);
  try {
    return XmlDocument.parse(
      text.startsWith('\uFEFF') ? text.substring(1) : text,
      entityMapping:
          htmlEntities ? const XmlDefaultEntityMapping.html5() : null,
    );
  } on Object {
    throw const _PreviewFailure(
      'Could not read this document. It may be damaged.',
    );
  }
}

Iterable<XmlElement> _descendantsByLocal(XmlNode node, String local) {
  return node.descendants
      .whereType<XmlElement>()
      .where((element) => element.name.local == local);
}

Iterable<XmlElement> _childrenByLocal(XmlElement element, String local) {
  return element.children
      .whereType<XmlElement>()
      .where((child) => child.name.local == local);
}

T? _firstOf<T>(Iterable<T> items) {
  for (final item in items) {
    return item;
  }
  return null;
}

XmlElement? _firstDescendant(XmlNode node, String local) =>
    _firstOf(_descendantsByLocal(node, local));

String? _attrLocal(XmlElement element, String local) {
  for (final attribute in element.attributes) {
    if (attribute.name.local == local) return attribute.value;
  }
  return null;
}

String? _attrLocalIgnoreCase(XmlElement element, String local) {
  final wanted = local.toLowerCase();
  for (final attribute in element.attributes) {
    if (attribute.name.local.toLowerCase() == wanted) return attribute.value;
  }
  return null;
}

String? _relIdAttr(XmlElement element) {
  for (final attribute in element.attributes) {
    if (attribute.name.local == 'id' &&
        (attribute.name.prefix == 'r' ||
            (attribute.name.namespaceUri?.contains('relationships') ??
                false))) {
      return attribute.value;
    }
  }
  return null;
}

class _ZipRelationship {
  const _ZipRelationship(this.id, this.type, this.target);

  final String id;
  final String type;
  final String target;
}

Map<String, _ZipRelationship> _parseRelationshipEntries(
  Archive archive,
  String entryPath,
  String baseDir,
) {
  final entry = _findEntry(archive, entryPath);
  if (entry == null) return const {};
  try {
    final document = _parseXml(_readEntry(entry, maxBytes: 2 * 1024 * 1024));
    final map = <String, _ZipRelationship>{};
    for (final rel
        in _descendantsByLocal(document.rootElement, 'Relationship')) {
      final id =
          _attrLocalIgnoreCase(rel, 'Id') ?? _attrLocalIgnoreCase(rel, 'id');
      final target = _attrLocalIgnoreCase(rel, 'Target') ??
          _attrLocalIgnoreCase(rel, 'target');
      final mode = _attrLocalIgnoreCase(rel, 'TargetMode');
      final type = _attrLocalIgnoreCase(rel, 'Type') ?? '';
      if (id == null || target == null) continue;
      if (mode != null && mode.toLowerCase() == 'external') continue;
      if (target.contains('://')) continue;
      map[id] = _ZipRelationship(
        id,
        type,
        _resolveZipPath(baseDir, target),
      );
    }
    return map;
  } on _PreviewFailure {
    return const {};
  }
}

bool _relTypeIs(String type, String suffix) =>
    type.toLowerCase().endsWith(suffix.toLowerCase());

String _partDir(String partPath) {
  final normalized = _normalizeZipPath(partPath);
  final dir = p.posix.dirname(normalized);
  return dir == '.' ? '' : dir;
}

String _relsPathFor(String partPath) {
  final normalized = _normalizeZipPath(partPath);
  final dir = _partDir(normalized);
  final base = p.posix.basename(normalized);
  return dir.isEmpty ? '_rels/$base.rels' : '$dir/_rels/$base.rels';
}

Map<String, _ZipRelationship> _relationshipsForPart(
  Archive archive,
  String partPath,
) =>
    _parseRelationshipEntries(
      archive,
      _relsPathFor(partPath),
      _partDir(partPath),
    );

String? _findMainPart(Archive archive, String fallbackPath) {
  final rootRels = _parseRelationshipEntries(archive, '_rels/.rels', '');
  for (final rel in rootRels.values) {
    if (!_relTypeIs(rel.type, 'officeDocument')) continue;
    if (_findEntry(archive, rel.target) != null) return rel.target;
  }
  final fallback = _normalizeZipPath(fallbackPath);
  return _findEntry(archive, fallback) == null ? null : fallback;
}

String _cleanInlineText(String text) {
  final lines =
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  return lines
      .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .join('\n');
}

// DOCX

DocumentPreview _extractDocx(
  String badge,
  Uint8List bytes, {
  Archive? archive,
}) {
  final resolved = archive ?? _openArchive(bytes);
  final mainPath = _findMainPart(resolved, 'word/document.xml');
  final entry = mainPath == null ? null : _findEntry(resolved, mainPath);
  if (mainPath == null || entry == null) {
    throw const _PreviewFailure('Could not read this Word document.');
  }
  final document = _parseXml(_readEntry(entry));
  final body =
      _firstDescendant(document.rootElement, 'body') ?? document.rootElement;
  final sink = _TextSink();
  _appendDocxBlocks(body, sink);
  _appendDocxRelatedParts(resolved, mainPath, sink);
  return _finish(badge, sink);
}

void _appendDocxRelatedParts(
  Archive archive,
  String mainPath,
  _TextSink sink,
) {
  final rels = _relationshipsForPart(archive, mainPath);
  final seen = <String>{};
  for (final rel in rels.values) {
    final type = rel.type.toLowerCase();
    final wanted = type.endsWith('/header') ||
        type.endsWith('/footer') ||
        type.endsWith('/footnotes') ||
        type.endsWith('/endnotes');
    if (!wanted) continue;
    if (!seen.add(rel.target.toLowerCase())) continue;
    final entry = _findEntry(archive, rel.target);
    if (entry == null) continue;
    try {
      final document = _parseXml(_readEntry(entry));
      final before = sink.isEmpty;
      _appendDocxBlocks(document.rootElement, sink);
      if (!sink.isEmpty && !before) sink.line();
    } on _PreviewFailure {
      // Skip a damaged related part and keep the main document.
    }
  }
}

void _appendDocxBlocks(XmlElement container, _TextSink sink) {
  for (final child in container.children.whereType<XmlElement>()) {
    final local = child.name.local;
    if (local == 'p') {
      sink.line(_docxParagraphText(child).trim());
    } else if (local == 'tbl') {
      _appendDocxTable(child, sink);
      sink.line();
    } else if (local == 'sdt') {
      final content = _firstOf(_childrenByLocal(child, 'sdtContent'));
      if (content != null) _appendDocxBlocks(content, sink);
    } else if (local == 'customXml' ||
        local == 'footnote' ||
        local == 'endnote' ||
        local == 'hdr' ||
        local == 'ftr' ||
        local == 'body') {
      _appendDocxBlocks(child, sink);
    }
  }
}

String _docxParagraphText(XmlElement paragraph) {
  final out = StringBuffer();
  void visit(XmlNode node) {
    if (node is! XmlElement) return;
    final local = node.name.local;
    if (local == 't') {
      out.write(node.innerText);
      return;
    }
    if (local == 'tab') {
      out.write('\t');
      return;
    }
    if (local == 'br' || local == 'cr') {
      out.write('\n');
      return;
    }
    if (local == 'noBreakHyphen') {
      out.write('-');
      return;
    }
    if (local == 'pPr' ||
        local == 'rPr' ||
        local == 'instrText' ||
        local == 'delText' ||
        local == 'drawing' ||
        local == 'pict') {
      return;
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final child in paragraph.children) {
    visit(child);
  }
  return out.toString();
}

void _appendDocxTable(XmlElement table, _TextSink sink) {
  for (final row in _childrenByLocal(table, 'tr')) {
    final cells = <String>[];
    for (final cell in _childrenByLocal(row, 'tc')) {
      cells.add(_docxCellText(cell));
    }
    if (cells.any((cell) => cell.isNotEmpty)) {
      sink.line(cells.join('\t'));
    }
  }
}

String _docxCellText(XmlElement cell) {
  final parts = <String>[];
  for (final paragraph in _descendantsByLocal(cell, 'p')) {
    final text = _docxParagraphText(paragraph)
        .replaceAll('\n', ' ')
        .replaceAll('\t', ' ')
        .trim();
    if (text.isNotEmpty) parts.add(text);
  }
  return parts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

// XLSX

class _SheetRef {
  const _SheetRef(this.name, this.path);

  final String name;
  final String path;
}

DocumentPreview _extractXlsx(
  String badge,
  Uint8List bytes, {
  Archive? archive,
}) {
  final resolved = archive ?? _openArchive(bytes);
  final workbookPath = _findMainPart(resolved, 'xl/workbook.xml');
  final shared = _xlsxSharedStrings(resolved, workbookPath);
  final sheets = _xlsxSheetRefs(resolved, workbookPath);
  if (sheets.isEmpty) {
    throw const _PreviewFailure('Could not read this spreadsheet.');
  }
  final sink = _TextSink();
  var omitted = false;
  var cellsUsed = 0;
  for (var sheetIndex = 0; sheetIndex < sheets.length; sheetIndex++) {
    if (sheetIndex >= maxSpreadsheetSheets) {
      omitted = true;
      break;
    }
    final sheet = sheets[sheetIndex];
    final entry = _findEntry(resolved, sheet.path);
    if (entry == null) continue;
    final XmlDocument document;
    try {
      document = _parseXml(_readEntry(entry));
    } on _PreviewFailure {
      omitted = true;
      continue;
    }
    if (!sink.isEmpty) sink.line();
    sink.line('## ${sheet.name}');
    var rowsWritten = 0;
    for (final row in _descendantsByLocal(document.rootElement, 'row')) {
      if (rowsWritten >= maxSpreadsheetRows ||
          cellsUsed >= maxSpreadsheetCells) {
        omitted = true;
        break;
      }
      final result = _xlsxRowValues(row, shared);
      if (result.truncated) omitted = true;
      if (result.values.any((value) => value.trim().isNotEmpty)) {
        sink.line(result.values.join('\t'));
        rowsWritten++;
        cellsUsed += result.values.length;
        if (cellsUsed > maxSpreadsheetCells) omitted = true;
      }
    }
  }
  return _finish(
    badge,
    sink,
    extraNotice: omitted ? 'Some sheets, rows, or cells were omitted.' : null,
  );
}

List<String> _xlsxSharedStrings(Archive archive, String? workbookPath) {
  String? sharedPath;
  if (workbookPath != null) {
    final rels = _relationshipsForPart(archive, workbookPath);
    for (final rel in rels.values) {
      if (!_relTypeIs(rel.type, 'sharedStrings')) continue;
      if (_findEntry(archive, rel.target) != null) {
        sharedPath = rel.target;
        break;
      }
    }
    if (sharedPath == null) {
      final candidate = _resolveZipPath(
        _partDir(workbookPath),
        'sharedStrings.xml',
      );
      if (_findEntry(archive, candidate) != null) sharedPath = candidate;
    }
  }
  sharedPath ??= 'xl/sharedStrings.xml';
  final entry = _findEntry(archive, sharedPath);
  if (entry == null) return const [];
  try {
    final document = _parseXml(_readEntry(entry));
    final strings = <String>[];
    for (final item in _descendantsByLocal(document.rootElement, 'si')) {
      strings.add(_xmlRunsText(item));
    }
    return strings;
  } on _PreviewFailure {
    return const [];
  }
}

String _xmlRunsText(XmlElement element) {
  final out = StringBuffer();
  void visit(XmlNode node) {
    if (node is! XmlElement) return;
    final local = node.name.local;
    if (local == 't') {
      out.write(node.innerText);
      return;
    }
    if (local == 'rPh') return;
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final child in element.children) {
    visit(child);
  }
  return out.toString();
}

List<_SheetRef> _xlsxSheetRefs(Archive archive, String? workbookPath) {
  final path = workbookPath ?? 'xl/workbook.xml';
  final rels = _relationshipsForPart(archive, path);
  final workbook = _findEntry(archive, path);
  final refs = <_SheetRef>[];
  if (workbook != null) {
    try {
      final document = _parseXml(_readEntry(workbook));
      for (final sheet in _descendantsByLocal(document.rootElement, 'sheet')) {
        final name = _attrLocal(sheet, 'name') ?? 'Sheet ${refs.length + 1}';
        final id = _relIdAttr(sheet) ?? _attrLocal(sheet, 'id');
        final rel = id == null ? null : rels[id];
        if (rel != null && _findEntry(archive, rel.target) != null) {
          refs.add(_SheetRef(name, rel.target));
        }
      }
    } on _PreviewFailure {
      refs.clear();
    }
  }
  if (refs.isNotEmpty) return refs;
  return _xlsxFallbackSheetRefs(archive, path);
}

List<_SheetRef> _xlsxFallbackSheetRefs(Archive archive, String workbookPath) {
  final dir = _partDir(workbookPath);
  final prefix = dir.isEmpty ? '' : '$dir/';
  final relative = RegExp(
    '^${RegExp.escape(prefix)}worksheets/sheet(\\d+)\\.xml\$',
    caseSensitive: false,
  );
  final generic = RegExp(
    r'(?:^|/)worksheets/sheet(\d+)\.xml$',
    caseSensitive: false,
  );
  final candidates = <String, (int, String)>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = _normalizeZipPath(file.name);
    final match = relative.firstMatch(name) ?? generic.firstMatch(name);
    if (match == null) continue;
    final number = int.tryParse(match.group(1)!) ?? 0;
    final key = name.toLowerCase();
    final existing = candidates[key];
    if (existing == null || number < existing.$1) {
      candidates[key] = (number, name);
    }
  }
  final ordered = candidates.values.toList()
    ..sort((a, b) => a.$1.compareTo(b.$1));
  return [
    for (final candidate in ordered)
      _SheetRef('Sheet ${candidate.$1}', candidate.$2),
  ];
}

({List<String> values, bool truncated}) _xlsxRowValues(
  XmlElement row,
  List<String> shared,
) {
  final values = <String>[];
  var truncated = false;
  for (final cell in _childrenByLocal(row, 'c')) {
    final ref = _attrLocal(cell, 'r');
    var column = values.length;
    if (ref != null) {
      final parsed = _columnIndexFromRef(ref);
      if (parsed >= 0) column = parsed;
    }
    if (column >= maxSpreadsheetColumns) {
      truncated = true;
      break;
    }
    while (values.length < column) {
      values.add('');
    }
    final value = _xlsxCellValue(cell, shared);
    if (column < values.length) {
      values[column] = value;
    } else if (value.isNotEmpty) {
      values.add(value);
    }
  }
  while (values.isNotEmpty && values.last.isEmpty) {
    values.removeLast();
  }
  return (values: values, truncated: truncated);
}

int _columnIndexFromRef(String ref) {
  var column = 0;
  var letters = 0;
  for (final code in ref.toUpperCase().codeUnits) {
    if (code < 0x41 || code > 0x5a) break;
    column = column * 26 + (code - 0x40);
    letters++;
    if (letters > 3) break;
  }
  return letters == 0 ? -1 : column - 1;
}

String _xlsxCellValue(XmlElement cell, List<String> shared) {
  final type = _attrLocal(cell, 't') ?? '';
  if (type == 'inlineStr') {
    final inline = _firstOf(_childrenByLocal(cell, 'is'));
    return inline == null ? '' : _cleanCellText(_xmlRunsText(inline));
  }
  final valueElement = _firstOf(_childrenByLocal(cell, 'v'));
  final raw = valueElement?.innerText.trim() ?? '';
  if (raw.isEmpty) return '';
  if (type == 's') {
    final index = int.tryParse(raw);
    if (index == null || index < 0 || index >= shared.length) return '';
    return _cleanCellText(shared[index]);
  }
  if (type == 'b') return raw == '1' ? 'TRUE' : 'FALSE';
  return _cleanCellText(raw);
}

String _cleanCellText(String text) =>
    text.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

DocumentPreview _extractXlsb(
  String badge,
  Uint8List bytes, {
  Archive? archive,
}) {
  final resolved = archive ?? _openArchive(bytes);
  final candidates = <String>[];
  for (final file in resolved.files) {
    if (!file.isFile) continue;
    final name = _normalizeZipPath(file.name);
    final lower = name.toLowerCase();
    if (lower == 'xl/sharedstrings.bin' ||
        (lower.startsWith('xl/worksheets/') && lower.endsWith('.bin'))) {
      candidates.add(name);
    }
  }
  if (candidates.isEmpty) {
    throw const _PreviewFailure('Could not read this spreadsheet.');
  }
  candidates.sort(_naturalCompare);
  final sink = _TextSink();
  var found = false;
  for (final path in candidates.take(maxSpreadsheetSheets)) {
    final entry = _findEntry(resolved, path);
    if (entry == null) continue;
    try {
      final lines = recoverLegacyTextLines(_readEntry(entry));
      for (final line in lines) {
        sink.line(line);
        found = true;
      }
    } on _PreviewFailure {
      continue;
    }
  }
  if (!found) {
    throw const _PreviewFailure('Could not read this spreadsheet.');
  }
  return _finish(
    badge,
    sink,
    extraNotice:
        'Binary workbook text extraction. Some content may be missing.',
  );
}

// PPTX

DocumentPreview _extractPptx(
  String badge,
  Uint8List bytes, {
  Archive? archive,
}) {
  final resolved = archive ?? _openArchive(bytes);
  final presentationPath = _findMainPart(resolved, 'ppt/presentation.xml');
  final slides = _pptxSlidePaths(resolved, presentationPath);
  if (slides.isEmpty) {
    throw const _PreviewFailure('Could not read this presentation.');
  }
  final sink = _TextSink();
  var omitted = false;
  var skipped = 0;
  for (var index = 0; index < slides.length; index++) {
    if (index >= maxSlides) {
      omitted = true;
      break;
    }
    final entry = _findEntry(resolved, slides[index]);
    if (entry == null) {
      skipped++;
      continue;
    }
    try {
      final document = _parseXml(_readEntry(entry));
      final lines = _pptxDocumentLines(document);
      lines.addAll(_pptxRelatedLines(resolved, slides[index]));
      if (!sink.isEmpty) sink.line();
      sink.line('--- Slide ${index + 1} ---');
      for (final line in lines) {
        if (line.isNotEmpty) sink.line(line);
      }
    } on Object {
      skipped++;
    }
  }
  final notices = <String>[
    if (omitted) 'Only the first $maxSlides slides were extracted.',
    if (skipped > 0)
      '$skipped slide${skipped == 1 ? '' : 's'} could not be read.',
  ];
  return _finish(
    badge,
    sink,
    extraNotice: notices.isEmpty ? null : notices.join(' '),
  );
}

List<String> _pptxDocumentLines(
  XmlDocument document, {
  bool includeChartValues = false,
}) {
  final lines = <String>[];
  for (final paragraph in _descendantsByLocal(
    document.rootElement,
    'p',
  )) {
    final text = _pptxParagraphText(paragraph).trim();
    if (text.isNotEmpty) lines.add(text);
  }
  if (includeChartValues) {
    for (final value in _descendantsByLocal(document.rootElement, 'v')) {
      final text = value.innerText.trim();
      if (text.isNotEmpty) lines.add(text);
    }
  }
  if (lines.isEmpty) {
    for (final element in _descendantsByLocal(document.rootElement, 't')) {
      final text = element.innerText.trim();
      if (text.isNotEmpty) lines.add(text);
    }
  }
  return lines;
}

List<String> _pptxRelatedLines(Archive archive, String slidePath) {
  final rels = _relationshipsForPart(archive, slidePath);
  final lines = <String>[];
  final notes = <String>[];
  final seen = <String>{};
  for (final rel in rels.values) {
    final type = rel.type.toLowerCase();
    final isChart = type.endsWith('/chart');
    final isDiagram = type.endsWith('/diagramdata');
    final isNotes = type.endsWith('/notesslide');
    if (!isChart && !isDiagram && !isNotes) continue;
    if (!seen.add(rel.target.toLowerCase())) continue;
    final entry = _findEntry(archive, rel.target);
    if (entry == null) continue;
    try {
      final document = _parseXml(_readEntry(entry));
      final partLines = _pptxDocumentLines(
        document,
        includeChartValues: isChart,
      );
      if (isNotes) {
        notes.addAll(partLines);
      } else {
        lines.addAll(partLines);
      }
    } on Object {
      // Skip a damaged related part and keep the slide.
    }
  }
  return [...lines, ...notes];
}

String _pptxParagraphText(XmlElement paragraph) {
  final out = StringBuffer();
  void visit(XmlNode node) {
    if (node is! XmlElement) return;
    final local = node.name.local;
    if (local == 't') {
      out.write(node.innerText);
      return;
    }
    if (local == 'br') {
      out.write('\n');
      return;
    }
    if (local == 'pPr' || local == 'endParaRPr') return;
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final child in paragraph.children) {
    visit(child);
  }
  return out.toString();
}

List<String> _pptxSlidePaths(Archive archive, String? presentationPath) {
  final ordered = <String>[];
  final presentation =
      presentationPath == null ? null : _findEntry(archive, presentationPath);
  if (presentation != null && presentationPath != null) {
    final rels = _relationshipsForPart(archive, presentationPath);
    if (rels.isNotEmpty) {
      try {
        final document = _parseXml(_readEntry(presentation));
        for (final slide
            in _descendantsByLocal(document.rootElement, 'sldId')) {
          final relId = _relIdAttr(slide);
          final rel = relId == null ? null : rels[relId];
          if (rel == null) continue;
          final target = rel.target;
          if (!ordered.contains(target) &&
              _findEntry(archive, target) != null) {
            ordered.add(target);
          }
        }
      } on _PreviewFailure {
        ordered.clear();
      }
    }
  }
  if (ordered.isNotEmpty) return ordered;
  final dir = presentationPath == null ? 'ppt' : _partDir(presentationPath);
  final prefix = dir.isEmpty ? '' : '$dir/';
  final relative = RegExp(
    '^${RegExp.escape(prefix)}slides/slide(\\d+)\\.xml\$',
    caseSensitive: false,
  );
  final generic = RegExp(
    r'(?:^|/)slides/slide(\d+)\.xml$',
    caseSensitive: false,
  );
  final candidates = <String, (int, String)>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = _normalizeZipPath(file.name);
    final match = relative.firstMatch(name) ?? generic.firstMatch(name);
    if (match == null) continue;
    final number = int.tryParse(match.group(1)!) ?? 0;
    final key = name.toLowerCase();
    final existing = candidates[key];
    if (existing == null || number < existing.$1) {
      candidates[key] = (number, name);
    }
  }
  final sorted = candidates.values.toList()
    ..sort((a, b) {
      final byNumber = a.$1.compareTo(b.$1);
      if (byNumber != 0) return byNumber;
      return a.$2.compareTo(b.$2);
    });
  return [for (final candidate in sorted) candidate.$2];
}

// ODF (ODT, ODS, ODP)

class _OdfState {
  _OdfState(this.sink, {required this.showTableNames});

  final _TextSink sink;
  final bool showTableNames;
  int slides = 0;
  int rowsWritten = 0;
  bool omitted = false;
}

DocumentPreview _extractOdf(
  String kind,
  String badge,
  Uint8List bytes, {
  required bool flat,
  Archive? archive,
}) {
  final XmlDocument document;
  if (flat) {
    document = _parseXml(bytes);
  } else {
    final resolved = archive ?? _openArchive(bytes);
    final entry = _findEntry(resolved, 'content.xml');
    if (entry == null) {
      throw const _PreviewFailure('Could not read this document.');
    }
    document = _parseXml(_readEntry(entry));
  }
  final body =
      _firstDescendant(document.rootElement, 'body') ?? document.rootElement;
  final sink = _TextSink();
  final state = _OdfState(
    sink,
    showTableNames: _spreadsheetOdfKinds.contains(kind),
  );
  for (final child in body.children.whereType<XmlElement>()) {
    _walkOdf(child, state);
  }
  return _finish(
    badge,
    sink,
    extraNotice: state.omitted ? 'Some content was omitted.' : null,
  );
}

void _walkOdf(XmlNode node, _OdfState state) {
  if (node is! XmlElement) return;
  final local = node.name.local.toLowerCase();
  if (local == 'annotation' || local == 'tracked-changes' || local == 'notes') {
    return;
  }
  if (local == 'p' || local == 'h') {
    final text = _cleanInlineText(_odfInlineText(node));
    if (text.isNotEmpty) state.sink.line(text);
    return;
  }
  if (local == 'table') {
    _writeOdfTable(node, state);
    state.sink.line();
    return;
  }
  if (local == 'page') {
    state.slides++;
    if (!state.sink.isEmpty) state.sink.line();
    state.sink.line('--- Slide ${state.slides} ---');
    for (final child in node.children) {
      _walkOdf(child, state);
    }
    return;
  }
  for (final child in node.children) {
    _walkOdf(child, state);
  }
}

String _odfInlineText(XmlNode node) {
  final out = StringBuffer();
  void visit(XmlNode current) {
    if (current is XmlText) {
      out.write(current.value);
      return;
    }
    if (current is! XmlElement) return;
    final local = current.name.local.toLowerCase();
    if (local == 's') {
      final count = int.tryParse(_attrLocal(current, 'c') ?? '') ?? 1;
      out.write(' ' * count.clamp(1, 64));
      return;
    }
    if (local == 'tab') {
      out.write('\t');
      return;
    }
    if (local == 'line-break') {
      out.write('\n');
      return;
    }
    if (local == 'annotation' || local == 'note') return;
    for (final child in current.children) {
      visit(child);
    }
  }

  for (final child in node.children) {
    visit(child);
  }
  return out.toString();
}

int _boundedRepeat(String? raw) {
  final value = int.tryParse(raw ?? '');
  if (value == null || value < 1) return 1;
  return value;
}

void _writeOdfTable(XmlElement table, _OdfState state) {
  final rows = <XmlElement>[];
  void collectRows(XmlElement parent) {
    for (final child in parent.children.whereType<XmlElement>()) {
      final local = child.name.local.toLowerCase();
      if (local == 'table-row') {
        rows.add(child);
      } else if (local == 'table-header-rows' ||
          local == 'table-rows' ||
          local == 'table-row-group') {
        collectRows(child);
      }
    }
  }

  collectRows(table);
  final tableName = state.showTableNames ? _attrLocal(table, 'name') : null;
  if (tableName != null && tableName.trim().isNotEmpty) {
    state.sink.line('## ${tableName.trim()}');
  }
  for (final row in rows) {
    if (state.rowsWritten >= maxSpreadsheetRows) {
      state.omitted = true;
      break;
    }
    final cells = _odfRowCells(row, state);
    if (cells.isEmpty) continue;
    final line = cells.join('\t');
    final repeat = _boundedRepeat(_attrLocal(row, 'number-rows-repeated'));
    for (var index = 0; index < repeat; index++) {
      if (state.rowsWritten >= maxSpreadsheetRows) {
        state.omitted = true;
        break;
      }
      state.sink.line(line);
      state.rowsWritten++;
    }
  }
}

List<String> _odfRowCells(XmlElement row, _OdfState state) {
  final cells = <String>[];
  void collect(XmlElement parent) {
    for (final child in parent.children.whereType<XmlElement>()) {
      final local = child.name.local.toLowerCase();
      if (local == 'table-cell' || local == 'covered-table-cell') {
        if (cells.length >= maxSpreadsheetColumns) {
          state.omitted = true;
          return;
        }
        final text = _odfCellText(child);
        final repeat = _boundedRepeat(
          _attrLocal(child, 'number-columns-repeated'),
        );
        final allowed = repeat.clamp(1, maxSpreadsheetColumns - cells.length);
        if (allowed < repeat) state.omitted = true;
        if (text.isNotEmpty) {
          for (var index = 0; index < allowed; index++) {
            cells.add(text);
          }
        } else if (cells.isNotEmpty) {
          for (var index = 0; index < allowed; index++) {
            cells.add('');
          }
        }
      } else if (local == 'table-cell-group' ||
          local == 'table-header-columns' ||
          local == 'table-columns') {
        collect(child);
      }
    }
  }

  collect(row);
  while (cells.isNotEmpty && cells.last.isEmpty) {
    cells.removeLast();
  }
  return cells;
}

String _odfCellText(XmlElement cell) {
  final parts = <String>[];
  void collect(XmlNode node) {
    if (node is! XmlElement) return;
    final local = node.name.local.toLowerCase();
    if (local == 'annotation' || local == 'note') return;
    if (local == 'p' || local == 'h') {
      final text = _cleanInlineText(_odfInlineText(node)).replaceAll('\n', ' ');
      if (text.isNotEmpty) parts.add(text);
      return;
    }
    if (local == 'table') return;
    for (final child in node.children) {
      collect(child);
    }
  }

  for (final child in cell.children) {
    collect(child);
  }
  if (parts.isNotEmpty) {
    return parts.join(' ').replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  }
  for (final name in [
    'string-value',
    'value',
    'date-value',
    'boolean-value',
    'time-value',
  ]) {
    final value = _attrLocal(cell, name);
    if (value != null && value.isNotEmpty) return value.trim();
  }
  return _cleanInlineText(_odfInlineText(cell))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

// RTF

DocumentPreview _extractRtf(String badge, Uint8List bytes) {
  final source = _decodeTextBytes(bytes);
  final sink = _TextSink();
  _RtfParser(source, sink).run();
  return _finish(badge, sink);
}

class _RtfParser {
  _RtfParser(this.input, this.sink);

  final String input;
  final _TextSink sink;
  final StringBuffer _out = StringBuffer();
  final List<bool> _skipStack = [false];
  final List<int> _hexBytes = [];
  int _ucSkip = 1;
  int _fallbackSkip = 0;
  int _codePage = 1252;
  int _index = 0;

  bool get _skipping => _skipStack.last;
  bool get _isDone => _index >= input.length;

  void run() {
    if (_isDone) return;
    while (!_isDone) {
      final code = input.codeUnitAt(_index);
      if (code == 0x7b) {
        _flushHexBytes();
        _index++;
        _skipStack.add(_skipping);
      } else if (code == 0x7d) {
        _flushHexBytes();
        _index++;
        if (_skipStack.length > 1) _skipStack.removeLast();
      } else if (code == 0x5c) {
        _index++;
        _control();
      } else if (code == 0x0d || code == 0x0a) {
        _index++;
      } else {
        _index++;
        _writeText(input[_index - 1]);
      }
    }
    _flush();
  }

  void _writeText(String char) {
    if (_skipping) return;
    if (_fallbackSkip > 0) {
      _fallbackSkip--;
      return;
    }
    _flushHexBytes();
    _out.write(char);
  }

  void _emit(String text) {
    if (_skipping) return;
    _flushHexBytes();
    _out.write(text);
  }

  void _flushHexBytes() {
    if (_hexBytes.isEmpty) return;
    final bytes = Uint8List.fromList(_hexBytes);
    _hexBytes.clear();
    if (_skipping) return;
    final text = _codePage == 65001
        ? utf8.decode(bytes, allowMalformed: true)
        : decodeCp1252(bytes);
    _out.write(text);
  }

  void _control() {
    if (_isDone) return;
    final char = input[_index];
    if (_isLetter(char)) {
      final start = _index;
      while (!_isDone && _isLetter(input[_index])) {
        _index++;
      }
      final word = input.substring(start, _index);
      var negative = false;
      if (!_isDone && input[_index] == '-') {
        negative = true;
        _index++;
      }
      final numberStart = _index;
      var value = 0;
      while (!_isDone) {
        final code = input.codeUnitAt(_index);
        if (code < 0x30 || code > 0x39) break;
        value = value * 10 + (code - 0x30);
        _index++;
      }
      final hasNumber = _index > numberStart;
      if (!_isDone && input[_index] == ' ') _index++;
      _word(word, hasNumber ? (negative ? -value : value) : null);
      return;
    }
    if (char == "'") {
      _index++;
      if (_index + 1 < input.length) {
        final hex = input.substring(_index, _index + 2);
        final value = int.tryParse(hex, radix: 16);
        _index += 2;
        if (value != null) _escapedByte(value);
      }
      return;
    }
    _index++;
    if (char == '\\' || char == '{' || char == '}') {
      _writeText(char);
    } else if (char == '~') {
      _writeText(' ');
    } else if (char == '_') {
      _writeText('-');
    } else if (char == '*') {
      _skipStack[_skipStack.length - 1] = true;
    }
  }

  void _word(String word, int? param) {
    if (_rtfSkipDestinations.contains(word)) {
      _skipStack[_skipStack.length - 1] = true;
      return;
    }
    if (_skipping) return;
    _flushHexBytes();
    switch (word) {
      case 'par':
      case 'line':
      case 'sect':
      case 'page':
        _out.write('\n');
      case 'tab':
        _out.write('\t');
      case 'ansicpg':
        if (param != null) _codePage = param;
      case 'uc':
        _ucSkip = param == null || param < 0 ? 1 : param;
      case 'u':
        if (param != null) {
          var code = param;
          if (code < 0) code += 0x10000;
          _emit(String.fromCharCode(code & 0xffff));
          _fallbackSkip = _ucSkip;
        }
      case 'bin':
        if (param != null && param > 0) _index += param;
      case 'emdash':
        _emit('\u2014');
      case 'endash':
        _emit('\u2013');
      case 'bullet':
        _emit('\u2022');
      case 'lquote':
        _emit('\u2018');
      case 'rquote':
        _emit('\u2019');
      case 'ldblquote':
        _emit('\u201C');
      case 'rdblquote':
        _emit('\u201D');
    }
  }

  void _escapedByte(int value) {
    if (_skipping) return;
    if (_fallbackSkip > 0) {
      _fallbackSkip--;
      return;
    }
    _hexBytes.add(value & 0xff);
  }

  void _flush() {
    _flushHexBytes();
    final text =
        _out.toString().replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    var blanks = 0;
    for (final raw in text.split('\n')) {
      final line = raw.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (line.isEmpty) {
        blanks++;
        if (blanks == 1) sink.line();
      } else {
        blanks = 0;
        sink.line(line);
      }
    }
  }

  static bool _isLetter(String char) {
    final code = char.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a);
  }
}

const Set<String> _rtfSkipDestinations = {
  'fonttbl',
  'colortbl',
  'stylesheet',
  'info',
  'pict',
  'shppict',
  'nonshppict',
  'fldinst',
  'object',
  'header',
  'footer',
  'footnote',
  'generator',
  'xmlnstbl',
  'listtable',
  'listoverridetable',
  'rsidtbl',
  'themedata',
  'colorschememapping',
  'latentstyles',
  'datastore',
};

// EPUB

DocumentPreview _extractEpub(
  String badge,
  Uint8List bytes, {
  Archive? archive,
}) {
  final resolved = archive ?? _openArchive(bytes);
  final chapters = _epubChapterPaths(resolved);
  if (chapters.isEmpty) {
    throw const _PreviewFailure('Could not read this book.');
  }
  final sink = _TextSink();
  var omitted = false;
  var extracted = 0;
  for (final path in chapters) {
    if (extracted >= maxEpubChapters) {
      omitted = true;
      break;
    }
    final entry = _findEntry(resolved, path);
    if (entry == null) continue;
    String text;
    try {
      text = _epubEntryText(_readEntry(entry));
    } on _PreviewFailure {
      continue;
    }
    if (text.trim().isEmpty) continue;
    if (!sink.isEmpty) sink.line();
    sink.write(text.trim());
    sink.line();
    extracted++;
  }
  return _finish(
    badge,
    sink,
    extraNotice: omitted
        ? 'Only the first $maxEpubChapters sections were extracted.'
        : null,
  );
}

class _EpubItem {
  const _EpubItem(this.href, this.mediaType, this.properties);

  final String href;
  final String mediaType;
  final String properties;
}

List<String> _epubChapterPaths(Archive archive) {
  final container = _findEntry(archive, 'META-INF/container.xml');
  String? opfPath;
  if (container != null) {
    try {
      final document = _parseXml(_readEntry(container));
      final rootfile = _firstDescendant(document.rootElement, 'rootfile');
      final fullPath =
          rootfile == null ? null : _attrLocal(rootfile, 'full-path');
      if (fullPath != null && fullPath.isNotEmpty) {
        opfPath = _resolveZipPath('', fullPath);
      }
    } on _PreviewFailure {
      opfPath = null;
    }
  }
  if (opfPath == null || _findEntry(archive, opfPath) == null) {
    final candidates = <String>[];
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final name = _normalizeZipPath(file.name);
      if (name.toLowerCase().endsWith('.opf')) candidates.add(name);
    }
    if (candidates.isNotEmpty) {
      candidates.sort(_naturalCompare);
      opfPath = candidates.first;
    }
  }
  if (opfPath != null) {
    final opfEntry = _findEntry(archive, opfPath);
    if (opfEntry != null) {
      final paths = _epubPathsFromOpf(archive, opfEntry, opfPath);
      if (paths.isNotEmpty) return paths;
    }
  }
  return _epubFallbackPaths(archive);
}

List<String> _epubPathsFromOpf(
  Archive archive,
  ArchiveFile opfEntry,
  String opfPath,
) {
  try {
    final document = _parseXml(_readEntry(opfEntry));
    final dir = _partDir(opfPath);
    final manifest = <String, _EpubItem>{};
    final manifestOrder = <String>[];
    for (final item in _descendantsByLocal(document.rootElement, 'item')) {
      final id = _attrLocal(item, 'id');
      final href = _attrLocal(item, 'href');
      if (id == null || href == null) continue;
      manifest[id] = _EpubItem(
        href,
        _attrLocal(item, 'media-type') ?? '',
        _attrLocal(item, 'properties') ?? '',
      );
      manifestOrder.add(id);
    }
    final paths = <String>[];
    void addHref(String href) {
      final resolved = _resolveZipPath(dir, href);
      if (_findEntry(archive, resolved) != null && !paths.contains(resolved)) {
        paths.add(resolved);
      }
    }

    for (final ref in _descendantsByLocal(document.rootElement, 'itemref')) {
      final idRef = _attrLocal(ref, 'idref');
      final item = idRef == null ? null : manifest[idRef];
      if (item != null) addHref(item.href);
    }
    if (paths.isNotEmpty) return paths;
    final regular = <String>[];
    final navigation = <String>[];
    for (final id in manifestOrder) {
      final item = manifest[id]!;
      if (!_isEpubHtmlItem(item)) continue;
      if (_isEpubNavItem(item)) {
        navigation.add(item.href);
      } else {
        regular.add(item.href);
      }
    }
    for (final href in [...regular, ...navigation]) {
      addHref(href);
    }
    return paths;
  } on _PreviewFailure {
    return const [];
  }
}

bool _isEpubHtmlItem(_EpubItem item) {
  final lower = item.href.toLowerCase();
  return item.mediaType.toLowerCase() == 'application/xhtml+xml' ||
      lower.endsWith('.xhtml') ||
      lower.endsWith('.html') ||
      lower.endsWith('.htm');
}

bool _isEpubNavItem(_EpubItem item) {
  final lower = item.href.toLowerCase();
  final props = item.properties.toLowerCase().split(' ');
  return props.contains('nav') ||
      lower == 'nav.xhtml' ||
      lower.endsWith('/nav.xhtml') ||
      lower.endsWith('toc.xhtml');
}

List<String> _epubFallbackPaths(Archive archive) {
  final paths = <String>[];
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = _normalizeZipPath(file.name);
    final lower = name.toLowerCase();
    if (!(lower.endsWith('.xhtml') ||
        lower.endsWith('.html') ||
        lower.endsWith('.htm'))) {
      continue;
    }
    if (lower.startsWith('meta-inf/')) continue;
    paths.add(name);
  }
  paths.sort(_naturalCompare);
  return paths;
}

int _naturalCompare(String a, String b) {
  final left = a.toLowerCase();
  final right = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < left.length && j < right.length) {
    final leftCode = left.codeUnitAt(i);
    final rightCode = right.codeUnitAt(j);
    if (_isDigitCode(leftCode) && _isDigitCode(rightCode)) {
      var leftEnd = i;
      while (leftEnd < left.length && _isDigitCode(left.codeUnitAt(leftEnd))) {
        leftEnd++;
      }
      var rightEnd = j;
      while (
          rightEnd < right.length && _isDigitCode(right.codeUnitAt(rightEnd))) {
        rightEnd++;
      }
      final leftNumber = int.tryParse(left.substring(i, leftEnd)) ?? 0;
      final rightNumber = int.tryParse(right.substring(j, rightEnd)) ?? 0;
      if (leftNumber != rightNumber) return leftNumber.compareTo(rightNumber);
      i = leftEnd;
      j = rightEnd;
    } else {
      if (leftCode != rightCode) return leftCode.compareTo(rightCode);
      i++;
      j++;
    }
  }
  return (left.length - i).compareTo(right.length - j);
}

bool _isDigitCode(int code) => code >= 0x30 && code <= 0x39;

String _epubEntryText(Uint8List raw) {
  final decoded = _decodeTextBytes(raw);
  final source = decoded.startsWith('\uFEFF') ? decoded.substring(1) : decoded;
  final out = StringBuffer();
  try {
    final document = XmlDocument.parse(
      source,
      entityMapping: const XmlDefaultEntityMapping.html5(),
    );
    final body =
        _firstDescendant(document.rootElement, 'body') ?? document.rootElement;
    _collectHtmlText(body, out);
  } on Object {
    _collectHtmlFallback(source, out);
  }
  return _normalizeProse(out.toString());
}

const Set<String> _htmlSkipTags = {
  'head',
  'title',
  'script',
  'style',
  'noscript',
  'svg',
};

const Set<String> _htmlBlockTags = {
  'address',
  'article',
  'aside',
  'blockquote',
  'div',
  'dl',
  'dt',
  'dd',
  'figcaption',
  'figure',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hr',
  'li',
  'main',
  'nav',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'tr',
  'ul',
};

void _collectHtmlText(XmlNode node, StringBuffer out) {
  if (node is XmlText) {
    out.write(node.value);
    return;
  }
  if (node is XmlCDATA) {
    out.write(node.value);
    return;
  }
  if (node is! XmlElement) return;
  final tag = node.name.local.toLowerCase();
  if (_htmlSkipTags.contains(tag)) return;
  if (tag == 'br') {
    out.write('\n');
    return;
  }
  final block = _htmlBlockTags.contains(tag);
  if (block) out.write('\n');
  if (tag == 'li') out.write('• ');
  for (final child in node.children) {
    _collectHtmlText(child, out);
  }
  if (tag == 'td' || tag == 'th') out.write('\t');
  if (block) out.write('\n');
}

const Set<String> _htmlFallbackSkipTags = {'script', 'style', 'head'};

const Set<String> _htmlFallbackBreakTags = {
  'br',
  '/p',
  '/div',
  '/h1',
  '/h2',
  '/h3',
  '/h4',
  '/h5',
  '/h6',
  '/li',
  '/tr',
  '/blockquote',
};

String _stripHtmlTagsLinear(String source) {
  final out = StringBuffer();
  final lower = source.toLowerCase();
  final len = source.length;
  var i = 0;
  while (i < len) {
    final lt = source.indexOf('<', i);
    if (lt == -1) {
      out.write(source.substring(i));
      break;
    }
    if (lt > i) {
      out.write(source.substring(i, lt));
    }
    if (lt + 4 <= len && source.startsWith('<!--', lt)) {
      final endComment = source.indexOf('-->', lt + 4);
      out.write(' ');
      if (endComment == -1) break;
      i = endComment + 3;
      continue;
    }
    final gt = source.indexOf('>', lt + 1);
    if (gt == -1) {
      break;
    }
    final tagToken = _readHtmlTagToken(lower, lt + 1, gt);
    if (_htmlFallbackSkipTags.contains(tagToken)) {
      final selfClosing = _isSelfClosingTag(source, lt + 1, gt);
      out.write(' ');
      if (selfClosing) {
        i = gt + 1;
        continue;
      }
      final closeIndex = _findClosingTagEnd(lower, tagToken, gt + 1);
      if (closeIndex == -1) break;
      i = closeIndex;
      continue;
    }
    out.write(_htmlFallbackBreakTags.contains(tagToken) ? '\n' : ' ');
    i = gt + 1;
  }
  return out.toString();
}

String _readHtmlTagToken(String lower, int start, int gt) {
  var pos = start;
  while (pos < gt) {
    final c = lower.codeUnitAt(pos);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      pos++;
    } else {
      break;
    }
  }
  final tokenStart = pos;
  if (pos < gt && lower.codeUnitAt(pos) == 0x2F) pos++;
  while (pos < gt) {
    final c = lower.codeUnitAt(pos);
    final isAlpha = c >= 0x61 && c <= 0x7A;
    final isDigit = c >= 0x30 && c <= 0x39;
    if (isAlpha || isDigit) {
      pos++;
    } else {
      break;
    }
  }
  return lower.substring(tokenStart, pos);
}

bool _isSelfClosingTag(String source, int start, int gt) {
  var pos = gt - 1;
  while (pos >= start) {
    final c = source.codeUnitAt(pos);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      pos--;
    } else {
      return c == 0x2F;
    }
  }
  return false;
}

int _findClosingTagEnd(String lower, String tag, int from) {
  final needle = '</$tag';
  var pos = from;
  final len = lower.length;
  while (pos < len) {
    final hit = lower.indexOf(needle, pos);
    if (hit == -1) return -1;
    final after = hit + needle.length;
    if (after >= len) return -1;
    final c = lower.codeUnitAt(after);
    if (c == 0x3E) return after + 1;
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x2F) {
      final gt = lower.indexOf('>', after);
      return gt == -1 ? -1 : gt + 1;
    }
    pos = after;
  }
  return -1;
}

void _collectHtmlFallback(String source, StringBuffer out) {
  out.write(_decodeHtmlEntities(_stripHtmlTagsLinear(source)));
}

String _decodeHtmlEntities(String text) {
  return text.replaceAllMapped(
    RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
    (match) {
      final entity = match.group(1)!;
      if (entity.startsWith('#x') || entity.startsWith('#X')) {
        final code = int.tryParse(entity.substring(2), radix: 16);
        if (code == null || code < 1 || code > 0x10ffff) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      }
      if (entity.startsWith('#')) {
        final code = int.tryParse(entity.substring(1));
        if (code == null || code < 1 || code > 0x10ffff) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      }
      final decoded =
          const XmlDefaultEntityMapping.html5().decodeEntity(entity);
      return decoded ?? match.group(0)!;
    },
  );
}

String _normalizeProse(String text) {
  final normalized = text
      .replaceAll('\u00A0', ' ')
      .replaceAll('\u200B', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final lines = <String>[];
  for (final raw in normalized.split('\n')) {
    final line = raw.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    if (line.isEmpty) {
      if (lines.isNotEmpty && lines.last.isNotEmpty) lines.add('');
    } else {
      lines.add(line);
    }
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines.join('\n');
}
