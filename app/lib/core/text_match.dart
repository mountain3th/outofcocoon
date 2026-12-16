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
  var out = kept.join();
  out = out.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = out.split('\n').map((line) {
    return line.replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
  }).toList();
  final cleaned = <String>[];
  var blank = 0;
  for (final line in lines) {
    if (line.isEmpty) {
      blank++;
      if (blank <= 1 && cleaned.isNotEmpty) cleaned.add('');
    } else {
      blank = 0;
      cleaned.add(line);
    }
  }
  return cleaned.join('\n').trim();
}

/// Preserves existing line breaks; for legacy single-line long content inserts
/// readable paragraph breaks at sentence boundaries.
String formatDetailBody(String text) {
  final cleaned = cleanContentText(text);
  if (cleaned.isEmpty) return '';
  if (cleaned.contains('\n') || cleaned.length <= 60) return cleaned;
  final sentences = RegExp(r'[^。！？!?]+[。！？!?]+[”’"）)]*|[^。！？!?]+$')
      .allMatches(cleaned)
      .map((m) => m.group(0)!.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  if (sentences.length <= 1) return cleaned;
  final paragraphs = <String>[];
  var current = '';
  for (final sentence in sentences) {
    if (current.isNotEmpty && current.length + sentence.length > 60) {
      paragraphs.add(current);
      current = sentence;
    } else {
      current += sentence;
    }
  }
  if (current.isNotEmpty) paragraphs.add(current);
  return paragraphs.join('\n\n');
}
