import 'dart:convert';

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
      final bid = mblog['bid']?.toString() ?? '';
      if (id.isEmpty || !seen.add(id)) return;
      var text = htmlToPlainText(mblog['text']?.toString() ?? '');
      final retweeted = mblog['retweeted_status'];
      if (retweeted is Map) {
        final retweetText = htmlToPlainText(
          retweeted['text']?.toString() ?? '',
        );
        if (retweetText.isNotEmpty) {
          text = text.isEmpty ? retweetText : '$text 转发自：$retweetText';
        }
      }
      text = text.trim();
      if (text.isEmpty) return;
      final author = user is Map ? (user['screen_name']?.toString() ?? '') : '';
      final linkId = bid.isNotEmpty && bid != id ? id : id;
      out.add(
        FeedItem(
          title: snippet(text, 120),
          link: 'https://m.weibo.cn/detail/$linkId',
          author: author,
          content: text,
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

  Future<WeiboUserMatch?> resolveUsername(String query) async {
    if (cookie.trim().isEmpty) return null;
    try {
      final container = '100103type=3&q=$query';
      final url =
          'https://m.weibo.cn/api/container/getIndex?containerid=${Uri.encodeQueryComponent(container)}';
      final response = await http.get(
        url,
        headers: {
          'User-Agent': weiboMobileUserAgent,
          'Referer': 'https://m.weibo.cn/',
          'Accept': 'application/json, text/plain, */*',
          'X-Requested-With': 'XMLHttpRequest',
          'MWeibo-Pwa': '1',
          'Cookie': cookie,
        },
      );
      if (response.status != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      return findWeiboUserInPayload(decoded, query);
    } catch (_) {
      return null;
    }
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
