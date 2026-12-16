import 'dart:convert';

import '../../core/cookie_utils.dart';
import '../../core/profile_url.dart';
import '../../core/weibo_search.dart';
import '../local_cookie_store.dart';
import '../models.dart';
import 'local_douban.dart';
import 'local_http.dart';
import 'local_rss.dart';
import 'local_weibo.dart';
import 'local_xiaohongshu.dart';
import 'local_xiaoyuzhou.dart';
import 'local_zhihu.dart';

typedef LocalNameCookieReader = Future<String?> Function(
  CookiePlatform platform,
);

/// Resolves a display name for a subscription from its public homepage/API:
/// - Bilibili: `/x/web-interface/card?mid=<uid>`
/// - Zhihu: signed `/api/v4/members/<id>` when a saved cookie is available,
///   then the public pins endpoint as a fallback
/// - RSS: feed channel title
class LocalSubscriptionNameResolver {
  LocalSubscriptionNameResolver({
    LocalCredentialStore? credentials,
    DirectHttp? http,
    this.cookieReader,
  }) : _credentials = credentials ?? LocalCredentialStore(),
       _injectedHttp = http;

  final LocalCredentialStore _credentials;
  final DirectHttp? _injectedHttp;
  final LocalNameCookieReader? cookieReader;

  Future<String?> _readCookie(CookiePlatform platform) async {
    final reader = cookieReader;
    if (reader != null) {
      try {
        return await reader(platform);
      } catch (_) {
        return null;
      }
    }
    try {
      return (await _credentials.load(platform))?.cookie;
    } catch (_) {
      return null;
    }
  }

  Future<String?> resolve(
    SubscriptionPlatform platform,
    String rawIdentifier,
  ) async {
    final trimmed = rawIdentifier.trim();
    if (trimmed.isEmpty) return null;
    final http = _injectedHttp ?? DirectHttp();
    final ownsHttp = _injectedHttp == null;
    try {
      if (platform == SubscriptionPlatform.rss) {
        final result = await fetchRssFeed(
          http: http,
          route: 'rss-name',
          url: trimmed,
        );
        if (!result.ok) return null;
        final title = result.feedTitle.trim();
        return title.isEmpty ? null : title;
      }
      final id = resolveLocalIdentifier(platform, trimmed);
      return switch (platform) {
        SubscriptionPlatform.zhihu => await _resolveZhihu(http, id),
        SubscriptionPlatform.bilibili => await _resolveBilibili(http, id),
        SubscriptionPlatform.weibo => await _resolveWeibo(http, id),
        SubscriptionPlatform.xiaohongshu => await _resolveXiaohongshu(http, id),
        SubscriptionPlatform.xiaoyuzhou => await XiaoyuzhouClient(
          http: http,
        ).fetchPodcastName(id),
        SubscriptionPlatform.douban => await DoubanClient(
          http: http,
        ).fetchProfileName(id),
        SubscriptionPlatform.rss => null,
      };
    } catch (_) {
      return null;
    } finally {
      if (ownsHttp) http.close();
    }
  }

  Future<String?> _resolveBilibili(DirectHttp http, String uid) async {
    try {
      final response = await http.get(
        'https://api.bilibili.com/x/web-interface/card?mid=$uid',
        headers: {
          'User-Agent': cookieScraperUserAgent,
          'Referer': 'https://space.bilibili.com/$uid/',
          'Accept': 'application/json, text/plain, */*',
        },
      );
      if (response.status != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map || body['code'] != 0) return null;
      final data = body['data'];
      if (data is! Map) return null;
      final card = data['card'];
      if (card is! Map) return null;
      final name = card['name']?.toString().trim();
      return name == null || name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolveZhihu(DirectHttp http, String id) async {
    final cookie = await _readCookie(CookiePlatform.zhihu) ?? '';
    if (cookie.trim().isNotEmpty) {
      try {
        final client = ZhihuClient(http: http, cookiesRaw: cookie);
        final name = await client.fetchProfileName(id);
        if (name != null && name.trim().isNotEmpty) return name.trim();
      } catch (_) {
        // Fall back to the public pins endpoint below.
      }
    }
    try {
      final response = await http.get(
        'https://api.zhihu.com/pins/$id/moments?limit=1&offset=0',
        headers: {
          'User-Agent': cookieScraperUserAgent,
          'Referer': 'https://www.zhihu.com/people/$id',
          'Accept': 'application/json, text/plain, */*',
        },
      );
      if (response.status != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map) return null;
      final data = body['data'];
      if (data is! List || data.isEmpty) return null;
      final first = data.first;
      if (first is! Map) return null;
      final target = first['target'];
      if (target is! Map) return null;
      final author = target['author'];
      if (author is! Map) return null;
      final name = author['name']?.toString().trim();
      return name == null || name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  Future<WeiboUserMatch?> resolveWeiboUsername(String query) async {
    final cookie = await _readCookie(CookiePlatform.weibo) ?? '';
    if (cookie.trim().isEmpty) return null;
    final http = _injectedHttp ?? DirectHttp();
    final ownsHttp = _injectedHttp == null;
    try {
      return await WeiboClient(
        http: http,
        cookie: cookie,
      ).resolveUsername(query);
    } catch (_) {
      return null;
    } finally {
      if (ownsHttp) http.close();
    }
  }

  Future<String?> _resolveWeibo(DirectHttp http, String uid) async {
    if (!isWeiboUid(uid)) return null;
    final cookie = await _readCookie(CookiePlatform.weibo) ?? '';
    if (cookie.trim().isEmpty) return null;
    return WeiboClient(http: http, cookie: cookie).fetchProfileName(uid);
  }

  Future<String?> _resolveXiaohongshu(DirectHttp http, String userId) async {
    final cookie = await _readCookie(CookiePlatform.xiaohongshu) ?? '';
    if (cookie.trim().isEmpty) return null;
    return XiaohongshuClient(
      http: http,
      cookie: cookie,
    ).fetchProfileName(userId);
  }
}
