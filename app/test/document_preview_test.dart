import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/file_kinds.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/ui/theme.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:orbit/viewer/document_preview.dart';
import 'package:orbit/viewer/viewer_screen.dart';

import 'fixtures/office_fixtures.dart';

class _FakeFileService extends VaultService {
  _FakeFileService({
    required super.db,
    required super.gateway,
    required super.metadataGateway,
    required super.session,
    required super.clockFactory,
    required this.bytes,
  });

  final Uint8List bytes;

  @override
  Future<Uint8List> readFileBytes(String nodeId) async => bytes;
}

_FakeFileService _service(Uint8List bytes) {
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  return _FakeFileService(
    db: db,
    gateway: FakeGateway(),
    metadataGateway: InMemoryMetadataGateway(),
    session: VaultSession.fromMasterKey(Uint8List(32)),
    clockFactory: () => const HybridClock(
      physicalMillis: 1700000000000,
      counter: 0,
      deviceId: 'document-preview-test',
    ),
    bytes: bytes,
  );
}

Widget _app(Widget home, VaultService service) {
  return ProviderScope(
    overrides: [vaultServiceProvider.overrideWithValue(service)],
    child: MaterialApp(theme: orbitTheme(), home: home),
  );
}

void _useView(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Uint8List _zipBytes(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.add(ArchiveFile.bytes(entry.key, entry.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

Uint8List _zip(Map<String, String> files) => _zipBytes({
      for (final entry in files.entries) entry.key: utf8.encode(entry.value),
    });

const _docxDocumentXml =
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body>
<w:p><w:r><w:t>Hello from DOCX preview</w:t></w:r></w:p>
<w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p>
<w:tbl>
<w:tr>
<w:tc><w:p><w:r><w:t>Cell A</w:t></w:r></w:p></w:tc>
<w:tc><w:p><w:r><w:t>Cell B</w:t></w:r></w:p></w:tc>
</w:tr>
<w:tr>
<w:tc><w:p><w:r><w:t>Cell C</w:t></w:r></w:p></w:tc>
<w:tc><w:p><w:r><w:t>Cell D</w:t></w:r></w:p></w:tc>
</w:tr>
</w:tbl>
<w:p><w:r><w:t>Closing line</w:t></w:r></w:p>
</w:body>
</w:document>''';

Uint8List _docxFixture() => _zip({
      '[Content_Types].xml': '<?xml version="1.0"?><Types/>',
      'word/document.xml': _docxDocumentXml,
    });

Uint8List _xlsxFixture() => _zip({
      'xl/workbook.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets>
<sheet name="Budget" sheetId="1" r:id="rId1"/>
<sheet name="Notes" sheetId="2" r:id="rId2"/>
</sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels': '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="worksheet" Target="worksheets/sheet2.xml"/>
</Relationships>''',
      'xl/sharedStrings.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<si><t>Alpha</t></si>
<si><t>Beta</t></si>
</sst>''',
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetData>
<row r="1">
<c r="A1" t="s"><v>0</v></c>
<c r="B1" t="inlineStr"><is><t>Inline</t></is></c>
</row>
<row r="2">
<c r="A2"><v>42</v></c>
<c r="B2" t="s"><v>1</v></c>
</row>
</sheetData>
</worksheet>''',
      'xl/worksheets/sheet2.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetData>
<row r="1"><c r="A1" t="inlineStr"><is><t>Second sheet cell</t></is></c></row>
</sheetData>
</worksheet>''',
    });

Uint8List _pptxFixture() => _zip({
      'ppt/presentation.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<p:sldIdLst>
<p:sldId id="256" r:id="rId2"/>
<p:sldId id="257" r:id="rId1"/>
</p:sldIdLst>
</p:presentation>''',
      'ppt/_rels/presentation.xml.rels':
          '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="slide" Target="slides/slide1.xml"/>
<Relationship Id="rId2" Type="slide" Target="slides/slide2.xml"/>
</Relationships>''',
      'ppt/slides/slide1.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
 xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
<p:cSld><p:spTree><p:sp><p:txBody>
<a:p><a:r><a:t>Slide one title</a:t></a:r></a:p>
<a:p><a:r><a:t>Slide one body</a:t></a:r></a:p>
</p:txBody></p:sp></p:spTree></p:cSld>
</p:sld>''',
      'ppt/slides/slide2.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
 xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
<p:cSld><p:spTree><p:sp><p:txBody>
<a:p><a:r><a:t>Slide two first</a:t></a:r></a:p>
</p:txBody></p:sp></p:spTree></p:cSld>
</p:sld>''',
    });

Uint8List _odtFixture() => _zip({
      'content.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content
 xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
 xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0">
<office:body><office:text>
<text:h>Heading ODT</text:h>
<text:p>Paragraph with <text:s text:c="2"/>spacing</text:p>
<text:p>Second <text:span>styled</text:span> line</text:p>
<table:table>
<table:table-row>
<table:table-cell><text:p>Row cell</text:p></table:table-cell>
<table:table-cell><text:p>Right cell</text:p></table:table-cell>
</table:table-row>
</table:table>
</office:text></office:body>
</office:document-content>''',
    });

Uint8List _odsFixture() => _zip({
      'content.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content
 xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
 xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0">
<office:body><office:spreadsheet>
<table:table table:name="Budget">
<table:table-row>
<table:table-cell office:value-type="string"><text:p>Item</text:p></table:table-cell>
<table:table-cell office:value-type="string"><text:p>Cost</text:p></table:table-cell>
</table:table-row>
<table:table-row>
<table:table-cell office:value-type="string"><text:p>Tea</text:p></table:table-cell>
<table:table-cell office:value-type="float" office:value="3.5"><text:p>3.5</text:p></table:table-cell>
</table:table-row>
<table:table-row table:number-rows-repeated="1000000">
<table:table-cell table:number-columns-repeated="16384"/>
</table:table-row>
</table:table>
</office:spreadsheet></office:body>
</office:document-content>''',
    });

Uint8List _odpFixture() => _zip({
      'content.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content
 xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
 xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0">
<office:body><office:presentation>
<draw:page draw:name="One">
<draw:frame><draw:text-box><text:p>First deck slide</text:p></draw:text-box></draw:frame>
</draw:page>
<draw:page draw:name="Two">
<draw:frame><draw:text-box>
<text:h>Second deck</text:h>
<text:p>Deck bullet</text:p>
</draw:text-box></draw:frame>
</draw:page>
</office:presentation></office:body>
</office:document-content>''',
    });

Uint8List _epubFixture(
        {String chapter1 = 'first', String chapter2 = 'second'}) =>
    _zip({
      'META-INF/container.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles>
<rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
</rootfiles>
</container>''',
      'OEBPS/content.opf': '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
<manifest>
<item id="c2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
<item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
</manifest>
<spine><itemref idref="c2"/><itemref idref="c1"/></spine>
</package>''',
      'OEBPS/chapter1.xhtml': chapter1,
      'OEBPS/chapter2.xhtml': chapter2,
    });

const _svgSource =
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">'
    '<rect width="24" height="24" fill="red"/></svg>';

Uint8List _utf16WithBom(String text, {bool littleEndian = true}) {
  final bytes = utf16leBytes(text);
  if (littleEndian) {
    return Uint8List.fromList([0xFF, 0xFE, ...bytes]);
  }
  final out = <int>[0xFE, 0xFF];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    out
      ..add(bytes[i + 1])
      ..add(bytes[i]);
  }
  return Uint8List.fromList(out);
}

Uint8List _pptxPackage(
  List<Uint8List> slides, {
  Map<String, List<int>> extra = const {},
}) {
  final count = slides.length;
  final sldIds = [
    for (var i = 0; i < count; i++)
      '<p:sldId id="${256 + i}" r:id="rId${i + 1}"/>',
  ].join();
  final rels = [
    for (var i = 0; i < count; i++)
      '<Relationship Id="rId${i + 1}" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
          'relationships/slide" Target="slides/slide${i + 1}.xml"/>',
  ].join();
  final files = <String, List<int>>{
    '[Content_Types].xml': utf8.encode('<?xml version="1.0"?><Types '
        'xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'),
    '_rels/.rels': utf8.encode(
      '<?xml version="1.0"?><Relationships '
      'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
      'relationships/officeDocument" Target="ppt/presentation.xml"/>'
      '</Relationships>',
    ),
    'ppt/presentation.xml': utf8.encode(
      '<?xml version="1.0"?><p:presentation '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/'
      'relationships"><p:sldIdLst>$sldIds</p:sldIdLst></p:presentation>',
    ),
    'ppt/_rels/presentation.xml.rels': utf8.encode(
      '<?xml version="1.0"?><Relationships '
      'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$rels</Relationships>',
    ),
    for (var i = 0; i < count; i++) 'ppt/slides/slide${i + 1}.xml': slides[i],
    ...extra,
  };
  return _zipBytes(files);
}

Uint8List _pptxSlide(String body) => Uint8List.fromList(
      utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<p:cSld><p:spTree><p:sp><p:txBody>$body</p:txBody></p:sp>'
        '</p:spTree></p:cSld></p:sld>',
      ),
    );

void main() {
  group('document preview extraction', () {
    test('DOCX keeps paragraphs and table rows in reading order', () {
      final preview = buildDocumentPreview('report.docx', _docxFixture());
      expect(preview.badge, 'DOCX');
      expect(preview.text, isNotNull);
      final text = preview.text!;
      expect(text, contains('Hello from DOCX preview'));
      expect(text, contains('Second paragraph'));
      expect(text, contains('Cell A\tCell B'));
      expect(text, contains('Cell C\tCell D'));
      expect(text, contains('Closing line'));
      expect(
        text.indexOf('Hello from DOCX preview'),
        lessThan(text.indexOf('Cell A\tCell B')),
      );
      expect(
        text.indexOf('Cell C\tCell D'),
        lessThan(text.indexOf('Closing line')),
      );
    });

    test(
        'XLSX extracts sheet names, shared strings, inline strings and numbers',
        () {
      final preview = buildDocumentPreview('budget.xlsx', _xlsxFixture());
      expect(preview.badge, 'XLSX');
      final text = preview.text!;
      expect(text, contains('## Budget'));
      expect(text, contains('Alpha\tInline'));
      expect(text, contains('42\tBeta'));
      expect(text, contains('## Notes'));
      expect(text, contains('Second sheet cell'));
      expect(text.indexOf('## Budget'), lessThan(text.indexOf('## Notes')));
    });

    test('PPTX follows slide order and marks each slide', () {
      final preview = buildDocumentPreview('deck.pptx', _pptxFixture());
      expect(preview.badge, 'PPTX');
      final text = preview.text!;
      expect(text, contains('--- Slide 1 ---'));
      expect(text, contains('--- Slide 2 ---'));
      expect(text, contains('Slide two first'));
      expect(text, contains('Slide one title'));
      expect(
        text.indexOf('Slide two first'),
        lessThan(text.indexOf('Slide one title')),
      );
      expect(
        text.indexOf('--- Slide 1 ---'),
        lessThan(text.indexOf('Slide two first')),
      );
    });

    test('ODT keeps headings, paragraphs and table cells', () {
      final preview = buildDocumentPreview('memo.odt', _odtFixture());
      expect(preview.badge, 'ODT');
      final text = preview.text!;
      expect(text, contains('Heading ODT'));
      expect(text, contains('Paragraph with spacing'));
      expect(text, contains('Second styled line'));
      expect(text, contains('Row cell\tRight cell'));
    });

    test('ODS reads cells in order and skips huge repeated empty rows', () {
      final preview = buildDocumentPreview('sheet.ods', _odsFixture());
      expect(preview.badge, 'ODS');
      final text = preview.text!;
      expect(text, contains('## Budget'));
      expect(text, contains('Item\tCost'));
      expect(text, contains('Tea\t3.5'));
    });

    test('ODP extracts slides in order with slide markers', () {
      final preview = buildDocumentPreview('talk.odp', _odpFixture());
      expect(preview.badge, 'ODP');
      final text = preview.text!;
      expect(text, contains('--- Slide 1 ---'));
      expect(text, contains('First deck slide'));
      expect(text, contains('--- Slide 2 ---'));
      expect(text, contains('Second deck'));
      expect(text, contains('Deck bullet'));
      expect(
        text.indexOf('First deck slide'),
        lessThan(text.indexOf('Second deck')),
      );
    });

    test('RTF strips control words and destination groups', () {
      const rtf = r'{\rtf1\ansi{\fonttbl{\f0 Arial;}}\f0\fs24 '
          r'Hello \b bold\b0\par Second line\tab tabbed\par}';
      final preview = buildDocumentPreview(
        'note.rtf',
        Uint8List.fromList(utf8.encode(rtf)),
      );
      expect(preview.badge, 'RTF');
      final text = preview.text!;
      expect(text, contains('Hello bold'));
      expect(text, contains('Second line tabbed'));
      expect(text, isNot(contains('Arial')));
    });

    test('EPUB follows the spine and strips markup', () {
      final preview = buildDocumentPreview(
        'book.epub',
        _epubFixture(
          chapter1: '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>Ignored title</title></head>
<body><h1>Chapter One</h1><p>First chapter body &amp; more.</p></body>
</html>''',
          chapter2: '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>Ignored too</title></head>
<body><h1>Chapter Two</h1><p>Second chapter body.</p></body>
</html>''',
        ),
      );
      expect(preview.badge, 'EPUB');
      final text = preview.text!;
      expect(text, contains('Chapter Two'));
      expect(text, contains('Second chapter body.'));
      expect(text, contains('Chapter One'));
      expect(text, contains('First chapter body & more.'));
      expect(text, isNot(contains('Ignored title')));
      expect(
          text.indexOf('Chapter Two'), lessThan(text.indexOf('Chapter One')));
    });

    test('EPUB falls back to readable text for non-XML chapters', () {
      final preview = buildDocumentPreview(
        'loose.epub',
        _epubFixture(
          chapter1:
              '<html><body><p>Fallback &nbsp; text</p><br>next line</body></html>',
          chapter2: '<html><body><p>Second &amp; simple</p></body></html>',
        ),
      );
      final text = preview.text!;
      expect(text, contains('Second & simple'));
      expect(text, contains('Fallback text'));
      expect(text, contains('next line'));
      expect(text, isNot(contains('<p>')));
    });

    test('large extracted text is clipped with a notice', () {
      final longText = List.filled(20000, 'abcdefghij').join();
      final preview = buildDocumentPreview(
        'long.docx',
        _zip({
          'word/document.xml': '<w:document xmlns:w="urn:test"><w:body>'
              '<w:p><w:r><w:t>$longText</w:t></w:r></w:p>'
              '</w:body></w:document>',
        }),
      );
      expect(preview.text, isNotNull);
      expect(preview.text!.length, lessThanOrEqualTo(maxExtractedChars));
      expect(preview.notice, contains('truncated'));
    });

    test('SVG previews as labeled source in the extractor', () {
      final preview = buildDocumentPreview(
        'icon.svg',
        Uint8List.fromList(utf8.encode(_svgSource)),
      );
      expect(preview.badge, 'SVG');
      expect(preview.text, contains('<svg'));
      expect(preview.notice, contains('SVG source'));
    });
  });

  group('text, legacy and fallback previews', () {
    test('code and dotfiles preview as text without crashing on bad UTF-8', () {
      const names = [
        'main.dart',
        'app.tsx',
        'index.py',
        'script.sh',
        'query.sql',
        'README.rst',
        'captions.vtt',
        'notes.toml',
        'site.html',
        '.gitignore',
        '.env',
        '.env.local',
      ];
      for (final name in names) {
        expect(isTextPreviewName(name), isTrue, reason: name);
        final preview = buildDocumentPreview(
          name,
          Uint8List.fromList([0x48, 0x69, 0xff, 0x0a, 0x21]),
        );
        expect(preview.message, isNull, reason: name);
        expect(preview.text, contains('Hi'), reason: name);
        expect(preview.text, contains('ÿ'), reason: name);
      }
    });

    test('oversized text file previews the first capped portion', () {
      final content = List<int>.filled(maxTextPreviewBytes + 1024, 0x41);
      final preview = buildDocumentPreview(
        'huge.log',
        Uint8List.fromList(content),
      );
      expect(preview.message, isNull);
      expect(preview.text, isNotNull);
      expect(preview.text!.length, maxExtractedChars);
      expect(preview.text, startsWith('AAAA'));
      expect(preview.notice, contains('Showing the first'));
      expect(preview.notice, contains('truncated'));
    });

    test('legacy doc, xls and ppt recover printable ASCII and UTF-16LE runs',
        () {
      final ascii = utf8.encode('Legacy readable body text');
      final utf16 = <int>[];
      for (final unit in 'Recovered unicode line'.codeUnits) {
        utf16
          ..add(unit & 0xff)
          ..add((unit >> 8) & 0xff);
      }
      final bytes = Uint8List.fromList([
        0xd0,
        0xcf,
        0x11,
        0xe0,
        0x00,
        0x00,
        ...ascii,
        0x00,
        0x01,
        0x02,
        0xff,
        ...utf16,
        0x00,
      ]);
      for (final extension in ['.doc', '.xls', '.ppt']) {
        final preview = buildDocumentPreview('old$extension', bytes);
        expect(preview.badge, extension.substring(1).toUpperCase());
        expect(preview.notice, contains('Legacy format'));
        expect(preview.message, isNull, reason: extension);
        expect(preview.text, contains('Legacy readable body text'));
        expect(preview.text, contains('Recovered unicode line'));
        expect(preview.text, isNot(contains('No preview')));
      }
    });

    test('corrupt zip fails gracefully with a readable message', () {
      final preview = buildDocumentPreview(
        'broken.docx',
        Uint8List.fromList(utf8.encode('not a zip archive')),
      );
      expect(preview.badge, 'DOCX');
      expect(preview.message, isNotNull);
      expect(preview.message, isNot(contains('No preview')));
      expect(preview.text, isNull);
    });

    test('oversized archive entry is refused before decompression', () {
      final bomb = _zipBytes({
        'word/document.xml': Uint8List(maxArchiveEntryBytes + 1),
      });
      final preview = buildDocumentPreview('bomb.docx', bomb);
      expect(preview.message, contains('too large'));
      expect(preview.text, isNull);
    });

    test('unknown binary format shows a safe hex excerpt fallback', () {
      final preview = buildDocumentPreview(
        'blob.bin',
        Uint8List.fromList([0x00, 0x01, 0x02, 0xff, 0x41, 0x42]),
      );
      expect(preview.badge, 'BIN');
      expect(preview.message, 'Preview not available for this format');
      expect(preview.detail, contains('BIN'));
      expect(preview.text, contains('00 01 02 ff 41 42'));
      expect(preview.text, contains('..AB'));
      expect(preview.monospace, isTrue);
      expect(preview.message, isNot(contains('No preview')));
    });
  });

  group('legacy office binary extraction', () {
    test('legacy PPT reads CFB mini-stream records in slide order', () {
      final preview = buildDocumentPreview('deck.ppt', legacyPptFixture());
      expect(preview.badge, 'PPT');
      expect(preview.message, isNull);
      expect(preview.notice, contains('Legacy format'));
      final text = preview.text!;
      expect(text, contains('--- Slide 1 ---'));
      expect(text, contains('--- Slide 2 ---'));
      expect(text, contains('First slide café 世界\nsecond line'));
      expect(text, contains('Price €5 — “quoted”\nnext'));
      expect(
        text.indexOf('First slide café'),
        lessThan(text.indexOf('Price €5')),
      );
      expect(text, isNot(contains('Hidden notes text')));
      expect(text, isNot(contains('Master layout text')));
    });

    test('legacy PPT handles DIFAT, FAT streams and outline fallback', () {
      final difat = buildDocumentPreview(
        'difat.ppt',
        legacyPptFixture(forceDifat: true),
      );
      expect(difat.message, isNull);
      expect(difat.text, contains('First slide café'));

      final bigText = 'FAT stream slide ${'A' * 2600}';
      final stream = [
        ...pptDocumentContainer(slideCount: 1),
        ...pptSlideContainer([pptTextChars(bigText)]),
      ];
      final bytes = buildCompoundFile({'PowerPoint Document': stream});
      final fat = buildDocumentPreview('fat.ppt', bytes);
      expect(fat.message, isNull);
      expect(fat.text, contains('FAT stream slide'));
      expect(fat.text, contains('A' * 100));

      final outline = buildDocumentPreview(
        'outline.ppt',
        legacyPptFixture(outlineOnly: true),
      );
      expect(outline.message, isNull);
      expect(outline.text, contains('Outline slide one'));
      expect(outline.text, contains('Outline deck'));
      expect(
        outline.text!.indexOf('Outline slide one'),
        lessThan(outline.text!.indexOf('Outline deck')),
      );
    });

    test('encrypted OLE reports password protection', () {
      for (final name in ['secret.docx', 'locked.ppt', 'hidden.bin']) {
        final preview = buildDocumentPreview(name, encryptedOleFixture());
        expect(preview.message, contains('password'), reason: name);
        expect(preview.text, isNull, reason: name);
      }
    });

    test('legacy doc and xls extract text from compound file streams', () {
      final docBytes = buildCompoundFile({
        'WordDocument': utf16leBytes('Legacy DOC café'),
      });
      final doc = buildDocumentPreview('old.doc', docBytes);
      expect(doc.message, isNull);
      expect(doc.notice, contains('Legacy format'));
      expect(doc.text, contains('Legacy DOC café'));

      final xlsBytes = buildCompoundFile({
        'Workbook': utf16leBytes('Legacy XLS café'),
      });
      final xls = buildDocumentPreview('old.xls', xlsBytes);
      expect(xls.message, isNull);
      expect(xls.text, contains('Legacy XLS café'));
    });
  });

  group('modern office extraction edge cases', () {
    test('PPTX extracts charts, SmartArt, notes and strips run whitespace', () {
      final slide1 = _pptxSlide(
        '<a:p><a:r><a:t>Quarterly </a:t></a:r>\n'
        '    <a:r><a:t>Report</a:t></a:r></a:p>'
        '<a:p><a:r><a:t>Body line</a:t></a:r></a:p>',
      );
      final slide2 = _pptxSlide(
        '<a:p><a:r><a:t>Second slide</a:t></a:r></a:p>',
      );
      const chartXml = '''<?xml version="1.0" encoding="UTF-8"?>
<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart"
 xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
<c:chart><c:title><c:tx><c:rich><a:p><a:r><a:t>Sales Chart</a:t></a:r></a:p>
</c:rich></c:tx></c:title><c:plotArea><c:ser><c:cat><c:strRef><c:strCache>
<c:pt idx="0"><c:v>Q1 Revenue</c:v></c:pt>
</c:strCache></c:strRef></c:cat></c:ser></c:plotArea></c:chart></c:chartSpace>''';
      const diagramXml = '''<?xml version="1.0" encoding="UTF-8"?>
<dgm:dataModel xmlns:dgm="http://schemas.openxmlformats.org/drawingml/2006/diagram"
 xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
<dgm:ptLst><dgm:pt type="node"><dgm:t><a:p><a:r><a:t>SmartArt Idea</a:t>
</a:r></a:p></dgm:t></dgm:pt></dgm:ptLst></dgm:dataModel>''';
      const notesXml = '''<?xml version="1.0" encoding="UTF-8"?>
<p:notes xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
 xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
<p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>Speaker notes here</a:t>
</a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:notes>''';
      const slide1Rels = '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/chart" Target="../charts/chart1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/diagramData" Target="../diagrams/data1.xml"/>
<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide1.xml"/>
</Relationships>''';
      final preview = buildDocumentPreview(
        'rich.pptx',
        _pptxPackage(
          [slide1, slide2],
          extra: {
            'ppt/slides/_rels/slide1.xml.rels': utf8.encode(slide1Rels),
            'ppt/charts/chart1.xml': utf8.encode(chartXml),
            'ppt/diagrams/data1.xml': utf8.encode(diagramXml),
            'ppt/notesSlides/notesSlide1.xml': utf8.encode(notesXml),
          },
        ),
      );
      expect(preview.message, isNull);
      final text = preview.text!;
      expect(text, contains('Quarterly Report'));
      expect(text, isNot(contains('Quarterly \n')));
      expect(text, contains('Body line'));
      expect(text, contains('Sales Chart'));
      expect(text, contains('Q1 Revenue'));
      expect(text, contains('SmartArt Idea'));
      expect(text, contains('Speaker notes here'));
      expect(text, contains('Second slide'));
      expect(
        text.indexOf('Quarterly Report'),
        lessThan(text.indexOf('Second slide')),
      );
    });

    test('PPTX decodes UTF-16 slide XML with BOM', () {
      const xml = '<?xml version="1.0" encoding="UTF-16"?>'
          '<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
          'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
          '<p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r>'
          '<a:t>Café 世界 slide</a:t></a:r></a:p></p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>';
      final preview = buildDocumentPreview(
        'utf16.pptx',
        _pptxPackage([_utf16WithBom(xml)]),
      );
      expect(preview.message, isNull);
      expect(preview.text, contains('Café 世界 slide'));
    });

    test('one malformed slide is skipped and the rest still preview', () {
      final preview = buildDocumentPreview(
        'broken-slide.pptx',
        _pptxPackage([
          _pptxSlide('<a:p><a:r><a:t>First slide text</a:t></a:r></a:p>'),
          Uint8List.fromList(utf8.encode('<p:sld><broken')),
          _pptxSlide('<a:p><a:r><a:t>Third slide survives</a:t></a:r></a:p>'),
        ]),
      );
      expect(preview.message, isNull);
      expect(preview.text, contains('First slide text'));
      expect(preview.text, contains('Third slide survives'));
      expect(preview.text, contains('--- Slide 3 ---'));
      expect(preview.notice, contains('could not be read'));
    });

    test('media-heavy PPTX over 32MB compressed archive previews', () {
      const mediaSize = 32 * 1024 * 1024 + 4096;
      final mediaBytes = Uint8List(mediaSize);
      final archive = Archive();
      archive.add(ArchiveFile.bytes(
        '[Content_Types].xml',
        utf8.encode('<?xml version="1.0"?><Types/>'),
      ));
      archive.add(ArchiveFile.bytes(
        '_rels/.rels',
        utf8.encode(
          '<?xml version="1.0"?><Relationships '
          'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
          'relationships/officeDocument" Target="ppt/presentation.xml"/>'
          '</Relationships>',
        ),
      ));
      archive.add(ArchiveFile.bytes(
        'ppt/presentation.xml',
        utf8.encode(
          '<?xml version="1.0"?><p:presentation '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/'
          'relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/>'
          '</p:sldIdLst></p:presentation>',
        ),
      ));
      archive.add(ArchiveFile.bytes(
        'ppt/_rels/presentation.xml.rels',
        utf8.encode(
          '<?xml version="1.0"?><Relationships '
          'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
          'relationships/slide" Target="slides/slide1.xml"/>'
          '</Relationships>',
        ),
      ));
      archive.add(ArchiveFile.bytes(
        'ppt/slides/slide1.xml',
        _pptxSlide('<a:p><a:r><a:t>Media heavy deck</a:t></a:r></a:p>'),
      ));
      final media = ArchiveFile(
        'ppt/media/video.bin',
        mediaBytes.length,
        mediaBytes,
      );
      media.compression = CompressionType.none;
      archive.add(media);
      final bytes = ZipEncoder().encodeBytes(archive);
      expect(bytes.length, greaterThan(32 * 1024 * 1024));
      final preview = buildDocumentPreview('heavy.pptx', bytes);
      expect(preview.message, isNull);
      expect(preview.text, contains('Media heavy deck'));
    });

    test('renamed office files route by magic bytes', () {
      final pptx = buildDocumentPreview('renamed.bin', _pptxFixture());
      expect(pptx.badge, 'PPTX');
      expect(pptx.notice, contains('Detected PPTX'));
      expect(pptx.text, contains('Slide one title'));

      final docx = buildDocumentPreview('renamed.dat', _docxFixture());
      expect(docx.badge, 'DOCX');
      expect(docx.notice, contains('Detected DOCX'));
      expect(docx.text, contains('Hello from DOCX preview'));

      final legacyPpt = buildDocumentPreview(
        'renamed.bin',
        legacyPptFixture(),
      );
      expect(legacyPpt.badge, 'PPT');
      expect(legacyPpt.notice, contains('Detected PPT'));
      expect(legacyPpt.text, contains('First slide café'));

      final mislabeled = buildDocumentPreview('slides.ppt', _pptxFixture());
      expect(mislabeled.badge, 'PPTX');
      expect(mislabeled.notice, contains('Detected PPTX'));
      expect(mislabeled.text, contains('Slide one title'));

      final rtf = buildDocumentPreview(
        'renamed.bin',
        Uint8List.fromList(utf8.encode(r'{\rtf1\ansi Renamed RTF text}')),
      );
      expect(rtf.badge, 'RTF');
      expect(rtf.notice, contains('Detected RTF'));
      expect(rtf.text, contains('Renamed RTF text'));
    });

    test('extended office extensions route to their extractors', () {
      final pptxNames = ['deck.pptm', 'slides.ppsx', 'template.potx'];
      for (final name in pptxNames) {
        final preview = buildDocumentPreview(name, _pptxFixture());
        expect(
          preview.badge,
          name.split('.').last.toUpperCase(),
          reason: name,
        );
        expect(preview.message, isNull, reason: name);
        expect(preview.text, contains('Slide one title'), reason: name);
      }
      for (final name in ['memo.docm', 'memo.dotx', 'memo.dotm']) {
        final preview = buildDocumentPreview(name, _docxFixture());
        expect(preview.badge, name.split('.').last.toUpperCase());
        expect(preview.text, contains('Hello from DOCX preview'));
      }
      for (final name in ['sheet.xlsm', 'sheet.xltx']) {
        final preview = buildDocumentPreview(name, _xlsxFixture());
        expect(preview.badge, name.split('.').last.toUpperCase());
        expect(preview.text, contains('Alpha\tInline'));
      }
      for (final name in ['old.pps', 'old.pot']) {
        final preview = buildDocumentPreview(name, legacyPptFixture());
        expect(preview.badge, name.split('.').last.toUpperCase());
        expect(preview.message, isNull);
        expect(preview.text, contains('First slide café'));
      }
      final odfCases = <(String, Uint8List, String)>[
        ('memo.ott', _odtFixture(), 'Heading ODT'),
        ('sheet.ots', _odsFixture(), '## Budget'),
        ('talk.otp', _odpFixture(), 'First deck slide'),
        ('drawing.odg', _odtFixture(), 'Heading ODT'),
      ];
      for (final (name, fixture, expected) in odfCases) {
        final preview = buildDocumentPreview(name, fixture);
        expect(preview.badge, name.split('.').last.toUpperCase());
        expect(preview.text, contains(expected), reason: name);
      }
      final xlsb = buildDocumentPreview(
        'data.xlsb',
        _zipBytes({
          'xl/workbook.bin': [0x01, 0x02, 0x03],
          'xl/worksheets/sheet1.bin': utf16leBytes('XLSB Cell'),
        }),
      );
      expect(xlsb.badge, 'XLSB');
      expect(xlsb.message, isNull);
      expect(xlsb.text, contains('XLSB Cell'));

      for (final extension in [
        '.pptm',
        '.ppsx',
        '.potx',
        '.pps',
        '.pot',
        '.docm',
        '.dotx',
        '.dotm',
        '.xlsm',
        '.xltx',
        '.xlsb',
        '.odg',
        '.ott',
        '.ots',
        '.otp',
        '.fodt',
        '.fods',
        '.fodp',
      ]) {
        expect(documentExtensions, contains(extension), reason: extension);
        expect(
          categoryForExtension(extension),
          FileCategory.documents,
          reason: extension,
        );
      }
    });
  });

  group('text, rich document and format edge cases', () {
    test('RTF handles ansicpg1252 escapes and skips field instructions', () {
      const rtf = r'''{\rtf1\ansi\ansicpg1252{\fonttbl{\f0 Arial;}}
\f0\fs24 {\field{\*\fldinst{HYPERLINK "https://example.com"}}
{\fldrslt Link label}}\par Caf\'e9 price 5\'80\par
{\*\shppict Hidden image text}\par End}''';
      final preview = buildDocumentPreview(
        'note.rtf',
        Uint8List.fromList(utf8.encode(rtf)),
      );
      expect(preview.message, isNull);
      final text = preview.text!;
      expect(text, contains('Link label'));
      expect(text, contains('Café price 5€'));
      expect(text, contains('End'));
      expect(text, isNot(contains('HYPERLINK')));
      expect(text, isNot(contains('Arial')));
      expect(text, isNot(contains('Hidden image text')));
    });

    test('EPUB decodes named entities and falls back when spine is missing',
        () {
      final preview = buildDocumentPreview(
        'entities.epub',
        _zip({
          'META-INF/container.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf"
 media-type="application/oebps-package+xml"/></rootfiles></container>''',
          'OEBPS/content.opf': '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
<manifest>
<item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
<item id="c2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
</manifest>
</package>''',
          'OEBPS/chapter1.xhtml': '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Hidden</title></head>
<body><h1>Chapter One &mdash; Start</h1>
<p>Copy &copy; 2026&hellip; end&nbsp;here.</p></body></html>''',
          'OEBPS/chapter2.xhtml': '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><body>
<p>Second &rsquo;quote&rsquo;.</p></body></html>''',
        }),
      );
      expect(preview.message, isNull);
      final text = preview.text!;
      expect(text, contains('Chapter One — Start'));
      expect(text, contains('Copy © 2026… end here.'));
      expect(text, contains('Second ’quote’.'));
      expect(text, isNot(contains('Hidden')));
      expect(
        text.indexOf('Chapter One'),
        lessThan(text.indexOf('Second')),
      );

      final loose = buildDocumentPreview(
        'loose.epub',
        _zip({
          'chapter1.xhtml': '<html><body><p>Loose one</p></body></html>',
          'chapter2.xhtml': '<html><body><p>Loose two</p></body></html>',
        }),
      );
      expect(loose.message, isNull);
      expect(loose.text, contains('Loose one'));
      expect(loose.text, contains('Loose two'));
    });

    test('UTF-16 and CP1252 text files decode correctly', () {
      final little = buildDocumentPreview(
        'unicode.txt',
        _utf16WithBom('Hello 世界 café'),
      );
      expect(little.message, isNull);
      expect(little.text, contains('Hello 世界 café'));

      final big = buildDocumentPreview(
        'unicode-be.txt',
        _utf16WithBom('Big endian café', littleEndian: false),
      );
      expect(big.text, contains('Big endian café'));

      final cp1252 = buildDocumentPreview(
        'legacy.txt',
        Uint8List.fromList([0x43, 0x61, 0x66, 0xE9, 0x20, 0x80]),
      );
      expect(cp1252.text, contains('Café €'));
    });

    test('extensionless files and dotfiles preview as text', () {
      for (final name in ['README', '.bashrc', '.gitconfig']) {
        expect(isTextPreviewName(name), isTrue, reason: name);
        final preview = buildDocumentPreview(
          name,
          Uint8List.fromList(utf8.encode('Plain text note')),
        );
        expect(preview.message, isNull, reason: name);
        expect(preview.text, contains('Plain text note'), reason: name);
      }
      final binary = buildDocumentPreview(
        'BLOB',
        Uint8List.fromList([0, 1, 2, 3, 0xFF]),
      );
      expect(binary.message, contains('Preview not available'));
    });

    test('DOCX resolves custom main part with headers, footers and footnotes',
        () {
      final preview = buildDocumentPreview(
        'custom.docx',
        _zip({
          '[Content_Types].xml':
              '<Types><Override PartName="/custom/document.xml" '
                  'ContentType="application/vnd.openxmlformats-officedocument.'
                  'wordprocessingml.document.main+xml"/></Types>',
          '_rels/.rels': '''<?xml version="1.0"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"
 Target="custom/document.xml"/></Relationships>''',
          'custom/document.xml': '''<?xml version="1.0"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body><w:p>
  <w:r><w:t>Hello </w:t></w:r>
  <w:r><w:t>custom DOCX</w:t></w:r>
</w:p></w:body></w:document>''',
          'custom/_rels/document.xml.rels': '''<?xml version="1.0"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header"
 Target="header1.xml"/>
<Relationship Id="rId2"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer"
 Target="footer1.xml"/>
<Relationship Id="rId3"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes"
 Target="footnotes.xml"/>
</Relationships>''',
          'custom/header1.xml': '''<?xml version="1.0"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>Header text</w:t></w:r></w:p></w:hdr>''',
          'custom/footer1.xml': '''<?xml version="1.0"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>Footer text</w:t></w:r></w:p></w:ftr>''',
          'custom/footnotes.xml': '''<?xml version="1.0"?>
<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:footnote w:id="1"><w:p><w:r><w:t>Footnote text</w:t></w:r></w:p>
</w:footnote></w:footnotes>''',
        }),
      );
      expect(preview.message, isNull);
      final text = preview.text!;
      expect(text, contains('Hello custom DOCX'));
      expect(text, isNot(contains('Hello \n')));
      expect(text, contains('Header text'));
      expect(text, contains('Footer text'));
      expect(text, contains('Footnote text'));
    });

    test('XLSX resolves workbook, sheets and shared strings via relationships',
        () {
      final preview = buildDocumentPreview(
        'custom.xlsx',
        _zip({
          '[Content_Types].xml':
              '<Types><Override PartName="/custom/workbook.xml" '
                  'ContentType="application/vnd.openxmlformats-officedocument.'
                  'spreadsheetml.sheet.main+xml"/></Types>',
          '_rels/.rels': '''<?xml version="1.0"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"
 Target="custom/workbook.xml"/></Relationships>''',
          'custom/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>''',
          'custom/_rels/workbook.xml.rels': '''<?xml version="1.0"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet"
 Target="sheets/main.xml"/>
<Relationship Id="rId2"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings"
 Target="strings/shared.xml"/>
</Relationships>''',
          'custom/strings/shared.xml': '''<?xml version="1.0"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<si><t>Custom Shared</t></si></sst>''',
          'custom/sheets/main.xml': '''<?xml version="1.0"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetData><row r="1"><c r="A1" t="s"><v>0</v></c></row></sheetData>
</worksheet>''',
        }),
      );
      expect(preview.message, isNull);
      expect(preview.text, contains('## Data'));
      expect(preview.text, contains('Custom Shared'));
    });

    test('flat ODF formats parse directly without a zip container', () {
      const fodt = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
<office:body><office:text><text:p>Flat ODF paragraph</text:p></office:text>
</office:body></office:document>''';
      final text = buildDocumentPreview(
        'flat.fodt',
        Uint8List.fromList(utf8.encode(fodt)),
      );
      expect(text.badge, 'FODT');
      expect(text.message, isNull);
      expect(text.text, contains('Flat ODF paragraph'));

      const fods = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
<office:body><office:spreadsheet>
<table:table table:name="FlatSheet"><table:table-row>
<table:table-cell><text:p>Flat Cell</text:p></table:table-cell>
</table:table-row></table:table>
</office:spreadsheet></office:body></office:document>''';
      final sheet = buildDocumentPreview(
        'flat.fods',
        Uint8List.fromList(utf8.encode(fods)),
      );
      expect(sheet.badge, 'FODS');
      expect(sheet.text, contains('## FlatSheet'));
      expect(sheet.text, contains('Flat Cell'));
    });

    test('PPTX relationship main part can point at a custom path', () {
      final preview = buildDocumentPreview(
        'custom-path.pptx',
        _zipBytes({
          '[Content_Types].xml': utf8.encode(
            '<Types><Override PartName="/custom/presentation.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.'
            'presentationml.presentation.main+xml"/></Types>',
          ),
          '_rels/.rels': utf8.encode('''<?xml version="1.0"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"
 Target="/custom/presentation.xml"/></Relationships>'''),
          'custom/presentation.xml': utf8.encode('''<?xml version="1.0"?>
<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<p:sldIdLst><p:sldId id="256" r:id="rId1"/></p:sldIdLst></p:presentation>'''),
          'custom/_rels/presentation.xml.rels':
              utf8.encode('''<?xml version="1.0"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1"
 Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide"
 Target="slides\\slide1.xml"/></Relationships>'''),
          'custom/slides/slide1.xml': _pptxSlide(
            '<a:p><a:r><a:t>Custom path slide</a:t></a:r></a:p>',
          ),
        }),
      );
      expect(preview.badge, 'PPTX');
      expect(preview.message, isNull);
      expect(preview.text, contains('Custom path slide'));
    });
  });

  group('viewer integration', () {
    testWidgets('opens a generated DOCX and shows readable text',
        (tester) async {
      _useView(tester);
      final service = _service(_docxFixture());
      await tester.pumpWidget(
        _app(
          const ViewerScreen(nodeId: 'node-1', name: 'report.docx'),
          service,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('document-preview')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('document-preview-badge')), findsOneWidget);
      expect(find.textContaining('Hello from DOCX preview'), findsOneWidget);
      expect(find.text('No preview for this file type yet'), findsNothing);
      expect(find.byTooltip('Delete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown binary shows fallback inside the viewer',
        (tester) async {
      _useView(tester);
      final service = _service(Uint8List.fromList([0, 1, 2, 255, 65]));
      await tester.pumpWidget(
        _app(
          const ViewerScreen(nodeId: 'node-1', name: 'blob.bin'),
          service,
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.text('Preview not available for this format'), findsOneWidget);
      expect(find.textContaining('00 01 02 ff 41'), findsOneWidget);
      expect(find.text('No preview for this file type yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SVG opens as a vector widget in the viewer', (tester) async {
      _useView(tester);
      final service = _service(Uint8List.fromList(utf8.encode(_svgSource)));
      await tester.pumpWidget(
        _app(
          const ViewerScreen(nodeId: 'node-1', name: 'icon.svg'),
          service,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SvgPicture && widget.semanticsLabel == 'icon.svg',
        ),
        findsOneWidget,
      );
      expect(find.text('No preview for this file type yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('security and bounds hardening', () {
    test('spoofed uncompressed size header still rejects oversized zip entry',
        () {
      // Build a real deflate-compressed zip entry exceeding maxArchiveEntryBytes.
      final payload = Uint8List(maxArchiveEntryBytes + 4096);
      final rawZip = Uint8List.fromList(
        _zipBytes({'word/document.xml': payload}),
      );
      // Spoof uncompressed size to 100 bytes in both local header and central dir.
      final view = ByteData.sublistView(rawZip);
      for (var i = 0; i + 30 <= rawZip.length; i++) {
        final sig = view.getUint32(i, Endian.little);
        if (sig == 0x04034B50) {
          view.setUint32(i + 22, 100, Endian.little);
        } else if (sig == 0x02014B50 && i + 46 <= rawZip.length) {
          view.setUint32(i + 24, 100, Endian.little);
        }
      }
      final preview = buildDocumentPreview('spoofed.docx', rawZip);
      expect(preview.message, isNotNull);
      expect(preview.text, isNull);
    });

    test('malformed HTML fallback strips repeated script/style tags linearly',
        () {
      final repeated = '<script foo="bar">alert(1)' * 400;
      final chapter = '<html><body>$repeated<p>Surviving &amp; clean</p>'
          '<style>body{color:red}</style><p>End</p></body></html>';
      final watch = Stopwatch()..start();
      final preview = buildDocumentPreview(
        'huge.epub',
        _epubFixture(chapter1: chapter, chapter2: '<p>Start</p>'),
      );
      watch.stop();
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(preview.text, contains('Start'));
      expect(preview.text, isNot(contains('alert(1)')));
      expect(preview.text, isNot(contains('color:red')));
    });

    test('malformed HTML fallback preserves text after closed skip tags', () {
      const chapter =
          '<html><body><script type="text/javascript">bad()</script>'
          '<style>.x{}</style><head><title>Skip</title></head>'
          '<p>Readable &amp; safe</p><br><p>Next line</p></body></html>';
      final preview = buildDocumentPreview(
        'clean.epub',
        _epubFixture(chapter1: chapter, chapter2: '<p>Intro</p>'),
      );
      expect(preview.text, contains('Intro'));
      expect(preview.text, contains('Readable & safe'));
      expect(preview.text, contains('Next line'));
      expect(preview.text, isNot(contains('bad()')));
      expect(preview.text, isNot(contains('.x{}')));
      expect(preview.text, isNot(contains('Skip')));
    });
  });
}
