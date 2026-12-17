import 'text_match.dart';

class HtmlContentBlock {
  const HtmlContentBlock.text(this.text) : imageUrl = null;
  const HtmlContentBlock.image(this.imageUrl) : text = null;

  final String? text;
  final String? imageUrl;

  bool get isImage => imageUrl != null;
}

class ParsedHtmlContent {
  const ParsedHtmlContent({required this.blocks});

  final List<HtmlContentBlock> blocks;

  List<String> get images => [
    for (final block in blocks)
      if (block.imageUrl != null) block.imageUrl!,
  ];

  String get plainText => [
    for (final block in blocks)
      if (block.text != null && block.text!.trim().isNotEmpty)
        block.text!.trim(),
  ].join('\n\n');

  bool get isEmpty => blocks.isEmpty;
}

String _decodeEntities(String input) {
  if (!input.contains('&')) return input;
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'mdash': '—',
    'ndash': '–',
    'hellip': '…',
    'ldquo': '“',
    'rdquo': '”',
    'lsquo': '‘',
    'rsquo': '’',
    'middot': '·',
    'bull': '•',
    'times': '×',
    'copy': '©',
    'reg': '®',
    'ensp': ' ',
    'emsp': ' ',
    'thinsp': ' ',
  };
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
        final replacement = named[body.toLowerCase()];
        if (replacement != null) return replacement;
      }
      return m.group(0)!;
    },
  );
}

String? _imageSrcFromTag(String tag) {
  final attrRe = RegExp(
    r'''(?:^|\s)(data-src|data-original|data-lazy-src|src)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
    dotAll: true,
  );
  final attrs = <String, String>{};
  for (final match in attrRe.allMatches(tag)) {
    final key = match.group(1)!.toLowerCase();
    final value = (match.group(2) ?? match.group(3) ?? match.group(4) ?? '')
        .trim();
    if (value.isNotEmpty && !attrs.containsKey(key)) attrs[key] = value;
  }
  for (final key in ['data-src', 'data-original', 'data-lazy-src', 'src']) {
    final value = attrs[key];
    if (value == null || value.isEmpty) continue;
    if (value.startsWith('data:') || value.startsWith('javascript:')) continue;
    if (value.startsWith('about:')) continue;
    return value;
  }
  return null;
}

String? _normalizeImageUrl(String raw, String? baseUrl) {
  var url = raw.trim();
  if (url.isEmpty) return null;
  if (url.startsWith('//')) {
    url = 'https:$url';
  } else if (!url.contains('://')) {
    final base = baseUrl == null ? null : Uri.tryParse(baseUrl);
    if (base == null) return null;
    final resolved = base.resolve(url).toString();
    url = resolved;
  }
  if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
  return url;
}

/// Converts HTML (or mixed plain text + image tags) into ordered text/image
/// blocks. Scripts, styles, comments and formatting tags are stripped, while
/// paragraph/line breaks and inline images are preserved.
ParsedHtmlContent parseHtmlContent(String raw, {String? baseUrl}) {
  if (raw.trim().isEmpty) {
    return const ParsedHtmlContent(blocks: []);
  }
  var text = raw;
  // Drop comments and non-content elements with their bodies.
  text = text.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ');
  for (final tag in [
    'script',
    'style',
    'noscript',
    'template',
    'svg',
    'head',
  ]) {
    text = text.replaceAll(
      RegExp('<$tag\\b[^>]*>.*?</$tag>', caseSensitive: false, dotAll: true),
      ' ',
    );
  }
  // Extract images in document order and replace with unique markers.
  final markers = <String>[];
  final markerValues = <String>[];
  text = text.replaceAllMapped(
    RegExp(r'<img\b[^>]*>', caseSensitive: false, dotAll: true),
    (match) {
      final src = _imageSrcFromTag(match.group(0)!);
      final url = src == null ? null : _normalizeImageUrl(src, baseUrl);
      if (url == null) return ' ';
      final marker = '\u0000IMG${markers.length}\u0000';
      markers.add(marker);
      markerValues.add(url);
      return '\n$marker\n';
    },
  );
  // Preserve line breaks and list markers.
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '\n• ');
  text = text.replaceAll(
    RegExp(
      r'</?(?:p|div|li|h[1-6]|blockquote|section|article|tr|table|ul|ol|pre|figure|figcaption|header|footer)\b[^>]*>',
      caseSensitive: false,
    ),
    '\n\n',
  );
  text = text.replaceAll(RegExp(r'<[^>]+>', dotAll: true), ' ');
  text = _decodeEntities(text)
      .replaceAll('\u00a0', ' ')
      .replaceAll('\u200b', '')
      .replaceAll('\ufeff', '');

  final blocks = <HtmlContentBlock>[];
  final markerRe = RegExp('\u0000IMG(\\d+)\u0000');
  // Some feeds double-encode entities (e.g. &lt;p&gt;). Decode once more
  // and run the same extraction when it looks like escaped markup.
  if (!markerRe.hasMatch(text) && RegExp(r'&lt;/?[a-zA-Z]').hasMatch(raw)) {
    final decodedRaw = _decodeEntities(raw);
    if (decodedRaw != raw) {
      final again = parseHtmlContent(decodedRaw, baseUrl: baseUrl);
      if (!again.isEmpty) return again;
    }
  }
  var cursor = 0;
  for (final match in markerRe.allMatches(text)) {
    final chunk = text.substring(cursor, match.start);
    final cleaned = cleanContentText(chunk);
    if (cleaned.isNotEmpty) {
      blocks.add(HtmlContentBlock.text(cleaned));
    }
    final index = int.tryParse(match.group(1) ?? '');
    if (index != null && index >= 0 && index < markerValues.length) {
      blocks.add(HtmlContentBlock.image(markerValues[index]));
    }
    cursor = match.end;
  }
  final tail = cleanContentText(text.substring(cursor));
  if (tail.isNotEmpty) blocks.add(HtmlContentBlock.text(tail));
  return ParsedHtmlContent(blocks: blocks);
}
