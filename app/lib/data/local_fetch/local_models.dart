// Shared models and small HTML helpers for the local RSSHub spike.

class FeedItem {
  FeedItem({
    this.title = '',
    this.link = '',
    this.author = '',
    this.content = '',
    this.guid = '',
    this.publishedAt,
  });

  final String title;
  final String link;
  final String author;
  final String content;
  final String guid;
  final DateTime? publishedAt;

  Map<String, dynamic> toJson() => {
    'title': title,
    'link': link,
    'author': author,
    'content': content,
    'guid': guid,
    'publishedAt': publishedAt?.toUtc().toIso8601String(),
  };
}

class FetchResult {
  FetchResult({
    required this.route,
    required this.source,
    required this.ok,
    required this.items,
    this.feedTitle = '',
    this.feedLink = '',
    this.feedDescription = '',
    this.httpStatus,
    this.error,
    this.meta = const {},
  });

  final String route;
  final String source; // 'direct' or 'rsshub'
  final bool ok;
  final List<FeedItem> items;
  final String feedTitle;
  final String feedLink;
  final String feedDescription;
  final int? httpStatus;
  final String? error;
  final Map<String, dynamic> meta;

  Map<String, dynamic> toJson() => {
    'route': route,
    'source': source,
    'ok': ok,
    'feedTitle': feedTitle,
    'feedLink': feedLink,
    'feedDescription': feedDescription,
    'httpStatus': httpStatus,
    'error': error,
    'meta': meta,
    'items': items.map((e) => e.toJson()).toList(),
  };
}

const Map<String, String> _namedEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'hellip': '…',
  'mdash': '—',
  'ndash': '–',
  'ldquo': '“',
  'rdquo': '”',
  'lsquo': '‘',
  'rsquo': '’',
  'middot': '·',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'times': '×',
  'divide': '÷',
};

String decodeHtmlEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(
    RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z][a-zA-Z0-9]+);'),
    (m) {
      final body = m.group(1)!;
      if (body.startsWith('#x') || body.startsWith('#X')) {
        final code = int.tryParse(body.substring(2), radix: 16);
        if (code != null && code > 0 && code <= 0x10FFFF) {
          return String.fromCharCode(code);
        }
      } else if (body.startsWith('#')) {
        final code = int.tryParse(body.substring(1));
        if (code != null && code > 0 && code <= 0x10FFFF) {
          return String.fromCharCode(code);
        }
      } else {
        final named = _namedEntities[body.toLowerCase()];
        if (named != null) return named;
      }
      return m.group(0)!;
    },
  );
}

String stripHtml(String html) {
  var text = html
      .replaceAll(
        RegExp(
          r'<(script|style)\b[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      .replaceAll(
        RegExp(r'</(p|div|li|h[1-6]|tr|blockquote)>', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<[^>]+>', dotAll: true), ' ');
  text = decodeHtmlEntities(text);
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String normalizeWhitespace(String input) =>
    input.replaceAll(RegExp(r'\s+'), ' ').trim();

String snippet(String input, [int max = 240]) {
  final s = normalizeWhitespace(input);
  return s.length <= max ? s : '${s.substring(0, max)}…';
}

/// Converts HTML into readable plain text while keeping paragraph/line breaks
/// from block tags and <br>. Entity decoding is handled here too.
String htmlToPlainText(String html) {
  if (html.isEmpty) return '';
  var text = html
      .replaceAll(
        RegExp(
          r'<(script|style)\b[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(
          r'</(p|div|li|h[1-6]|tr|blockquote|section|article)>',
          caseSensitive: false,
        ),
        '\n\n',
      )
      .replaceAll(RegExp(r'<[^>]+>', dotAll: true), ' ');
  text = decodeHtmlEntities(text);
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = text.split('\n').map((line) {
    return line.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  }).toList();
  final out = <String>[];
  var blank = 0;
  for (final line in lines) {
    if (line.isEmpty) {
      blank++;
      if (blank <= 1 && out.isNotEmpty) out.add('');
    } else {
      blank = 0;
      out.add(line);
    }
  }
  return out.join('\n').trim();
}
