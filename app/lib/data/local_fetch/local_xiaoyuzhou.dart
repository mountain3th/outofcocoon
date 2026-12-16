import 'dart:convert';

import '../../core/cookie_utils.dart';
import 'local_http.dart';
import 'local_models.dart';

class XiaoyuzhouClient {
  XiaoyuzhouClient({required this.http});

  final DirectHttp http;

  Future<Map<String, dynamic>?> _fetchPodcast(String id) async {
    final response = await http.get(
      'https://www.xiaoyuzhoufm.com/podcast/$id',
      headers: {
        'User-Agent': cookieScraperUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9',
      },
    );
    if (response.status != 200) return null;
    final match = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(response.body);
    if (match == null) return null;
    try {
      final decoded = jsonDecode(match.group(1) ?? '');
      if (decoded is Map) {
        final props = decoded['props'];
        final pageProps = props is Map ? props['pageProps'] : null;
        final podcast = pageProps is Map ? pageProps['podcast'] : null;
        if (podcast is Map) return Map<String, dynamic>.from(podcast);
      }
    } catch (_) {}
    return null;
  }

  Future<FetchResult> fetchEpisodes(String id) async {
    const route = 'xiaoyuzhou/episodes';
    try {
      final podcast = await _fetchPodcast(id);
      if (podcast == null) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: [],
          error: '小宇宙播客不存在或页面解析失败。',
        );
      }
      final title = (podcast['title'] ?? '').toString().trim();
      final author = (podcast['author'] ?? '').toString().trim();
      final episodes = podcast['episodes'];
      final items = <FeedItem>[];
      if (episodes is List) {
        for (final raw in episodes) {
          if (raw is! Map) continue;
          final eid = (raw['eid'] ?? raw['id'] ?? '').toString();
          final episodeTitle = (raw['title'] ?? '').toString().trim();
          if (eid.isEmpty || episodeTitle.isEmpty) continue;
          final description = (raw['description'] ?? '').toString();
          final pubDate = raw['pubDate']?.toString();
          items.add(
            FeedItem(
              title: episodeTitle,
              link: 'https://www.xiaoyuzhoufm.com/episode/$eid',
              author: author.isEmpty ? title : author,
              content: description,
              guid: eid,
              publishedAt: pubDate == null
                  ? null
                  : DateTime.tryParse(pubDate)?.toUtc(),
            ),
          );
        }
      }
      return FetchResult(
        route: route,
        source: 'local',
        ok: true,
        items: items,
        feedTitle: title,
        feedDescription: (podcast['brief'] ?? '').toString(),
        meta: {'pid': id, 'episodeCount': items.length},
      );
    } catch (error) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '小宇宙抓取失败：$error',
      );
    }
  }

  Future<String?> fetchPodcastName(String id) async {
    try {
      final podcast = await _fetchPodcast(id);
      final title = podcast?['title']?.toString().trim();
      return title == null || title.isEmpty ? null : title;
    } catch (_) {
      return null;
    }
  }
}
