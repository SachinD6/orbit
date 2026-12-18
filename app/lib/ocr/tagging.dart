const int maxTagLength = 32;
const int maxTagsPerNode = 32;
const int maxAutoTags = 8;

const Set<String> _stopwords = {
  'about',
  'above',
  'after',
  'again',
  'against',
  'also',
  'although',
  'always',
  'among',
  'another',
  'around',
  'because',
  'been',
  'before',
  'being',
  'below',
  'between',
  'both',
  'cannot',
  'could',
  'doing',
  'done',
  'down',
  'during',
  'each',
  'even',
  'every',
  'from',
  'further',
  'have',
  'having',
  'here',
  'hers',
  'herself',
  'himself',
  'into',
  'itself',
  'just',
  'more',
  'most',
  'much',
  'must',
  'myself',
  'never',
  'next',
  'none',
  'nothing',
  'often',
  'once',
  'only',
  'other',
  'otherwise',
  'ought',
  'ours',
  'ourselves',
  'over',
  'same',
  'shall',
  'should',
  'since',
  'some',
  'still',
  'such',
  'than',
  'that',
  'their',
  'theirs',
  'them',
  'themselves',
  'then',
  'there',
  'therefore',
  'these',
  'they',
  'thing',
  'things',
  'this',
  'those',
  'though',
  'through',
  'thus',
  'together',
  'under',
  'until',
  'upon',
  'very',
  'want',
  'were',
  'what',
  'when',
  'where',
  'whether',
  'which',
  'while',
  'whom',
  'whose',
  'will',
  'with',
  'within',
  'without',
  'would',
  'your',
  'yours',
  'yourself',
  'yourselves',
};

final RegExp _tokenPattern = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final RegExp _whitespace = RegExp(r'\s+');
final RegExp _digitsOnly = RegExp(r'^[0-9]+$');

const int _maxTokens = 4000;
const int _maxCandidates = 400;

/// Truncates [value] to at most [maxChars] UTF-16 code units without
/// splitting a surrogate pair.
String truncateText(String value, int maxChars) {
  if (maxChars <= 0) return '';
  if (value.length <= maxChars) return value;
  var end = maxChars;
  final last = value.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--;
  return value.substring(0, end);
}

/// Trims, lowercases, collapses whitespace, and caps length. Returns an empty
/// string for a blank input.
String normalizeTag(String raw) {
  final collapsed = raw.trim().toLowerCase().replaceAll(_whitespace, ' ');
  if (collapsed.isEmpty) return '';
  return truncateText(collapsed, maxTagLength).trimRight();
}

/// Normalized, deduplicated tags in first-seen order, bounded to [max].
List<String> normalizeTags(
  Iterable<String> raw, {
  int max = maxTagsPerNode,
}) {
  if (max <= 0) return const <String>[];
  final cap = max > maxTagsPerNode ? maxTagsPerNode : max;
  final seen = <String>{};
  final tags = <String>[];
  for (final item in raw) {
    final tag = normalizeTag(item);
    if (tag.isEmpty || !seen.add(tag)) continue;
    tags.add(tag);
    if (tags.length >= cap) break;
  }
  return tags;
}

/// Deterministic keyword suggestions from OCR text: words of at least four
/// characters, excluding stopwords and numbers, ranked by frequency then first
/// appearance. No randomness and no network.
List<String> extractAutoTags(String text, {int max = maxAutoTags}) {
  if (max <= 0) return const <String>[];
  final cap = max > maxTagsPerNode ? maxTagsPerNode : max;
  final counts = <String, int>{};
  final firstSeen = <String, int>{};
  var tokens = 0;
  for (final match in _tokenPattern.allMatches(text)) {
    if (tokens >= _maxTokens) break;
    final word = match.group(0)!.toLowerCase();
    if (word.length < 4 || word.length > maxTagLength) continue;
    if (_digitsOnly.hasMatch(word) || _stopwords.contains(word)) continue;
    if (!counts.containsKey(word) && counts.length >= _maxCandidates) break;
    counts[word] = (counts[word] ?? 0) + 1;
    firstSeen.putIfAbsent(word, () => tokens);
    tokens++;
  }
  final ranked = counts.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      if (byCount != 0) return byCount;
      final byFirst = firstSeen[a]!.compareTo(firstSeen[b]!);
      if (byFirst != 0) return byFirst;
      return a.compareTo(b);
    });
  return normalizeTags(ranked.take(cap), max: cap);
}
