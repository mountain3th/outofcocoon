import 'dart:convert';

import '../../core/cookie_utils.dart';
import 'local_http.dart';
import 'local_models.dart';

class DoubanClient {
  DoubanClient({required this.http});

  final DirectHttp http;

  static const String _base = 'https://m.douban.com';

  Map<String, String> _headers(String referer) => {
    'User-Agent': weiboMobileUserAgent,
    'Referer': referer,
    'Accept': 'application/json, text/plain, */*',
  };

  Future<({String? name, String? numericId})> _fetchUser(
    String username,
  ) async {
    final url = '$_base/people/$username/statuses';
    try {
      final response = await http.get(
        url,
        headers: {
          'User-Agent': weiboMobileUserAgent,
          'Referer': 'https://m.douban.com/',
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      );
      if (response.status != 200) return (name: null, numericId: null);
      final user = _extractInitialUser(response.body);
      if (user == null) return (name: null, numericId: null);
      return (
        name: user['name']?.toString().trim(),
        numericId: user['id']?.toString().trim(),
      );
    } catch (_) {
      return (name: null, numericId: null);
    }
  }

  Map<String, dynamic>? _extractInitialUser(String html) {
    final marker = html.indexOf('__INITIAL_STATE__');
    if (marker < 0) return null;
    final userIndex = html.indexOf('user:', marker);
    if (userIndex < 0) return null;
    final braceStart = html.indexOf('{', userIndex);
    if (braceStart < 0) return null;
    final json = _extractObject(html, braceStart);
    if (json == null) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  String? _extractObject(String source, int start) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < source.length; i++) {
      final ch = source[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return source.substring(start, i + 1);
      }
    }
    return null;
  }

  Future<FetchResult> fetchUserStatuses(String username) async {
    const route = 'douban/statuses';
    try {
      final user = await _fetchUser(username);
      final numericId = user.numericId;
      if (numericId == null || numericId.isEmpty) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          error: '找不到豆瓣用户：$username',
        );
      }
      final referer = '$_base/people/$username/statuses';
      final items = <FeedItem>[];
      for (var page = 0; page < 2; page++) {
        final start = page * 20;
        final response = await http.get(
          '$_base/rexxar/api/v2/status/user_timeline/$numericId?start=$start&count=20&for_mobile=1',
          headers: _headers(referer),
        );
        if (page == 0 && response.status != 200) {
          return FetchResult(
            route: route,
            source: 'local',
            ok: false,
            items: const [],
            httpStatus: response.status,
            error: '豆瓣请求失败（HTTP ${response.status}）',
          );
        }
        if (response.status != 200) break;
        final decoded = jsonDecode(response.body);
        final rawItems = decoded is Map ? decoded['items'] : null;
        if (rawItems is! List || rawItems.isEmpty) break;
        for (final raw in rawItems) {
          if (raw is! Map) continue;
          final status = raw['status'];
          if (status is! Map) continue;
          final id = (status['id'] ?? '').toString();
          final text = htmlToPlainText((status['text'] ?? '').toString());
          final rawTitle = (status['title'] ?? '').toString().trim();
          if (id.isEmpty || (text.isEmpty && rawTitle.isEmpty)) continue;
          final link =
              (status['url'] ??
                      'https://www.douban.com/people/$numericId/status/$id/')
                  .toString();
          final authorMap = status['author'];
          final author = authorMap is Map
              ? (authorMap['name'] ?? user.name ?? '').toString()
              : (user.name ?? '');
          items.add(
            FeedItem(
              title: rawTitle.isNotEmpty ? rawTitle : snippet(text, 120),
              link: link,
              author: author,
              content: text,
              guid: id,
              publishedAt: parseDoubanTime(status['create_time']?.toString()),
            ),
          );
        }
        if (rawItems.length < 20) break;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      return FetchResult(
        route: route,
        source: 'local',
        ok: true,
        items: items,
        feedTitle: user.name ?? '',
        meta: {'numericId': numericId, 'statusCount': items.length},
      );
    } catch (error) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '豆瓣抓取失败：$error',
      );
    }
  }

  Future<String?> fetchProfileName(String username) async {
    try {
      final user = await _fetchUser(username);
      return user.name;
    } catch (_) {
      return null;
    }
  }
}

DateTime? parseDoubanTime(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final text = raw.trim();
  final normalized = text.contains('T') ? text : text.replaceFirst(' ', 'T');
  final withZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(normalized)
      ? normalized
      : '$normalized+08:00';
  return DateTime.tryParse(withZone);
}
