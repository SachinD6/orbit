import 'package:pdfrx/pdfrx.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher/url_launcher.dart';

const String pdfPageSettingPrefix = 'pdf_page_v1:';

String pdfPageSettingKey(String nodeId) => '$pdfPageSettingPrefix$nodeId';

int? parseRememberedPdfPage(String? raw) {
  if (raw == null) return null;
  final value = int.tryParse(raw.trim());
  if (value == null || value < 1) return null;
  return value;
}

int clampPdfPage(int page, int pageCount) {
  if (pageCount < 1 || page < 1) return 1;
  if (page > pageCount) return pageCount;
  return page;
}

int? parsePdfPageInput(String raw, int pageCount) {
  final value = int.tryParse(raw.trim());
  if (value == null || pageCount < 1) return null;
  if (value < 1 || value > pageCount) return null;
  return value;
}

class PdfOutlineEntry {
  const PdfOutlineEntry(this.node, this.depth);

  final PdfOutlineNode node;
  final int depth;
}

List<PdfOutlineEntry> flattenPdfOutline(
  List<PdfOutlineNode> roots, {
  int maxDepth = 32,
}) {
  final entries = <PdfOutlineEntry>[];
  final stack = <({PdfOutlineNode node, int depth})>[];
  for (var i = roots.length - 1; i >= 0; i--) {
    stack.add((node: roots[i], depth: 0));
  }
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    entries.add(PdfOutlineEntry(current.node, current.depth));
    if (current.depth >= maxDepth) continue;
    final children = current.node.children;
    for (var i = children.length - 1; i >= 0; i--) {
      stack.add((node: children[i], depth: current.depth + 1));
    }
  }
  return entries;
}

bool isAllowedPdfLinkUri(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'http' || scheme == 'https') {
    return uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }
  if (scheme == 'mailto') return uri.path.isNotEmpty;
  return false;
}

Future<bool> openPdfLinkExternally(Uri uri) async {
  if (!isAllowedPdfLinkUri(uri)) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Object {
    return false;
  }
}
