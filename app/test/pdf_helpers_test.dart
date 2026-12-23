import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/viewer/pdf_helpers.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  test('page setting key and parsing', () {
    expect(pdfPageSettingKey('abc'), 'pdf_page_v1:abc');
    expect(parseRememberedPdfPage('4'), 4);
    expect(parseRememberedPdfPage(' 12 '), 12);
    expect(parseRememberedPdfPage('0'), isNull);
    expect(parseRememberedPdfPage('-2'), isNull);
    expect(parseRememberedPdfPage('abc'), isNull);
    expect(parseRememberedPdfPage(null), isNull);
  });

  test('clampPdfPage and parsePdfPageInput', () {
    expect(clampPdfPage(0, 5), 1);
    expect(clampPdfPage(-3, 5), 1);
    expect(clampPdfPage(3, 5), 3);
    expect(clampPdfPage(9, 5), 5);
    expect(clampPdfPage(2, 0), 1);

    expect(parsePdfPageInput('1', 5), 1);
    expect(parsePdfPageInput(' 5 ', 5), 5);
    expect(parsePdfPageInput('0', 5), isNull);
    expect(parsePdfPageInput('6', 5), isNull);
    expect(parsePdfPageInput('x', 5), isNull);
    expect(parsePdfPageInput('2', 0), isNull);
  });

  test('flattenPdfOutline keeps tree order and depth', () {
    const outline = [
      PdfOutlineNode(
        title: 'A',
        dest: null,
        children: [
          PdfOutlineNode(
            title: 'A1',
            dest: null,
            children: [
              PdfOutlineNode(title: 'A1a', dest: null, children: []),
            ],
          ),
          PdfOutlineNode(title: 'A2', dest: null, children: []),
        ],
      ),
      PdfOutlineNode(title: 'B', dest: null, children: []),
    ];

    final flat = flattenPdfOutline(outline);
    expect(
        flat.map((entry) => entry.node.title), ['A', 'A1', 'A1a', 'A2', 'B']);
    expect(flat.map((entry) => entry.depth), [0, 1, 2, 1, 0]);
  });

  test('flattenPdfOutline stops at maxDepth', () {
    const deep = PdfOutlineNode(
      title: 'root',
      dest: null,
      children: [
        PdfOutlineNode(
          title: 'child',
          dest: null,
          children: [
            PdfOutlineNode(title: 'grandchild', dest: null, children: []),
          ],
        ),
      ],
    );

    final flat = flattenPdfOutline(const [deep], maxDepth: 1);
    expect(flat.map((entry) => entry.node.title), ['root', 'child']);
  });

  test('PDF link allowlist permits web and mailto only', () {
    expect(isAllowedPdfLinkUri(Uri.parse('https://example.com/a')), isTrue);
    expect(isAllowedPdfLinkUri(Uri.parse('http://example.com')), isTrue);
    expect(isAllowedPdfLinkUri(Uri.parse('mailto:user@example.com')), isTrue);
    expect(
      isAllowedPdfLinkUri(Uri.parse('https://user:pass@example.com/a')),
      isFalse,
    );
    expect(isAllowedPdfLinkUri(Uri.parse('http://user@example.com')), isFalse);
    expect(isAllowedPdfLinkUri(Uri.parse('https://')), isFalse);
    expect(isAllowedPdfLinkUri(Uri.parse('http:///path')), isFalse);
    expect(isAllowedPdfLinkUri(Uri.parse('mailto:')), isFalse);
    expect(isAllowedPdfLinkUri(Uri.parse('javascript:alert(1)')), isFalse);
    expect(isAllowedPdfLinkUri(Uri.parse('file:///etc/passwd')), isFalse);
    expect(isAllowedPdfLinkUri(Uri.parse('tel:+123')), isFalse);
  });

  test('disallowed link never reaches the platform launcher', () async {
    expect(
      await openPdfLinkExternally(Uri.parse('javascript:alert(1)')),
      isFalse,
    );
    expect(await openPdfLinkExternally(Uri.parse('file:///tmp/x')), isFalse);
  });
}
