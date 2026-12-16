import '../../core/auto_channel.dart';
import '../../core/text_match.dart';
import '../models.dart';
import 'local_crypto.dart';
import 'local_models.dart';

String? canonicalLocalUrl(String? input) {
  if (input == null) return null;
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  var path = uri.path;
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path.isEmpty) path = '/';
  final host = uri.host.toLowerCase();

  if (host == 't.bilibili.com') {
    final dynamicMatch = RegExp(r'^/(\d+)$').firstMatch(path);
    if (dynamicMatch != null) {
      return 'https://t.bilibili.com/${dynamicMatch.group(1)}';
    }
  }

  if (host == 'bilibili.com' || host.endsWith('.bilibili.com')) {
    final bv = RegExp(
      r'^/video/(BV[0-9A-Za-z]+)',
      caseSensitive: false,
    ).firstMatch(path);
    if (bv != null) {
      return 'https://www.bilibili.com/video/${bv.group(1)}';
    }
    final av = RegExp(
      r'^/video/av(\d+)',
      caseSensitive: false,
    ).firstMatch(path);
    if (av != null) {
      return 'https://www.bilibili.com/video/av${av.group(1)}';
    }
    final read = RegExp(
      r'^/read/cv(\d+)',
      caseSensitive: false,
    ).firstMatch(path);
    if (read != null) {
      return 'https://www.bilibili.com/read/cv${read.group(1)}';
    }
    final opus = RegExp(r'^/opus/(\d+)', caseSensitive: false).firstMatch(path);
    if (opus != null) {
      return 'https://www.bilibili.com/opus/${opus.group(1)}';
    }
    return 'https://www.bilibili.com$path';
  }

  if (host == 'zhihu.com' || host.endsWith('.zhihu.com')) {
    final answer = RegExp(r'^/question/(\d+)/answer/(\d+)$').firstMatch(path);
    if (answer != null) {
      return 'https://www.zhihu.com/question/${answer.group(1)}/answer/${answer.group(2)}';
    }
    final article = RegExp(r'^/p/(\d+)$').firstMatch(path);
    if (article != null) {
      return 'https://www.zhihu.com/p/${article.group(1)}';
    }
    final pin = RegExp(r'^/pin/(\d+)$').firstMatch(path);
    if (pin != null) {
      return 'https://www.zhihu.com/pin/${pin.group(1)}';
    }
    final question = RegExp(r'^/question/(\d+)$').firstMatch(path);
    if (question != null) {
      return 'https://www.zhihu.com/question/${question.group(1)}';
    }
    return 'https://www.zhihu.com$path';
  }

  if (host == 'weibo.com' ||
      host.endsWith('.weibo.com') ||
      host == 'weibo.cn' ||
      host.endsWith('.weibo.cn')) {
    final match = RegExp(r'^/(?:detail|status)/([A-Za-z0-9]+)')
        .firstMatch(path);
    if (match != null) return 'https://m.weibo.cn/detail/${match.group(1)}';
    return host == 'm.weibo.cn' ||
            host == 'weibo.cn' ||
            host.endsWith('.weibo.cn')
        ? 'https://m.weibo.cn$path'
        : 'https://weibo.com$path';
  }

  if (host == 'xiaohongshu.com' || host.endsWith('.xiaohongshu.com')) {
    final match = RegExp(r'^/(?:explore|discovery/item)/([0-9A-Za-z]+)')
        .firstMatch(path);
    if (match != null) {
      return 'https://www.xiaohongshu.com/explore/${match.group(1)}';
    }
    return 'https://www.xiaohongshu.com$path';
  }

  if (host == 'xiaoyuzhoufm.com' || host.endsWith('.xiaoyuzhoufm.com')) {
    final match = RegExp(r'^/episode/([0-9A-Za-z]+)').firstMatch(path);
    if (match != null) {
      return 'https://www.xiaoyuzhoufm.com/episode/${match.group(1)}';
    }
    return 'https://www.xiaoyuzhoufm.com$path';
  }

  if (host == 'douban.com' || host.endsWith('.douban.com')) {
    final peopleStatus = RegExp(r'^/people/([^/]+)/status/(\d+)')
        .firstMatch(path);
    if (peopleStatus != null) {
      return 'https://www.douban.com/people/${peopleStatus.group(1)}/status/${peopleStatus.group(2)}';
    }
    final status = RegExp(r'^/status/(\d+)').firstMatch(path);
    if (status != null) {
      return 'https://www.douban.com/status/${status.group(1)}';
    }
    return 'https://www.douban.com$path';
  }

  final params = Map<String, String>.from(uri.queryParameters);
  params.removeWhere(
    (key, _) =>
        key.toLowerCase().startsWith('utm_') ||
        const ['spm', 'fbclid', 'gclid', 'yclid'].contains(key.toLowerCase()),
  );
  final port = uri.hasPort ? ':${uri.port}' : '';
  final query = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
  return '${uri.scheme.toLowerCase()}://$host$port$path$query';
}

ItemType detectLocalType(String canonicalUrl) {
  final uri = Uri.tryParse(canonicalUrl);
  if (uri == null) return ItemType.other;
  final host = uri.host.toLowerCase();
  final path = uri.path;
  if (host == 't.bilibili.com') return ItemType.dynamic;
  if (host == 'bilibili.com' || host.endsWith('.bilibili.com')) {
    if (path.startsWith('/video/')) return ItemType.video;
    if (path.startsWith('/read/')) return ItemType.article;
    if (path.startsWith('/opus/')) return ItemType.dynamic;
    return ItemType.other;
  }
  if (host == 'zhihu.com' || host.endsWith('.zhihu.com')) {
    if (RegExp(r'^/question/\d+/answer/\d+$').hasMatch(path)) {
      return ItemType.answer;
    }
    if (RegExp(r'^/p/\d+$').hasMatch(path)) return ItemType.article;
    if (RegExp(r'^/pin/\d+$').hasMatch(path)) return ItemType.pin;
    if (RegExp(r'^/question/\d+$').hasMatch(path)) return ItemType.question;
    return ItemType.other;
  }
  if (host == 'xiaohongshu.com' || host.endsWith('.xiaohongshu.com')) {
    if (RegExp(r'^/(explore|discovery/item)/').hasMatch(path)) {
      return ItemType.note;
    }
    return ItemType.other;
  }
  if (host == 'xiaoyuzhoufm.com' || host.endsWith('.xiaoyuzhoufm.com')) {
    if (path.startsWith('/episode/')) return ItemType.podcast;
    return ItemType.other;
  }
  if (host == 'weibo.com' ||
      host.endsWith('.weibo.com') ||
      host == 'weibo.cn' ||
      host.endsWith('.weibo.cn')) {
    if (RegExp(r'^/(detail|status)/').hasMatch(path)) return ItemType.dynamic;
    return ItemType.other;
  }
  if (host == 'douban.com' || host.endsWith('.douban.com')) {
    if (RegExp(r'^/(people/[^/]+/)?status/').hasMatch(path)) {
      return ItemType.dynamic;
    }
    return ItemType.other;
  }
  return ItemType.other;
}

String cleanLocalTitle(String rawTitle, String author) {
  final text = normalizeWhitespace(stripHtml(decodeHtmlEntities(rawTitle)));
  if (text.isEmpty) return '无标题';
  var title = text;
  final name = author.trim();
  if (name.isNotEmpty && title.startsWith(name)) {
    final rest = title.substring(name.length).trimLeft();
    final colon = RegExp(r'[:：]').firstMatch(rest);
    if (colon != null) {
      final candidate = rest.substring(colon.end).trim();
      if (candidate.length >= 2) title = candidate;
    }
  }
  if (title.length > 300) title = title.substring(0, 300);
  return title;
}

String? localExcerpt(String content) {
  final plain = normalizeWhitespace(stripHtml(content));
  if (plain.isEmpty) return null;
  return plain.length <= 200 ? plain : '${plain.substring(0, 200)}…';
}

List<String> extractImagesFromHtml(String html) {
  if (html.isEmpty) return const [];
  final out = <String>[];
  final seen = <String>{};
  final tagRe = RegExp(r'<img\b[^>]*>', caseSensitive: false);
  final attrRe = RegExp(
    r'''(?:data-src|data-original|src)\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  for (final match in tagRe.allMatches(html)) {
    final attr = attrRe.firstMatch(match.group(0) ?? '');
    if (attr == null) continue;
    var url = decodeHtmlEntities(attr.group(1)!.trim());
    if (url.isEmpty || url.startsWith('data:')) continue;
    if (url.startsWith('//')) url = 'https:$url';
    if (url.startsWith('http://')) {
      url = 'https://${url.substring('http://'.length)}';
    }
    if (!url.startsWith('https://')) continue;
    if (seen.add(url)) out.add(url);
  }
  return out;
}

ReadHubItem? mapScrapedItem(
  FeedItem item, {
  required String sourceName,
  required DateTime now,
}) {
  final uri = canonicalLocalUrl(item.link);
  if (uri == null || uri.isEmpty) return null;
  final type = detectLocalType(uri);
  final rawAuthor = normalizeWhitespace(item.author);
  final author = rawAuthor.isEmpty ? sourceName : rawAuthor;
  final plain = cleanContentText(normalizeWhitespace(stripHtml(item.content)));
  final rawTitle = normalizeWhitespace(stripHtml(item.title)).isEmpty
      ? plain
      : item.title;
  final title = cleanContentText(cleanLocalTitle(rawTitle, author));
  final excerpt = plain.isEmpty
      ? null
      : (plain.length <= 200 ? plain : '${plain.substring(0, 200)}…');
  final content = plain.isEmpty
      ? null
      : (plain.length > 12000 ? '${plain.substring(0, 12000)}…' : plain);
  return ReadHubItem(
    id: sha256Hex(uri),
    title: title,
    url: uri,
    type: type,
    author: author,
    source: sourceName,
    excerpt: excerpt,
    content: content,
    images: extractImagesFromHtml(item.content),
    publishedAt: item.publishedAt?.toLocal() ?? now,
    firstSeenAt: now,
    platform: inferPlatformFromUrl(uri),
    channel: resolveChannel(title: title, excerpt: plain, source: sourceName),
  );
}
