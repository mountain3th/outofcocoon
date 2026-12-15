// Dependency-free RSS 2.0 / Atom parser for the spike and for comparing
// against RSSHub's XML output.

import 'dart:io' show HttpDate;

import 'spike_http.dart';
import 'spike_models.dart';

class ParsedFeed {
  ParsedFeed({
    required this.title,
    required this.link,
    required this.description,
    required this.items,
  });

  final String title;
  final String link;
  final String description;
  final List<FeedItem> items;
}

String _cleanXmlText(String raw) {
  var s = raw.trim();
  if (s.startsWith('<![CDATA[')) {
    final end = s.lastIndexOf(']]>');
    if (end > 9) s = s.substring(9, end);
  } else {
    s = decodeHtmlEntities(s);
  }
  return s.trim();
}

String? _tagContent(String block, String tag) {
  final re = RegExp(
    '<$tag(?:\\s[^>]*)?>(.*?)</$tag>',
    dotAll: true,
    caseSensitive: false,
  );
  final m = re.firstMatch(block);
  if (m == null) return null;
  return _cleanXmlText(m.group(1) ?? '');
}

String _attrValue(String attrs, String name) {
  final m = RegExp(
    '${RegExp.escape(name)}\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
    caseSensitive: false,
  ).firstMatch(attrs);
  if (m == null) return '';
  return decodeHtmlEntities(m.group(1) ?? m.group(2) ?? '');
}

String? _linkFromBlock(String block) {
  final textLink = _tagContent(block, 'link');
  if (textLink != null && textLink.isNotEmpty) return textLink;
  // Atom: <link rel="alternate" href="..." />; prefer alternate, else first href.
  final linkTags = RegExp(
    r'<link\b([^>]*?)/?>',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(block).map((m) => m.group(1) ?? '').toList();
  String? firstHref;
  for (final attrs in linkTags) {
    final href = _attrValue(attrs, 'href');
    if (href.isEmpty) continue;
    firstHref ??= href;
    final rel = _attrValue(attrs, 'rel').toLowerCase();
    if (rel.isEmpty || rel == 'alternate') return href;
  }
  return firstHref;
}

String? _authorFromBlock(String block) {
  final creator = _tagContent(block, 'dc:creator');
  if (creator != null && creator.isNotEmpty) return creator;
  final authorBlockMatch = RegExp(
    r'<author\b[^>]*>(.*?)</author>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(block);
  if (authorBlockMatch != null) {
    final inner = authorBlockMatch.group(1) ?? '';
    final name = _tagContent(inner, 'name');
    if (name != null && name.isNotEmpty) return name;
    final cleaned = _cleanXmlText(inner);
    if (cleaned.isNotEmpty) return cleaned;
  }
  final authorAttr = RegExp(
    r'<author\b([^>]*?)/?>',
    caseSensitive: false,
  ).firstMatch(block);
  if (authorAttr != null) {
    final name = _attrValue(authorAttr.group(1) ?? '', 'name');
    if (name.isNotEmpty) return name;
  }
  return null;
}

DateTime? _parseDate(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final s = raw.trim();
  try {
    return HttpDate.parse(s).toUtc();
  } catch (_) {
    // fall through
  }
  try {
    return DateTime.parse(s).toUtc();
  } catch (_) {
    // fall through to lenient RFC 822 parser (e.g. +0000 numeric zone)
  }
  final m = RegExp(
    r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+'
    r'(\d{1,2}):(\d{2})(?::(\d{2}))?\s+([+-]\d{4}|[A-Za-z]{1,5})$',
  ).firstMatch(s);
  if (m == null) return null;
  const months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final month = months[m.group(2)!.toLowerCase()];
  if (month == null) return null;
  final zone = m.group(7)!;
  var offsetMinutes = 0;
  if (zone.startsWith('+') || zone.startsWith('-')) {
    final sign = zone.startsWith('+') ? 1 : -1;
    final hh = int.parse(zone.substring(1, 3));
    final mm = int.parse(zone.substring(3, 5));
    offsetMinutes = sign * (hh * 60 + mm);
  } else if (zone.toUpperCase() != 'GMT' &&
      zone.toUpperCase() != 'UTC' &&
      zone.toUpperCase() != 'Z') {
    // Unknown alphabetic zone; treat as GMT for leniency.
    offsetMinutes = 0;
  }
  final localAsUtc = DateTime.utc(
    int.parse(m.group(3)!),
    month,
    int.parse(m.group(1)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.tryParse(m.group(6) ?? '') ?? 0,
  );
  return localAsUtc.subtract(Duration(minutes: offsetMinutes));
}

ParsedFeed parseFeedXml(String xml) {
  final channelMatch = RegExp(
    r'<channel\b[^>]*>(.*?)</channel>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(xml);
  final feedMatch = RegExp(
    r'<feed\b[^>]*>(.*?)</feed>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(xml);
  final headerBlock = channelMatch?.group(1) ?? feedMatch?.group(1) ?? '';
  final channelTitle = _tagContent(headerBlock, 'title') ?? '';
  final channelLink = _linkFromBlock(headerBlock) ?? '';
  final channelDesc =
      _tagContent(headerBlock, 'description') ??
      _tagContent(headerBlock, 'subtitle') ??
      '';

  final itemRegex = RegExp(
    r'<(item|entry)\b[^>]*>(.*?)</\1>',
    dotAll: true,
    caseSensitive: false,
  );
  final items = <FeedItem>[];
  for (final m in itemRegex.allMatches(xml)) {
    final block = m.group(2) ?? '';
    var title = _tagContent(block, 'title') ?? '';
    var link = _linkFromBlock(block) ?? '';
    final guid = _tagContent(block, 'guid') ?? _tagContent(block, 'id') ?? '';
    final author = _authorFromBlock(block) ?? '';
    final content =
        _tagContent(block, 'content:encoded') ??
        _tagContent(block, 'description') ??
        _tagContent(block, 'content') ??
        _tagContent(block, 'summary') ??
        '';
    final publishedRaw =
        _tagContent(block, 'pubDate') ??
        _tagContent(block, 'published') ??
        _tagContent(block, 'updated') ??
        _tagContent(block, 'dc:date');
    final published = _parseDate(publishedRaw);
    if (title.isEmpty && link.isEmpty) continue;
    items.add(
      FeedItem(
        title: normalizeWhitespace(decodeHtmlEntities(title)),
        link: link.trim(),
        author: normalizeWhitespace(author),
        content: content,
        guid: guid.trim(),
        publishedAt: published,
      ),
    );
  }

  return ParsedFeed(
    title: normalizeWhitespace(decodeHtmlEntities(channelTitle)),
    link: channelLink.trim(),
    description: normalizeWhitespace(decodeHtmlEntities(channelDesc)),
    items: items,
  );
}

Future<FetchResult> fetchRssFeed({
  required DirectHttp http,
  required String route,
  required String url,
  String source = 'direct',
  String userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.0.0 Safari/537.36',
}) async {
  final meta = <String, dynamic>{
    'request': 'GET $url',
    'headers': 'User-Agent, Accept: application/rss+xml, application/xml, text/xml, */*',
  };
  try {
    final resp = await http.get(
      url,
      headers: {
        'User-Agent': userAgent,
        'Accept': 'application/rss+xml, application/xml, text/xml, */*',
      },
    );
    meta['httpStatus'] = resp.status;
    if (resp.status < 200 || resp.status >= 300) {
      return FetchResult(
        route: route,
        source: source,
        ok: false,
        items: const [],
        httpStatus: resp.status,
        error: 'HTTP ${resp.status}: ${snippet(resp.body, 180)}',
        meta: meta,
      );
    }
    if (!RegExp(
      r'<(rss|feed|rdf:RDF)[\s>]',
      caseSensitive: false,
    ).hasMatch(resp.body)) {
      return FetchResult(
        route: route,
        source: source,
        ok: false,
        items: const [],
        httpStatus: resp.status,
        error: 'response is not RSS/Atom: ${snippet(resp.body, 180)}',
        meta: meta,
      );
    }
    final parsed = parseFeedXml(resp.body);
    meta['xmlBytes'] = resp.body.length;
    return FetchResult(
      route: route,
      source: source,
      ok: true,
      feedTitle: parsed.title,
      feedLink: parsed.link,
      feedDescription: parsed.description,
      httpStatus: resp.status,
      items: parsed.items,
      meta: meta,
    );
  } catch (e) {
    return FetchResult(
      route: route,
      source: source,
      ok: false,
      items: const [],
      error: e.toString(),
      meta: meta,
    );
  }
}
