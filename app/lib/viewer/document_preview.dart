import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

const int maxTextPreviewBytes = 1024 * 1024;
const int maxArchiveBytes = 32 * 1024 * 1024;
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

const Set<String> _richDocumentExtensions = {
  '.docx',
  '.xlsx',
  '.pptx',
  '.odt',
  '.ods',
  '.odp',
  '.rtf',
  '.epub',
};

const Set<String> _legacyDocumentExtensions = {'.doc', '.xls', '.ppt'};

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
  return textPreviewExtensions.contains(p.extension(base));
}

DocumentPreview buildDocumentPreview(String fileName, Uint8List bytes) {
  final extension = p.extension(fileName).toLowerCase();
  final badge = _badgeFor(fileName, extension);
  try {
    if (_richDocumentExtensions.contains(extension)) {
      return _extractRichDocument(extension, badge, bytes);
    }
    if (_legacyDocumentExtensions.contains(extension)) {
      return _extractLegacy(extension, badge, bytes);
    }
    if (isTextPreviewName(fileName)) {
      return _extractText(fileName, extension, badge, bytes);
    }
    return _extractUnknown(extension, badge, bytes);
  } on _PreviewFailure catch (error) {
    return DocumentPreview(
      badge: badge,
      message: error.message,
      detail: 'The file is still safe in your vault.',
    );
  } on Object {
    return DocumentPreview(
      badge: badge,
      message: 'Could not read this file.',
      detail: 'The file is still safe in your vault.',
    );
  }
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

DocumentPreview _extractRichDocument(
  String extension,
  String badge,
  Uint8List bytes,
) {
  switch (extension) {
    case '.docx':
      return _extractDocx(badge, bytes);
    case '.xlsx':
      return _extractXlsx(badge, bytes);
    case '.pptx':
      return _extractPptx(badge, bytes);
    case '.odt':
    case '.ods':
    case '.odp':
      return _extractOdf(extension, badge, bytes);
    case '.rtf':
      return _extractRtf(badge, bytes);
    case '.epub':
      return _extractEpub(badge, bytes);
  }
  throw const _PreviewFailure('Could not read this document.');
}

DocumentPreview _extractText(
  String fileName,
  String extension,
  String badge,
  Uint8List bytes,
) {
  if (bytes.length >= maxTextPreviewBytes) {
    return DocumentPreview(
      badge: badge,
      message: 'File is too large to preview as text',
      detail: '${_formatSize(bytes.length)} · Limit is '
          '${_formatSize(maxTextPreviewBytes)}',
    );
  }
  final text = utf8.decode(bytes, allowMalformed: true);
  if (text.trim().isEmpty) {
    return DocumentPreview(
      badge: badge,
      message: 'This file is empty.',
      detail: _formatSize(bytes.length),
    );
  }
  final isSvg = extension == '.svg';
  final monospace = isSvg || !_proseExtensions.contains(extension);
  return DocumentPreview(
    badge: badge,
    text: text,
    notice: isSvg ? 'Showing SVG source.' : null,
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
    archive = ZipDecoder().decodeBytes(bytes);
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

ArchiveFile? _findEntry(Archive archive, String path) {
  final wanted = path.replaceAll('\\', '/').toLowerCase();
  for (final file in archive.files) {
    if (file.isFile &&
        file.name.replaceAll('\\', '/').toLowerCase() == wanted) {
      return file;
    }
  }
  return null;
}

Uint8List _readEntry(ArchiveFile file, {int? maxBytes}) {
  final limit = maxBytes ?? maxArchiveEntryBytes;
  if (file.size > limit) {
    throw const _PreviewFailure('This document is too large to preview.');
  }
  final Uint8List? data;
  try {
    data = file.readBytes();
  } on Object {
    throw const _PreviewFailure(
      'Could not read this document. It may be damaged.',
    );
  }
  if (data == null) {
    throw const _PreviewFailure('Could not read this document.');
  }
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
  final joined = ref.startsWith('/')
      ? ref.substring(1)
      : (baseDir.isEmpty || baseDir == '.' ? ref : '$baseDir/$ref');
  final parts = <String>[];
  for (final part in joined.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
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

XmlDocument _parseXml(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  try {
    return XmlDocument.parse(
      text.startsWith('\uFEFF') ? text.substring(1) : text,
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

Map<String, String> _parseRelationships(
  Archive archive,
  String entryPath,
  String baseDir,
) {
  final entry = _findEntry(archive, entryPath);
  if (entry == null) return const {};
  try {
    final document = _parseXml(_readEntry(entry));
    final map = <String, String>{};
    for (final rel
        in _descendantsByLocal(document.rootElement, 'Relationship')) {
      final id =
          _attrLocalIgnoreCase(rel, 'Id') ?? _attrLocalIgnoreCase(rel, 'id');
      final target = _attrLocalIgnoreCase(rel, 'Target') ??
          _attrLocalIgnoreCase(rel, 'target');
      if (id != null && target != null) {
        map[id] = _resolveZipPath(baseDir, target);
      }
    }
    return map;
  } on _PreviewFailure {
    return const {};
  }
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

DocumentPreview _extractDocx(String badge, Uint8List bytes) {
  final archive = _openArchive(bytes);
  final entry = _findEntry(archive, 'word/document.xml');
  if (entry == null) {
    throw const _PreviewFailure('Could not read this Word document.');
  }
  final document = _parseXml(_readEntry(entry));
  final body =
      _firstDescendant(document.rootElement, 'body') ?? document.rootElement;
  final sink = _TextSink();
  _appendDocxBlocks(body, sink);
  return _finish(badge, sink);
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
    } else if (local == 'customXml') {
      _appendDocxBlocks(child, sink);
    }
  }
}

String _docxParagraphText(XmlElement paragraph) {
  final out = StringBuffer();
  void visit(XmlNode node) {
    if (node is XmlText) {
      out.write(node.value);
      return;
    }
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

DocumentPreview _extractXlsx(String badge, Uint8List bytes) {
  final archive = _openArchive(bytes);
  final shared = _xlsxSharedStrings(archive);
  final sheets = _xlsxSheetRefs(archive);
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
    final entry = _findEntry(archive, sheet.path);
    if (entry == null) continue;
    final document = _parseXml(_readEntry(entry));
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

List<String> _xlsxSharedStrings(Archive archive) {
  final entry = _findEntry(archive, 'xl/sharedStrings.xml');
  if (entry == null) return const [];
  final document = _parseXml(_readEntry(entry));
  final strings = <String>[];
  for (final item in _descendantsByLocal(document.rootElement, 'si')) {
    strings.add(_xmlRunsText(item));
  }
  return strings;
}

String _xmlRunsText(XmlElement element) {
  final out = StringBuffer();
  void visit(XmlNode node) {
    if (node is XmlText) {
      out.write(node.value);
      return;
    }
    if (node is! XmlElement) return;
    if (node.name.local == 't') {
      out.write(node.innerText);
      return;
    }
    if (node.name.local == 'rPh') return;
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final child in element.children) {
    visit(child);
  }
  return out.toString();
}

List<_SheetRef> _xlsxSheetRefs(Archive archive) {
  final rels = _parseRelationships(
    archive,
    'xl/_rels/workbook.xml.rels',
    'xl',
  );
  final workbook = _findEntry(archive, 'xl/workbook.xml');
  final refs = <_SheetRef>[];
  if (workbook != null) {
    try {
      final document = _parseXml(_readEntry(workbook));
      for (final sheet in _descendantsByLocal(document.rootElement, 'sheet')) {
        final name = _attrLocal(sheet, 'name') ?? 'Sheet ${refs.length + 1}';
        final id = _relIdAttr(sheet) ?? _attrLocal(sheet, 'id');
        final target = id == null ? null : rels[id];
        if (target != null && _findEntry(archive, target) != null) {
          refs.add(_SheetRef(name, target));
        }
      }
    } on _PreviewFailure {
      refs.clear();
    }
  }
  if (refs.isNotEmpty) return refs;
  final pattern = RegExp(
    r'^xl/worksheets/sheet(\d+)\.xml$',
    caseSensitive: false,
  );
  final candidates = <(int, String)>[];
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = file.name.replaceAll('\\', '/');
    final match = pattern.firstMatch(name);
    if (match != null) {
      final number = int.tryParse(match.group(1)!) ?? 0;
      candidates.add((number, name));
    }
  }
  candidates.sort((a, b) => a.$1.compareTo(b.$1));
  return [
    for (final candidate in candidates)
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

// PPTX

DocumentPreview _extractPptx(String badge, Uint8List bytes) {
  final archive = _openArchive(bytes);
  final slides = _pptxSlidePaths(archive);
  if (slides.isEmpty) {
    throw const _PreviewFailure('Could not read this presentation.');
  }
  final sink = _TextSink();
  var omitted = false;
  for (var index = 0; index < slides.length; index++) {
    if (index >= maxSlides) {
      omitted = true;
      break;
    }
    final entry = _findEntry(archive, slides[index]);
    if (entry == null) continue;
    final document = _parseXml(_readEntry(entry));
    if (!sink.isEmpty) sink.line();
    sink.line('--- Slide ${index + 1} ---');
    for (final paragraph in _descendantsByLocal(
      document.rootElement,
      'p',
    )) {
      final text = _pptxParagraphText(paragraph).trim();
      if (text.isNotEmpty) sink.line(text);
    }
  }
  return _finish(
    badge,
    sink,
    extraNotice:
        omitted ? 'Only the first $maxSlides slides were extracted.' : null,
  );
}

String _pptxParagraphText(XmlElement paragraph) {
  final out = StringBuffer();
  void visit(XmlNode node) {
    if (node is XmlText) {
      out.write(node.value);
      return;
    }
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

List<String> _pptxSlidePaths(Archive archive) {
  final rels = _parseRelationships(
    archive,
    'ppt/_rels/presentation.xml.rels',
    'ppt',
  );
  final presentation = _findEntry(archive, 'ppt/presentation.xml');
  final ordered = <String>[];
  if (presentation != null && rels.isNotEmpty) {
    try {
      final document = _parseXml(_readEntry(presentation));
      for (final slide in _descendantsByLocal(document.rootElement, 'sldId')) {
        final relId = _relIdAttr(slide);
        final target = relId == null ? null : rels[relId];
        if (target != null &&
            !ordered.contains(target) &&
            _findEntry(archive, target) != null) {
          ordered.add(target);
        }
      }
    } on _PreviewFailure {
      ordered.clear();
    }
  }
  if (ordered.isNotEmpty) return ordered;
  final pattern = RegExp(
    r'^ppt/slides/slide(\d+)\.xml$',
    caseSensitive: false,
  );
  final candidates = <(int, String)>[];
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = file.name.replaceAll('\\', '/');
    final match = pattern.firstMatch(name);
    if (match != null) {
      candidates.add((int.tryParse(match.group(1)!) ?? 0, name));
    }
  }
  candidates.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final candidate in candidates) candidate.$2];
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

DocumentPreview _extractOdf(String extension, String badge, Uint8List bytes) {
  final archive = _openArchive(bytes);
  final entry = _findEntry(archive, 'content.xml');
  if (entry == null) {
    throw const _PreviewFailure('Could not read this document.');
  }
  final document = _parseXml(_readEntry(entry));
  final body =
      _firstDescendant(document.rootElement, 'body') ?? document.rootElement;
  final sink = _TextSink();
  final state = _OdfState(sink, showTableNames: extension == '.ods');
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
  final source = utf8.decode(bytes, allowMalformed: true);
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
  int _ucSkip = 1;
  int _fallbackSkip = 0;
  int _index = 0;

  bool get _skipping => _skipStack.last;
  bool get _isDone => _index >= input.length;

  void run() {
    if (_isDone) return;
    while (!_isDone) {
      final code = input.codeUnitAt(_index);
      if (code == 0x7b) {
        _index++;
        _skipStack.add(_skipping);
      } else if (code == 0x7d) {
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
    _out.write(char);
  }

  void _emit(String text) {
    if (!_skipping) _out.write(text);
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
    switch (word) {
      case 'par':
      case 'line':
      case 'sect':
      case 'page':
        _out.write('\n');
      case 'tab':
        _out.write('\t');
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
    _out.writeCharCode(value & 0xff);
  }

  void _flush() {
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

DocumentPreview _extractEpub(String badge, Uint8List bytes) {
  final archive = _openArchive(bytes);
  final chapters = _epubChapterPaths(archive);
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
    final entry = _findEntry(archive, path);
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
  if (opfPath != null) {
    final opfEntry = _findEntry(archive, opfPath);
    if (opfEntry != null) {
      final spine = _epubSpinePaths(archive, opfEntry, opfPath);
      if (spine.isNotEmpty) return spine;
    }
  }
  return _epubFallbackPaths(archive);
}

List<String> _epubSpinePaths(
  Archive archive,
  ArchiveFile opfEntry,
  String opfPath,
) {
  try {
    final document = _parseXml(_readEntry(opfEntry));
    final manifest = <String, String>{};
    for (final item in _descendantsByLocal(document.rootElement, 'item')) {
      final id = _attrLocal(item, 'id');
      final href = _attrLocal(item, 'href');
      if (id != null && href != null) manifest[id] = href;
    }
    final dir = p.posix.dirname(opfPath);
    final baseDir = dir == '.' ? '' : dir;
    final paths = <String>[];
    for (final ref in _descendantsByLocal(
      document.rootElement,
      'itemref',
    )) {
      final idRef = _attrLocal(ref, 'idref');
      final href = idRef == null ? null : manifest[idRef];
      if (href == null) continue;
      final resolved = _resolveZipPath(baseDir, href);
      if (_findEntry(archive, resolved) != null && !paths.contains(resolved)) {
        paths.add(resolved);
      }
    }
    return paths;
  } on _PreviewFailure {
    return const [];
  }
}

List<String> _epubFallbackPaths(Archive archive) {
  final paths = <String>[];
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = file.name.replaceAll('\\', '/');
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
  final source = utf8.decode(raw, allowMalformed: true);
  final out = StringBuffer();
  try {
    final document = XmlDocument.parse(source);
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

void _collectHtmlFallback(String source, StringBuffer out) {
  var text = source.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ');
  for (final tag in ['script', 'style', 'head']) {
    text = text.replaceAll(
      RegExp('<$tag\\b[^>]*>.*?</$tag>', caseSensitive: false, dotAll: true),
      ' ',
    );
  }
  text = text.replaceAll(
    RegExp(
      r'<(br|/p|/div|/h[1-6]|/li|/tr|/blockquote)\b[^>]*>',
      caseSensitive: false,
    ),
    '\n',
  );
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  out.write(_decodeHtmlEntities(text));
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
      return switch (entity) {
        'nbsp' => ' ',
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        _ => match.group(0)!,
      };
    },
  );
}

String _normalizeProse(String text) {
  final lines = <String>[];
  for (final raw
      in text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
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

// Legacy binary .doc/.xls/.ppt

DocumentPreview _extractLegacy(
  String extension,
  String badge,
  Uint8List bytes,
) {
  final sink = _TextSink();
  var index = 0;
  while (index < bytes.length) {
    final run = _legacyRunAt(bytes, index);
    if (run == null) {
      index++;
      continue;
    }
    if (_looksLikeText(run.text)) {
      sink.line(run.text.trim());
    }
    index = run.end;
  }
  const notice =
      'Legacy format. Showing recovered text. Formatting and some content may be missing.';
  final text = sink.take();
  if (text.isEmpty) {
    return DocumentPreview(
      badge: badge,
      message: 'No readable text was found in this legacy file.',
      detail: 'Legacy formats can only be partially previewed.',
    );
  }
  return DocumentPreview(
    badge: badge,
    text: text,
    notice: notice,
  );
}

({String text, int end})? _legacyRunAt(Uint8List bytes, int start) {
  final little = _utf16RunAt(bytes, start, littleEndian: true);
  if (little != null) return little;
  final big = _utf16RunAt(bytes, start, littleEndian: false);
  if (big != null) return big;
  final asciiEnd = _asciiRunEnd(bytes, start);
  if (asciiEnd == start) return null;
  return (
    text: String.fromCharCodes(bytes, start, asciiEnd),
    end: asciiEnd,
  );
}

({String text, int end})? _utf16RunAt(
  Uint8List bytes,
  int start, {
  required bool littleEndian,
}) {
  if (start + 1 >= bytes.length) return null;
  var index = start;
  var pairs = 0;
  final out = StringBuffer();
  bool printable(int code) =>
      (code >= 0x20 && code <= 0x7e) ||
      code == 0x09 ||
      code == 0x0a ||
      code == 0x0d;
  while (index + 1 < bytes.length) {
    final code = littleEndian
        ? bytes[index] | (bytes[index + 1] << 8)
        : (bytes[index] << 8) | bytes[index + 1];
    if (!printable(code)) break;
    out.writeCharCode(code);
    index += 2;
    pairs++;
  }
  // A lone zero byte next to ASCII must not swallow the start of that run.
  if (pairs < 2) return null;
  return (text: out.toString(), end: index);
}

int _asciiRunEnd(Uint8List bytes, int start) {
  var index = start;
  while (index < bytes.length) {
    final byte = bytes[index];
    if ((byte >= 0x20 && byte <= 0x7e) || byte == 0x09) {
      index++;
    } else {
      break;
    }
  }
  return index;
}

bool _looksLikeText(String text) {
  final trimmed = text.trim();
  if (trimmed.length < 4) return false;
  var letters = 0;
  var alphanumeric = 0;
  var nonSpace = 0;
  for (final code in trimmed.codeUnits) {
    final isLetter =
        (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a);
    final isDigit = code >= 0x30 && code <= 0x39;
    if (isLetter) letters++;
    if (isLetter || isDigit) alphanumeric++;
    if (code != 0x20 && code != 0x09) nonSpace++;
  }
  return letters >= 2 && alphanumeric * 2 >= nonSpace;
}
