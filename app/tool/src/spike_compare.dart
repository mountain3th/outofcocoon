// Compares a direct fetch result with RSSHub's XML feed for the same route.

import 'spike_models.dart';

String canonicalLink(String link) {
  final trimmed = link.trim();
  if (trimmed.isEmpty) return '';
  try {
    final uri = Uri.parse(trimmed);
    if (!uri.hasScheme) return trimmed;
    var path = uri.path;
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}$port$path';
  } catch (_) {
    return trimmed;
  }
}

String _normText(String s) => normalizeWhitespace(s);

String _contentPlainText(FeedItem item) => _normText(stripHtml(item.content));

double _bigramJaccard(String a, String b) {
  final ra = a.runes.toList();
  final rb = b.runes.toList();
  if (ra.isEmpty && rb.isEmpty) return 1;
  if (ra.isEmpty || rb.isEmpty) return 0;
  Set<String> grams(List<int> r) {
    final out = <String>{};
    if (r.length < 2) {
      out.add(String.fromCharCodes(r));
      return out;
    }
    for (var i = 0; i < r.length - 1; i++) {
      out.add(String.fromCharCodes(r.sublist(i, i + 2)));
    }
    return out;
  }

  final ga = grams(ra);
  final gb = grams(rb);
  final inter = ga.intersection(gb).length;
  final union = ga.union(gb).length;
  return union == 0 ? 0 : inter / union;
}

Map<String, dynamic> compareFeeds(FetchResult direct, FetchResult rsshub) {
  final directByLink = <String, FeedItem>{};
  final rsshubByLink = <String, FeedItem>{};
  for (final item in direct.items) {
    final key = canonicalLink(item.link);
    if (key.isNotEmpty) directByLink.putIfAbsent(key, () => item);
  }
  for (final item in rsshub.items) {
    final key = canonicalLink(item.link);
    if (key.isNotEmpty) rsshubByLink.putIfAbsent(key, () => item);
  }
  final matchedKeys = directByLink.keys
      .where(rsshubByLink.containsKey)
      .toList();
  final directOnly = directByLink.keys
      .where((k) => !rsshubByLink.containsKey(k))
      .toList();
  final rsshubOnly = rsshubByLink.keys
      .where((k) => !directByLink.containsKey(k))
      .toList();

  var titleMatches = 0;
  var authorMatches = 0;
  var pubDateMatches = 0;
  var pubDateWithin60s = 0;
  var maxDeltaSeconds = 0;
  final contentSimilarities = <double>[];
  final samples = <Map<String, dynamic>>[];

  for (final key in matchedKeys) {
    final d = directByLink[key]!;
    final r = rsshubByLink[key]!;
    final dTitle = _normText(stripHtml(d.title));
    final rTitle = _normText(stripHtml(r.title));
    final titleEqual = dTitle == rTitle;
    if (titleEqual) titleMatches++;
    final dAuthor = _normText(d.author);
    final rAuthor = _normText(r.author);
    final authorEqual = dAuthor == rAuthor;
    if (authorEqual) authorMatches++;
    int? delta;
    if (d.publishedAt != null && r.publishedAt != null) {
      delta = d.publishedAt!.difference(r.publishedAt!).inSeconds.abs();
      maxDeltaSeconds = delta > maxDeltaSeconds ? delta : maxDeltaSeconds;
      if (delta == 0) pubDateMatches++;
      if (delta <= 60) pubDateWithin60s++;
    }
    final sim = _bigramJaccard(_contentPlainText(d), _contentPlainText(r));
    contentSimilarities.add(sim);
    if (samples.length < 5) {
      samples.add({
        'link': key,
        'directTitle': snippet(dTitle, 100),
        'rsshubTitle': snippet(rTitle, 100),
        'titleEqual': titleEqual,
        'directAuthor': dAuthor,
        'rsshubAuthor': rAuthor,
        'authorEqual': authorEqual,
        'directPublishedAt': d.publishedAt?.toUtc().toIso8601String(),
        'rsshubPublishedAt': r.publishedAt?.toUtc().toIso8601String(),
        'pubDateDeltaSeconds': delta,
        'directContentChars': _contentPlainText(d).length,
        'rsshubContentChars': _contentPlainText(r).length,
        'contentBigramJaccard': double.parse(sim.toStringAsFixed(3)),
      });
    }
  }

  final avgSim = contentSimilarities.isEmpty
      ? null
      : double.parse(
          (contentSimilarities.reduce((a, b) => a + b) /
                  contentSimilarities.length)
              .toStringAsFixed(3),
        );

  return {
    'directOk': direct.ok,
    'rsshubOk': rsshub.ok,
    'directCount': direct.items.length,
    'rsshubCount': rsshub.items.length,
    'matchedLinks': matchedKeys.length,
    'directOnlyLinks': directOnly.length,
    'rsshubOnlyLinks': rsshubOnly.length,
    'directOnlySamples': directOnly.take(3).toList(),
    'rsshubOnlySamples': rsshubOnly.take(3).toList(),
    'matchedTitleExact': titleMatches,
    'matchedAuthorExact': authorMatches,
    'matchedPubDateExact': pubDateMatches,
    'matchedPubDateWithin60s': pubDateWithin60s,
    'maxPubDateDeltaSeconds': maxDeltaSeconds,
    'avgContentBigramJaccard': avgSim,
    'samples': samples,
  };
}
