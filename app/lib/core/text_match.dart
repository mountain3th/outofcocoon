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
