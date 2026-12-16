import 'dart:convert';

import 'package:http/http.dart' as http_pkg;

import '../../core/cookie_utils.dart';
import '../../core/profile_url.dart';
import '../../core/weibo_search.dart';
import 'local_http.dart';
import 'local_models.dart';

class WeiboClient {
  WeiboClient({required this.http, required this.cookie});

  final DirectHttp http;
  final String cookie;

  static const String _refererBase = 'https://m.weibo.cn/u/';

  Map<String, String> _headers(String uid) => {
    'User-Agent': weiboMobileUserAgent,
    'Referer': '$_refererBase$uid',
    'Accept': 'application/json, text/plain, */*',
    'X-Requested-With': 'XMLHttpRequest',
    'MWeibo-Pwa': '1',
    if (cookie.trim().isNotEmpty) 'Cookie': cookie,
  };

  Future<FetchResult> fetchUserStatuses(String uid) async {
    const route = 'weibo/statuses';
    if (!isWeiboUid(uid)) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '微博用户名需要先解析成 UID，请重新添加该订阅并填写用户名/主页链接。',
      );
    }
    if (cookie.trim().isEmpty) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '微博需要先在「设置 → 抓取凭证」登录。',
      );
    }
    try {
      final url =
          'https://m.weibo.cn/api/container/getIndex?type=uid&value=$uid&containerid=107603$uid';
      final response = await http.get(url, headers: _headers(uid));
      final meta = <String, dynamic>{'httpStatus': response.status, 'uid': uid};
      if (response.status != 200) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          httpStatus: response.status,
          error: '微博请求失败（HTTP ${response.status}）',
          meta: meta,
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          httpStatus: response.status,
          error: '微博返回了无法识别的数据',
          meta: meta,
        );
      }
      if (decoded['ok'] == -100) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          httpStatus: response.status,
          error: '微博登录已失效，请在「设置 → 抓取凭证」重新登录。',
          meta: meta,
        );
      }
      if (decoded['ok'] != 1) {
        final message = decoded['msg']?.toString() ?? '';
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          httpStatus: response.status,
          error: '微博接口返回异常${message.isEmpty ? '' : '：$message'}',
          meta: meta,
        );
      }
      final data = decoded['data'];
      final cards = data is Map ? data['cards'] : null;
      final items = <FeedItem>[];
      final seen = <String>{};
      _collectMblogs(cards, uid, seen, items);
      return FetchResult(
        route: route,
        source: 'local',
        ok: true,
        items: items,
        httpStatus: response.status,
        meta: meta,
      );
    } catch (error) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '微博抓取失败：$error',
      );
    }
  }

  void _collectMblogs(
    dynamic node,
    String uid,
    Set<String> seen,
    List<FeedItem> out,
  ) {
    if (node is List) {
      for (final child in node) {
        _collectMblogs(child, uid, seen, out);
      }
      return;
    }
    if (node is! Map) return;
    final mblog = node['mblog'];
    if (mblog is Map) {
      final user = mblog['user'];
      final ownerId = user is Map ? user['id']?.toString() : null;
      if (ownerId != null && ownerId.isNotEmpty && ownerId != uid) {
        return;
      }
      final id = mblog['id']?.toString() ?? '';
      if (id.isEmpty || !seen.add(id)) return;
      var text = htmlToPlainText(mblog['text']?.toString() ?? '');
      final images = <String>[];
      final seenImages = <String>{};
      void addImage(dynamic rawUrl) {
        var url = rawUrl?.toString().trim() ?? '';
        if (url.isEmpty || url.startsWith('data:')) return;
        if (url.startsWith('//')) url = 'https:$url';
        if (url.startsWith('http://')) {
          url = 'https://${url.substring('http://'.length)}';
        }
        if (!url.startsWith('https://')) return;
        if (seenImages.add(url)) images.add(url);
      }

      void collectPics(dynamic raw) {
        if (raw is List) {
          for (final pic in raw) {
            if (pic is! Map) continue;
            final large = pic['large'];
            addImage(
              large is Map
                  ? (large['url'] ?? pic['url'])
                  : (pic['url'] ?? large),
            );
          }
        }
      }

      collectPics(mblog['pics']);
      final pageInfo = mblog['page_info'];
      if (pageInfo is Map) {
        final pagePic = pageInfo['page_pic'];
        if (pagePic is Map) {
          addImage(pagePic['url']);
        } else if (pagePic is String) {
          addImage(pagePic);
        } else if (pageInfo['page_pic_url'] != null) {
          addImage(pageInfo['page_pic_url']);
        }
      }
      final retweeted = mblog['retweeted_status'];
      if (retweeted is Map) {
        final retweetText = htmlToPlainText(
          retweeted['text']?.toString() ?? '',
        );
        if (retweetText.isNotEmpty) {
          text = text.isEmpty ? retweetText : '$text 转发自：$retweetText';
        }
        collectPics(retweeted['pics']);
      }
      text = text.trim();
      if (text.isEmpty && images.isEmpty) return;
      final fallbackTitle = images.isEmpty ? '[微博]' : '[图片]';
      final displayText = text.isEmpty ? fallbackTitle : text;
      final author = user is Map ? (user['screen_name']?.toString() ?? '') : '';
      final imagesHtml = images.map((url) => '<img src="$url">').join();
      final content = imagesHtml.isEmpty
          ? displayText
          : '$displayText$imagesHtml';
      out.add(
        FeedItem(
          title: snippet(displayText, 120),
          link: 'https://m.weibo.cn/detail/$id',
          author: author,
          content: content,
          guid: id,
          publishedAt: parseWeiboTime(mblog['created_at']?.toString()),
        ),
      );
      return;
    }
    for (final value in node.values) {
      _collectMblogs(value, uid, seen, out);
    }
  }

  /// Resolves a username by following the normal profile URL redirect
  /// (`/n/<name>` -> `/u/<uid>`). This avoids Weibo's search API, which can
  /// trigger risk control and invalidate the login session.
  Future<WeiboUserMatch?> resolveUsername(String query) async {
    if (cookie.trim().isEmpty) return null;
    if (!canUseWeiboVanityPath(query)) return null;
    final encoded = Uri.encodeComponent(query.trim());
    final candidates = [
      'https://weibo.com/n/$encoded',
      'https://m.weibo.cn/n/$encoded',
    ];
    for (final candidate in candidates) {
      final result = await _resolveViaProfileRedirect(candidate);
      if (result != null) return result;
    }
    return null;
  }

  Future<WeiboUserMatch?> _resolveViaProfileRedirect(String startUrl) async {
    try {
      var current = Uri.parse(startUrl);
      for (var hop = 0; hop < 5; hop++) {
        final request = http_pkg.Request('GET', current)
          ..followRedirects = false
          ..headers.addAll({
            'User-Agent': cookieScraperUserAgent,
            'Referer': 'https://weibo.com/',
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9',
            'Cookie': cookie,
          });
        final response = await http
            .sendRaw(request)
            .timeout(const Duration(seconds: 15));
        final location = response.headers['location'] ?? '';
        final status = response.statusCode;
        if (status >= 300 && status < 400 && location.isNotEmpty) {
          await response.stream.drain<void>();
          final next = current.resolve(location);
          final uid = extractWeiboUidFromUrl(next.toString());
          if (uid != null) return WeiboUserMatch(uid: uid);
          final nextText = next.toString().toLowerCase();
          if (nextText.contains('passport') ||
              nextText.contains('login') ||
              nextText.contains('visitor')) {
            return null;
          }
          current = next;
          continue;
        }
        if (status == 200) {
          final body = await response.stream.bytesToString();
          final finalUrl = current.toString();
          final uid = extractWeiboUidFromUrl(finalUrl);
          if (uid != null) return WeiboUserMatch(uid: uid);
          final match = RegExp(r'/(?:u|profile)/(\d{5,})').firstMatch(body);
          if (match != null) return WeiboUserMatch(uid: match.group(1)!);
        } else {
          await response.stream.drain<void>();
        }
        return null;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<String?> fetchProfileName(String uid) async {
    if (cookie.trim().isEmpty) return null;
    try {
      final response = await http.get(
        'https://m.weibo.cn/api/container/getIndex?type=uid&value=$uid',
        headers: _headers(uid),
      );
      if (response.status != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final data = decoded['data'];
      if (data is Map) {
        final info = data['userInfo'];
        if (info is Map) {
          final name = info['screen_name']?.toString().trim();
          if (name != null && name.isNotEmpty) return name;
        }
        final cards = data['cards'];
        if (cards is List) {
          for (final card in cards) {
            if (card is! Map) continue;
            final mblog = card['mblog'];
            if (mblog is Map) {
              final user = mblog['user'];
              if (user is Map) {
                final name = user['screen_name']?.toString().trim();
                if (name != null && name.isNotEmpty) return name;
              }
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }
}

DateTime? parseWeiboTime(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final text = raw.trim();
  final m = RegExp(
    r'^[A-Za-z]{3} ([A-Za-z]{3}) (\d{1,2}) (\d{2}):(\d{2}):(\d{2}) ([+-]\d{4}) (\d{4})$',
  ).firstMatch(text);
  if (m != null) {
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
    final month = months[m.group(1)!.toLowerCase()];
    if (month != null) {
      final zone = m.group(6)!;
      final sign = zone.startsWith('-') ? -1 : 1;
      final offsetMinutes =
          sign *
          (int.parse(zone.substring(1, 3)) * 60 +
              int.parse(zone.substring(3, 5)));
      final localAsUtc = DateTime.utc(
        int.parse(m.group(7)!),
        month,
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
        int.parse(m.group(4)!),
        int.parse(m.group(5)!),
      );
      return localAsUtc.subtract(Duration(minutes: offsetMinutes));
    }
  }
  return DateTime.tryParse(text);
}
