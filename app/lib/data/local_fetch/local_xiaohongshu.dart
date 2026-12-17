import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Size;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/cookie_utils.dart';
import '../../core/profile_url.dart';
import '../../core/xiaohongshu_search.dart';
import 'local_http.dart';
import 'local_models.dart';

class XiaohongshuClient {
  XiaohongshuClient({
    required this.http,
    required this.cookie,
    this.allowWebViewFallback = true,
  });

  final DirectHttp http;
  final String cookie;
  final bool allowWebViewFallback;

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
      final value = sanitizeXiaohongshuNickname(page[key]?.toString());
      if (value.isNotEmpty) return value;
    }
    final basic = page['basicInfo'];
    if (basic is Map) {
      for (final key in ['nickname', 'name']) {
        final value = sanitizeXiaohongshuNickname(basic[key]?.toString());
        if (value.isNotEmpty) return value;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _fetchInitialStateViaWebView(
    String userId,
  ) async {
    if (!allowWebViewFallback) return null;
    try {
      final cookies = parseCookieHeader(cookie);
      final manager = CookieManager.instance();
      for (final entry in cookies.entries) {
        try {
          await manager.setCookie(
            url: WebUri('https://www.xiaohongshu.com/'),
            name: entry.key,
            value: entry.value,
            path: '/',
            domain: '.xiaohongshu.com',
          );
        } catch (_) {}
      }
    } catch (_) {}
    final completer = Completer<Map<String, dynamic>?>();
    HeadlessInAppWebView? webView;
    Timer? poll;
    var busy = false;
    var done = false;
    Future<void> inspect(InAppWebViewController controller) async {
      if (busy || done) return;
      busy = true;
      try {
        final raw = await controller.evaluateJavascript(
          source: _webViewStateJs,
        );
        if (raw is String && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map && decoded['user'] is Map) {
            final state = Map<String, dynamic>.from(decoded);
            final user = Map<String, dynamic>.from(state['user'] as Map);
            final wrapped = <String, dynamic>{
              'user': {
                'userPageData': user['userPageData'],
                'notes': user['notes'] ?? const [],
              },
            };
            final page = _userPageData(wrapped);
            if (page != null && page.isNotEmpty) {
              done = true;
              if (!completer.isCompleted) completer.complete(wrapped);
            }
          }
        }
      } catch (_) {}
      busy = false;
    }

    try {
      webView = HeadlessInAppWebView(
        initialSize: const Size(390, 844),
        initialUrlRequest: URLRequest(
          url: WebUri('https://www.xiaohongshu.com/user/profile/$userId'),
        ),
        initialSettings: InAppWebViewSettings(
          userAgent: cookieScraperUserAgent,
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          thirdPartyCookiesEnabled: true,
        ),
        onLoadStop: (controller, url) {
          inspect(controller);
        },
      );
      await webView.run();
      poll = Timer.periodic(const Duration(milliseconds: 600), (_) async {
        final controller = webView?.webViewController;
        if (controller != null) await inspect(controller);
      });
      return await completer.future.timeout(
        const Duration(seconds: 14),
        onTimeout: () => null,
      );
    } catch (_) {
      return null;
    } finally {
      poll?.cancel();
      try {
        await webView?.dispose();
      } catch (_) {}
    }
  }

  Future<
    ({
      Map<String, dynamic>? state,
      Map<String, dynamic>? page,
      List<Map<dynamic, dynamic>> rawNotes,
    })
  >
  _loadUserState(String userId) async {
    var state = await _fetchInitialState(userId);
    var page = state == null ? null : _userPageData(state);
    var rawNotes = <Map<dynamic, dynamic>>[];
    void collectNotes() {
      rawNotes = <Map<dynamic, dynamic>>[];
      if (state == null) return;
      final user = _unwrap(state['user']);
      if (user is Map) {
        _collectNoteMaps(_unwrap(user['notes']), rawNotes);
      }
    }

    collectNotes();
    final needsFallback =
        state == null || page == null || page.isEmpty || rawNotes.isEmpty;
    if (needsFallback && allowWebViewFallback) {
      final webState = await _fetchInitialStateViaWebView(userId);
      if (webState != null) {
        state = webState;
        page = _userPageData(webState);
        collectNotes();
      }
    }
    return (state: state, page: page, rawNotes: rawNotes);
  }

  /// Returns true when the saved XHS cookie is logged in, false when the
  /// session is expired, or null when the check could not be determined.
  Future<bool?> validateSession() async {
    if (!hasXiaohongshuSessionCookie(cookie)) return false;
    try {
      final response = await http.get(
        'https://www.xiaohongshu.com/explore',
        headers: _headers,
      );
      if (response.status == 401 || response.status == 403) return false;
      if (response.status != 200) return null;
      final body = response.body;
      final userMatch = RegExp(
        r'"user"\s*:\s*\{[^{}]*?"loggedIn"\s*:\s*(true|false)',
      ).firstMatch(body);
      if (userMatch != null) return userMatch.group(1) == 'true';
      final anyMatch = RegExp(r'"loggedIn"\s*:\s*(true|false)')
          .firstMatch(body);
      if (anyMatch != null) return anyMatch.group(1) == 'true';
      return null;
    } catch (_) {
      return null;
    }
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
      final loaded = await _loadUserState(userId);
      final page = loaded.page;
      final rawNotes = loaded.rawNotes;
      final nickname = _nickname(page);
      if (loaded.state == null) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          error: '小红书主页解析失败，请在「设置 → 抓取凭证」重新登录后重试。',
        );
      }
      if (page == null || page.isEmpty) {
        return FetchResult(
          route: route,
          source: 'local',
          ok: false,
          items: const [],
          error: '未获取到小红书用户数据，请确认用户 ID 并在「设置 → 抓取凭证」重新登录。',
        );
      }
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

  List<String> _extractNoteImages(
    Map<dynamic, dynamic> note,
    Map<dynamic, dynamic> card,
  ) {
    final out = <String>[];
    final seen = <String>{};
    void addUrl(dynamic raw) {
      var url = raw?.toString().trim() ?? '';
      if (url.isEmpty || url.startsWith('data:')) return;
      if (url.startsWith('//')) url = 'https:$url';
      if (url.startsWith('http://')) {
        url = 'https://${url.substring('http://'.length)}';
      }
      if (!url.startsWith('https://')) return;
      if (seen.add(url)) out.add(url);
    }

    void addFrom(dynamic raw) {
      final value = _unwrap(raw);
      if (value is String) {
        addUrl(value);
        return;
      }
      if (value is! Map) return;
      for (final key in [
        'urlDefault',
        'url_default',
        'url',
        'urlPre',
        'url_pre',
        'cover',
        'src',
      ]) {
        final candidate = value[key];
        if (candidate is String && candidate.trim().isNotEmpty) {
          addUrl(candidate);
          return;
        }
      }
      final infoList = _unwrap(value['infoList'] ?? value['info_list']);
      if (infoList is List) {
        for (final info in infoList) {
          final unwrapped = _unwrap(info);
          if (unwrapped is Map) {
            for (final key in ['url', 'urlDefault', 'urlPre']) {
              final candidate = unwrapped[key];
              if (candidate is String && candidate.trim().isNotEmpty) {
                addUrl(candidate);
                break;
              }
            }
          }
        }
      }
    }

    for (final source in [note, card]) {
      for (final key in ['imageList', 'image_list', 'images']) {
        final list = _unwrap(source[key]);
        if (list is List) {
          for (final item in list) {
            addFrom(item);
          }
        }
      }
      addFrom(source['cover'] ?? source['image']);
      final video = _unwrap(source['video']);
      if (video is Map) {
        addFrom(video['image'] ?? video['cover'] ?? video['firstFrame']);
        final image = _unwrap(video['image']);
        if (image is Map) addFrom(image);
      }
    }
    return out;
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
    final images = _extractNoteImages(note, card);
    final body = desc.isNotEmpty ? desc : title;
    final imagesHtml = images.map((url) => '<img src="$url">').join();
    return FeedItem(
      title: title.isNotEmpty ? title : snippet(desc, 100),
      link: 'https://www.xiaohongshu.com/explore/$id',
      author: author,
      content: imagesHtml.isEmpty ? body : '$body$imagesHtml',
      guid: id,
      publishedAt: publishedAt,
    );
  }

  Future<String?> fetchProfileName(String userId) async {
    if (!isXiaohongshuUserId(userId)) return null;
    if (cookie.trim().isEmpty) return null;
    try {
      final loaded = await _loadUserState(userId);
      return _nickname(loaded.page);
    } catch (_) {
      return null;
    }
  }
}

const String _webViewStateJs = r'''
(function() {
  try {
    var state = window.__INITIAL_STATE__;
    if (!state || !state.user) return "";
    function unwrap(v) {
      for (var i = 0; i < 5; i++) {
        if (v && typeof v === "object") {
          if (v.__v_isRef && "value" in v) { v = v.value; continue; }
          if (v._rawValue !== undefined && v._rawValue !== null) { v = v._rawValue; continue; }
          if (v._value !== undefined && v._value !== null) { v = v._value; continue; }
        }
        break;
      }
      return v;
    }
    var page = unwrap(state.user.userPageData);
    if (!page || typeof page !== "object") return "";
    function collectImages(root) {
      var out = [];
      var seen = {};
      function add(u) {
        if (!u) return;
        u = String(u).trim();
        if (u.indexOf("//") === 0) u = "https:" + u;
        if (u.indexOf("http://") === 0) u = "https://" + u.substring(7);
        if (u.indexOf("https://") !== 0) return;
        if (!seen[u]) { seen[u] = 1; out.push(u); }
      }
      function addObj(v) {
        v = unwrap(v);
        if (!v) return;
        if (typeof v === "string") { add(v); return; }
        if (Array.isArray(v)) { for (var i = 0; i < v.length; i++) addObj(v[i]); return; }
        if (typeof v !== "object") return;
        var keys = ["urlDefault", "url_default", "url", "urlPre", "url_pre", "src"];
        for (var i = 0; i < keys.length; i++) {
          var val = v[keys[i]];
          if (typeof val === "string" && val.length > 0) { add(val); return; }
        }
        if (typeof v.cover === "string" && v.cover.length > 0) { add(v.cover); return; }
        var info = unwrap(v.infoList || v.info_list);
        if (info) addObj(info);
      }
      addObj(root.imageList || root.image_list || root.images);
      addObj(root.cover || root.image);
      var video = unwrap(root.video);
      if (video) addObj(video.image || video.cover || video.firstFrame);
      return out;
    }
    function mergeUnique(a, b) {
      var out = a.slice();
      for (var i = 0; i < b.length; i++) { if (out.indexOf(b[i]) < 0) out.push(b[i]); }
      return out;
    }
    var notes = unwrap(state.user.notes);
    var cards = [];
    function walk(x, d) {
      if (!x || d > 7) return;
      if (Array.isArray(x)) { for (var i = 0; i < x.length; i++) walk(x[i], d + 1); return; }
      if (typeof x !== "object") return;
      var card = unwrap(x.noteCard || x.note_card);
      if (card && typeof card === "object") {
        var cu = unwrap(card.user) || {};
        var images = mergeUnique(collectImages(card), collectImages(x));
        cards.push({id: x.id || x.noteId || card.noteId || card.id || "", noteCard: {
          noteId: x.id || x.noteId || card.noteId || card.id || "",
          displayTitle: card.displayTitle || card.title || "",
          desc: card.desc || card.description || "",
          time: card.time || card.publishTime || null,
          imageList: images,
          user: {nickname: cu.nickname || cu.nickName || cu.name || ""}
        }});
        return;
      }
      if ((x.noteId || x.id) && (x.displayTitle || x.desc || x.title)) {
        var xu = unwrap(x.user) || {};
        cards.push({id: x.noteId || x.id, noteCard: {
          noteId: x.noteId || x.id,
          displayTitle: x.displayTitle || x.title || "",
          desc: x.desc || "",
          time: x.time || x.publishTime || null,
          imageList: collectImages(x),
          user: {nickname: xu.nickname || xu.nickName || xu.name || ""}
        }});
        return;
      }
      for (var k in x) {
        if (k === "__v_isRef" || k === "dep" || k === "__v_isReactive" || k === "__v_raw" || k === "__v_skip") continue;
        walk(x[k], d + 1);
      }
    }
    walk(notes, 0);
    return JSON.stringify({user: {userPageData: page, notes: cards}});
  } catch (e) { return ""; }
})()
''';
