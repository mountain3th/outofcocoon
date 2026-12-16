import 'dart:convert';

import '../../core/cookie_utils.dart';
import '../../core/profile_url.dart';
import 'local_http.dart';
import 'local_models.dart';

class XiaohongshuClient {
  XiaohongshuClient({required this.http, required this.cookie});

  final DirectHttp http;
  final String cookie;

  Map<String, String> get _headers => {
    'User-Agent': cookieScraperUserAgent,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
    'Accept-Language': 'zh-CN,zh;q=0.9',
    'Referer': 'https://www.xiaohongshu.com/',
    if (cookie.trim().isNotEmpty) 'Cookie': cookie,
  };

  Future<Map<String, dynamic>?> _fetchInitialState(String userId) async {
    final url = 'https://www.xiaohongshu.com/user/profile/$userId';
    final response = await http.get(url, headers: _headers);
    if (response.status != 200) return null;
    final match = RegExp(
      r'window\.__INITIAL_STATE__\s*=\s*(\{.*?\})\s*;?\s*</script>',
      dotAll: true,
    ).firstMatch(response.body);
    if (match == null) return null;
    final raw = (match.group(1) ?? '').replaceAll(
      RegExp(r'\bundefined\b'),
      'null',
    );
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  dynamic _unwrap(dynamic value) {
    var current = value;
    for (var i = 0; i < 3; i++) {
      if (current is Map &&
          current.containsKey('_rawValue') &&
          current['_rawValue'] != null) {
        current = current['_rawValue'];
      } else if (current is Map &&
          current.containsKey('_value') &&
          current['_value'] != null) {
        current = current['_value'];
      } else {
        break;
      }
    }
    return current;
  }

  Map<String, dynamic>? _userPageData(Map<String, dynamic> state) {
    final user = _unwrap(state['user']);
    if (user is! Map) return null;
    final page = _unwrap(user['userPageData']);
    if (page is Map) return Map<String, dynamic>.from(page);
    return null;
  }

  String? _nickname(Map<String, dynamic>? page) {
    if (page == null) return null;
    for (final key in ['nickname', 'name', 'userName']) {
      final value = page[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    final basic = page['basicInfo'];
    if (basic is Map) {
      for (final key in ['nickname', 'name']) {
        final value = basic[key]?.toString().trim();
        if (value != null && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  Future<FetchResult> fetchUserNotes(String userId) async {
    const route = 'xiaohongshu/notes';
    if (!isXiaohongshuUserId(userId)) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '小红书号需要先解析成主页 ID，请重新添加该订阅并填写小红书号或主页链接。',
      );
    }
    if (!hasXiaohongshuSessionCookie(cookie)) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '小红书需要先在「设置 → 抓取凭证」登录。',
      );
    }
    try {
      final state = await _fetchInitialState(userId);
      if (state == null) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: [],
          error: '小红书主页解析失败，请在「设置 → 抓取凭证」重新登录。',
        );
      }
      final user = _unwrap(state['user']);
      final page = _userPageData(state);
      final nickname = _nickname(page);
      if (user is! Map || page == null) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: [],
          error: '未获取到小红书用户数据，请确认用户 ID 并在「设置 → 抓取凭证」重新登录。',
        );
      }
      final notes = _unwrap(user['notes']);
      final rawNotes = <Map<dynamic, dynamic>>[];
      _collectNoteMaps(notes, rawNotes);
      final items = <FeedItem>[];
      final seen = <String>{};
      for (final rawNote in rawNotes) {
        final item = _noteToFeedItem(rawNote, nickname);
        if (item == null) continue;
        if (!seen.add(item.guid)) continue;
        items.add(item);
      }
      return FetchResult(
        route: route,
        source: 'local',
        ok: true,
        items: items,
        feedTitle: nickname ?? '',
        meta: {'userId': userId, 'noteCount': items.length},
      );
    } catch (error) {
      return FetchResult(
        route: route,
        source: 'local',
        ok: false,
        items: const [],
        error: '小红书抓取失败：$error',
      );
    }
  }

  void _collectNoteMaps(dynamic node, List<Map<dynamic, dynamic>> out) {
    if (node is List) {
      for (final child in node) {
        _collectNoteMaps(child, out);
      }
      return;
    }
    if (node is! Map) return;
    final card = _unwrap(node['noteCard']) ?? _unwrap(node['note_card']);
    if (card is Map && !card.containsKey('noteCard')) {
      out.add({...node, 'noteCard': card});
      return;
    }
    if ((node['noteId'] != null || node['id'] != null) &&
        (node['displayTitle'] != null ||
            node['desc'] != null ||
            node['title'] != null)) {
      out.add({'noteCard': node});
      return;
    }
    for (final value in node.values) {
      _collectNoteMaps(value, out);
    }
  }

  FeedItem? _noteToFeedItem(Map<dynamic, dynamic> note, String? nickname) {
    final card = _unwrap(note['noteCard']);
    if (card is! Map) return null;
    final id =
        note['id']?.toString() ??
        note['noteId']?.toString() ??
        card['noteId']?.toString() ??
        card['id']?.toString() ??
        '';
    if (id.isEmpty) return null;
    final title = (card['displayTitle'] ?? card['title'] ?? '')
        .toString()
        .trim();
    final desc = (card['desc'] ?? card['description'] ?? '').toString().trim();
    final text = title.isNotEmpty ? title : desc;
    if (text.isEmpty) return null;
    final user = _unwrap(card['user']);
    final author = user is Map
        ? (user['nickname'] ??
                  user['nickName'] ??
                  user['name'] ??
                  nickname ??
                  '')
              .toString()
        : (nickname ?? '');
    final rawTime = card['time'] ?? card['publishTime'] ?? note['time'];
    DateTime? publishedAt;
    if (rawTime is num) {
      final ms = rawTime.toInt();
      if (ms > 100000000000) {
        publishedAt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      } else if (ms > 1000000000) {
        publishedAt = DateTime.fromMillisecondsSinceEpoch(
          ms * 1000,
          isUtc: true,
        );
      }
    } else if (rawTime != null) {
      publishedAt = DateTime.tryParse(rawTime.toString());
    }
    return FeedItem(
      title: title.isNotEmpty ? title : snippet(desc, 100),
      link: 'https://www.xiaohongshu.com/explore/$id',
      author: author,
      content: desc.isNotEmpty ? desc : title,
      guid: id,
      publishedAt: publishedAt,
    );
  }

  Future<String?> fetchProfileName(String userId) async {
    if (!isXiaohongshuUserId(userId)) return null;
    if (cookie.trim().isEmpty) return null;
    try {
      final state = await _fetchInitialState(userId);
      return _nickname(_userPageData(state ?? const {}));
    } catch (_) {
      return null;
    }
  }
}
