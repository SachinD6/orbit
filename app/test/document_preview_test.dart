import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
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
        expect(preview.text, contains('\uFFFD'), reason: name);
      }
    });

    test('oversized text file gets a clear message instead of blank preview',
        () {
      final preview = buildDocumentPreview(
        'huge.log',
        Uint8List(maxTextPreviewBytes),
      );
      expect(preview.message, 'File is too large to preview as text');
      expect(preview.detail, contains('Limit'));
      expect(preview.text, isNull);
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

      expect(find.byType(SvgPicture), findsOneWidget);
      expect(find.text('No preview for this file type yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
