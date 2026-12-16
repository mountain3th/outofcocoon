String _normalizeForMatch(String value) {
  return value
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'[….]+$'), '')
      .trim();
}

/// True when a title is just the beginning (or a copy) of the body, which
/// happens for social posts that have no separate headline.
bool isDuplicateTitleAndBody(String title, String body) {
  final t = _normalizeForMatch(title);
  final b = _normalizeForMatch(body);
  if (t.isEmpty || b.isEmpty) return false;
  if (t == b) return true;
  final shorter = t.length <= b.length ? t : b;
  final longer = t.length <= b.length ? b : t;
  if (shorter.length >= 12 && longer.startsWith(shorter)) return true;
  if (shorter.length >= 12 && longer.contains(shorter)) return true;
  return false;
}

const Set<String> _contentArtifacts = {'收起', '查看大图', '向左旋转', '向右旋转', '实况'};

/// Removes image-viewer / live-photo UI labels that Bilibili embeds in its
/// opus HTML, without touching normal prose.
String cleanContentText(String text) {
  if (text.isEmpty) return text;
  final kept = <String>[];
  for (final match in RegExp(r'\S+|\s+').allMatches(text)) {
    final token = match.group(0)!;
    if (token.trim().isNotEmpty && _contentArtifacts.contains(token)) continue;
    kept.add(token);
  }
  final out = kept.join().replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
  return out;
}
