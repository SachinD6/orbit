import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../main.dart';
import '../settings/backup_rules.dart';
import '../ui/liquid_glass.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import 'document_preview.dart';

const String documentFontScaleSettingKey = 'document_font_scale_v1';
const double _minDocumentFontScale = 0.7;
const double _maxDocumentFontScale = 2.0;

typedef _TextMatch = ({int start, int end});

/// Readable document body with font sizing, in-document find and persisted
/// reader preferences. Keeps the existing document preview keys.
class DocumentPreviewView extends ConsumerStatefulWidget {
  const DocumentPreviewView({super.key, required this.preview});

  final DocumentPreview preview;

  @override
  ConsumerState<DocumentPreviewView> createState() =>
      _DocumentPreviewViewState();
}

class _DocumentPreviewViewState extends ConsumerState<DocumentPreviewView> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _findController = TextEditingController();
  double _fontScale = 1;
  bool _findOpen = false;
  String _query = '';
  List<_TextMatch> _matches = const [];
  int _matchIndex = 0;

  String get _text => widget.preview.text ?? '';

  @override
  void initState() {
    super.initState();
    _loadFontScale();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _findController.dispose();
    super.dispose();
  }

  Future<void> _loadFontScale() async {
    try {
      final db = ref.read(databaseProvider);
      final raw = await readSetting(db, documentFontScaleSettingKey);
      final parsed = double.tryParse(raw ?? '');
      if (parsed == null || !mounted) return;
      setState(() {
        _fontScale = parsed
            .clamp(_minDocumentFontScale, _maxDocumentFontScale)
            .toDouble();
      });
    } on Object {
      // No database scope or stored preference: keep the default size.
    }
  }

  Future<void> _saveFontScale(double scale) async {
    try {
      final db = ref.read(databaseProvider);
      await writeSetting(db, documentFontScaleSettingKey, '$scale');
    } on Object {
      // Best effort; reading still works without a saved preference.
    }
  }

  void _setFontScale(double scale) {
    final rounded = (scale * 10).round() / 10;
    final next =
        rounded.clamp(_minDocumentFontScale, _maxDocumentFontScale).toDouble();
    if (next == _fontScale) return;
    setState(() => _fontScale = next);
    unawaited(_saveFontScale(next));
  }

  void _toggleFind() {
    if (_findOpen) {
      _closeFind();
      return;
    }
    setState(() => _findOpen = true);
  }

  void _closeFind() {
    _findController.clear();
    setState(() {
      _findOpen = false;
      _query = '';
      _matches = const [];
      _matchIndex = 0;
    });
  }

  void _onQueryChanged(String query) {
    final matches = _findMatches(_text, query);
    setState(() {
      _query = query;
      _matches = matches;
      _matchIndex = 0;
    });
    _scrollToCurrentMatch();
  }

  List<_TextMatch> _findMatches(String text, String query) {
    if (query.isEmpty || text.isEmpty) return const [];
    try {
      final pattern = RegExp(RegExp.escape(query), caseSensitive: false);
      return [
        for (final match in pattern.allMatches(text))
          (start: match.start, end: match.end),
      ];
    } on Object {
      return const [];
    }
  }

  void _stepMatch(int delta) {
    if (_matches.isEmpty) return;
    final next = (_matchIndex + delta + _matches.length) % _matches.length;
    setState(() => _matchIndex = next);
    _scrollToCurrentMatch();
  }

  void _scrollToCurrentMatch() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _matches.isEmpty || !_scrollController.hasClients) return;
      final text = _text;
      if (text.isEmpty) return;
      final match = _matches[_matchIndex.clamp(0, _matches.length - 1)];
      final max = _scrollController.position.maxScrollExtent;
      if (max <= 0) return;
      final target = (match.start / text.length * max).clamp(0.0, max);
      final fade = orbitFade(context);
      if (fade == Duration.zero) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: fade,
          curve: Curves.easeOut,
        );
      }
    });
  }

  List<InlineSpan>? _highlightSpans(String text) {
    if (_query.isEmpty || _matches.isEmpty) return null;
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (var index = 0; index < _matches.length; index++) {
      final match = _matches[index];
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final current = index == _matchIndex;
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: TextStyle(
            backgroundColor: current
                ? const Color(0xFFFFB300).withOpacity(0.62)
                : const Color(0xFFFFF176).withOpacity(0.55),
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = widget.preview;
    final text = preview.text;
    final hasText = text != null && text.isNotEmpty;
    final baseStyle = preview.monospace
        ? theme.textTheme.bodyMedium?.copyWith(
            fontFamily: 'monospace',
            fontSize: 13,
            height: 1.5,
          )
        : theme.textTheme.bodyLarge?.copyWith(
            fontSize: 15,
            height: 1.65,
          );
    final fontSize = (baseStyle?.fontSize ?? 14) * _fontScale;
    final textStyle = baseStyle?.copyWith(fontSize: fontSize) ??
        TextStyle(fontSize: fontSize);
    return Stack(
      fit: StackFit.expand,
      children: [
        SingleChildScrollView(
          key: const ValueKey('document-preview'),
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.six,
            108,
            OrbitSpacing.six,
            160,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    key: const ValueKey('document-preview-badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: OrbitColors.accentSoft,
                      borderRadius: BorderRadius.circular(OrbitRadii.full),
                    ),
                    child: Text(
                      preview.badge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: OrbitColors.accent,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  if (preview.message != null) ...[
                    const SizedBox(height: OrbitSpacing.four),
                    _messageRow(theme, preview),
                  ],
                  if (preview.notice != null) ...[
                    const SizedBox(height: OrbitSpacing.three),
                    Container(
                      key: const ValueKey('document-preview-notice'),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: OrbitSpacing.three,
                        vertical: OrbitSpacing.two,
                      ),
                      decoration: BoxDecoration(
                        color: OrbitColors.surface,
                        borderRadius: BorderRadius.circular(OrbitRadii.small),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OrbitIcon(
                            OrbitGlyph.info,
                            size: 16,
                            color: OrbitColors.textSecondary,
                          ),
                          const SizedBox(width: OrbitSpacing.two),
                          Expanded(
                            child: Text(
                              preview.notice!,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (hasText) ...[
                    if (preview.message != null || preview.notice != null)
                      const SizedBox(height: OrbitSpacing.four),
                    _textBody(text, textStyle),
                  ],
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: OrbitSpacing.three,
          right: OrbitSpacing.three,
          bottom: OrbitSpacing.three,
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_findOpen) ...[
                      _findPanel(context, theme),
                      const SizedBox(height: OrbitSpacing.two),
                    ],
                    Align(
                      alignment: Alignment.center,
                      child: _toolbar(theme),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _messageRow(ThemeData theme, DocumentPreview preview) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OrbitIcon(
          OrbitGlyph.document,
          size: 22,
          color: OrbitColors.textSecondary,
        ),
        const SizedBox(width: OrbitSpacing.two),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(preview.message!, style: theme.textTheme.titleMedium),
              if (preview.detail != null) ...[
                const SizedBox(height: OrbitSpacing.one),
                Text(preview.detail!, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _textBody(String text, TextStyle textStyle) {
    final spans = _highlightSpans(text);
    if (spans == null) return SelectableText(text, style: textStyle);
    return SelectableText.rich(
      TextSpan(children: spans),
      style: textStyle,
    );
  }

  Widget _toolbar(ThemeData theme) {
    final l10n = context.l10n;
    final color = OrbitColors.textPrimary;
    return GlassSurface(
      key: const ValueKey('document-reader-toolbar'),
      borderRadius: BorderRadius.circular(OrbitRadii.full),
      blur: 14,
      border: Border.all(color: OrbitColors.hairline),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('document-font-dec'),
            tooltip: l10n.documentDecreaseTextSize,
            onPressed: () => _setFontScale(_fontScale - 0.1),
            icon: OrbitIcon(OrbitGlyph.textDecrease, color: color),
          ),
          IconButton(
            key: const ValueKey('document-font-inc'),
            tooltip: l10n.documentIncreaseTextSize,
            onPressed: () => _setFontScale(_fontScale + 0.1),
            icon: OrbitIcon(OrbitGlyph.textIncrease, color: color),
          ),
          IconButton(
            key: const ValueKey('document-font-reset'),
            tooltip: l10n.documentResetTextSize,
            onPressed: () => _setFontScale(1),
            icon: OrbitIcon(OrbitGlyph.textSize, color: color),
          ),
          IconButton(
            key: const ValueKey('document-find'),
            tooltip: l10n.documentFindInDocument,
            onPressed: _toggleFind,
            icon: OrbitIcon(OrbitGlyph.search, color: color),
          ),
        ],
      ),
    );
  }

  Widget _findPanel(BuildContext context, ThemeData theme) {
    final l10n = context.l10n;
    final total = _matches.length;
    final current = total == 0 ? 0 : _matchIndex + 1;
    final noMatches = _query.isNotEmpty && total == 0;
    return GlassSurface(
      key: const ValueKey('document-find-panel'),
      borderRadius: BorderRadius.circular(OrbitRadii.large),
      blur: 14,
      border: Border.all(color: OrbitColors.hairline),
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.three,
        OrbitSpacing.one,
        OrbitSpacing.two,
        OrbitSpacing.one,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('document-find-field'),
                  controller: _findController,
                  autofocus: true,
                  onChanged: _onQueryChanged,
                  textInputAction: TextInputAction.search,
                  style: theme.textTheme.bodyMedium,
                  decoration: InputDecoration(
                    hintText: l10n.documentFindInDocument,
                    isDense: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('document-find-close'),
                tooltip: l10n.documentCloseFind,
                onPressed: _closeFind,
                icon: OrbitIcon(
                  OrbitGlyph.close,
                  color: OrbitColors.textPrimary,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: OrbitSpacing.two,
                  runSpacing: OrbitSpacing.one,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l10n.viewerPageIndicator(current, total),
                      key: const ValueKey('document-find-count'),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (noMatches)
                      Text(
                        l10n.viewerNoMatches,
                        key: const ValueKey('document-find-empty'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: OrbitColors.danger,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('document-find-prev'),
                tooltip: l10n.findPreviousMatch,
                onPressed: total == 0 ? null : () => _stepMatch(-1),
                icon: const OrbitIcon(OrbitGlyph.chevronUp),
              ),
              IconButton(
                key: const ValueKey('document-find-next'),
                tooltip: l10n.findNextMatch,
                onPressed: total == 0 ? null : () => _stepMatch(1),
                icon: const OrbitIcon(OrbitGlyph.chevronDown),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
