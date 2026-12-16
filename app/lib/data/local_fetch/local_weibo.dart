import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Size;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:http/http.dart' as http_pkg;

import '../../core/cookie_utils.dart';
import '../../core/profile_url.dart';
import '../../core/weibo_search.dart';
import 'local_http.dart';
import 'local_models.dart';

class WeiboClient {
  WeiboClient({
    required this.http,
    required this.cookie,
    this.preferWebView = false,
  });

  final DirectHttp http;
  final String cookie;
  final bool preferWebView;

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
    if (preferWebView) {
      final webResult = await _fetchViaWebView(uid);
      if (webResult != null) return webResult;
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

  Future<FetchResult?> _fetchViaWebView(String uid) async {
    const route = 'weibo/statuses';
    try {
      final pairs = parseCookieHeader(cookie);
      final manager = CookieManager.instance();
      for (final url in [
        'https://m.weibo.cn/',
        'https://weibo.com/',
        'https://passport.weibo.com/',
      ]) {
        final domain = url.contains('weibo.cn') ? '.weibo.cn' : '.weibo.com';
        for (final pair in pairs.entries) {
          try {
            await manager.setCookie(
              url: WebUri(url),
              name: pair.key,
              value: pair.value,
              path: '/',
              domain: domain,
            );
          } catch (_) {}
        }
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
          source: _webViewTimelineJs,
        );
        if (raw is String && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final items = decoded['items'];
            if (items is List && items.isNotEmpty) {
              done = true;
              if (!completer.isCompleted) {
                completer.complete(Map<String, dynamic>.from(decoded));
              }
            }
          }
        }
      } catch (_) {}
      busy = false;
    }

    try {
      webView = HeadlessInAppWebView(
        initialSize: const Size(390, 844),
        initialUrlRequest: URLRequest(url: WebUri('https://m.weibo.cn/u/$uid')),
        initialSettings: InAppWebViewSettings(
          userAgent: weiboMobileUserAgent,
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
      poll = Timer.periodic(const Duration(milliseconds: 700), (_) async {
        final controller = webView?.webViewController;
        if (controller != null) await inspect(controller);
      });
      var payload = await completer.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => null,
      );
      if (payload == null) {
        final controller = webView.webViewController;
        if (controller != null) {
          try {
            final raw = await controller.evaluateJavascript(
              source: _webViewTimelineJs,
            );
            if (raw is String && raw.isNotEmpty) {
              final decoded = jsonDecode(raw);
              if (decoded is Map) {
                payload = Map<String, dynamic>.from(decoded);
              }
            }
          } catch (_) {}
        }
      }
      if (payload == null) {
        return null; // WebView unsupported: fall back to API.
      }
      final pageUrl = payload['url']?.toString() ?? '';
      final title = payload['title']?.toString() ?? '';
      final rawItems = payload['items'] is List
          ? List<dynamic>.from(payload['items'] as List)
          : const <dynamic>[];
      final lowerUrl = pageUrl.toLowerCase();
      final lowerTitle = title.toLowerCase();
      final loginPage =
          lowerUrl.contains('passport') ||
          lowerUrl.contains('visitor') ||
          lowerUrl.contains('login') ||
          lowerTitle.contains('visitor') ||
          title.contains('登录');
      if (rawItems.isEmpty && loginPage) {
        return FetchResult(
          route: route,
          source: 'webview',
          ok: false,
          items: const [],
          error: '微博登录已失效，请在「设置 → 抓取凭证」重新登录。',
          meta: {'pageUrl': pageUrl},
        );
      }
      final items = <FeedItem>[];
      final seen = <String>{};
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString() ?? '';
        if (id.isEmpty || !seen.add(id)) continue;
        var text = htmlToPlainText(raw['text']?.toString() ?? '');
        final images = <String>[];
        final imageSeen = <String>{};
        final rawImages = raw['images'];
        if (rawImages is List) {
          for (final image in rawImages) {
            var url = image?.toString().trim() ?? '';
            if (url.isEmpty || url.startsWith('data:')) continue;
            if (url.startsWith('//')) url = 'https:$url';
            if (url.startsWith('http://')) {
              url = 'https://${url.substring('http://'.length)}';
            }
            if (url.startsWith('https://') && imageSeen.add(url)) {
              images.add(url);
            }
          }
        }
        text = text.trim();
        if (text.isEmpty && images.isEmpty) continue;
        final displayText = text.isEmpty ? '[图片]' : text;
        final imagesHtml = images.map((url) => '<img src="$url">').join();
        items.add(
          FeedItem(
            title: snippet(displayText, 120),
            link: 'https://m.weibo.cn/detail/$id',
            author: raw['author']?.toString() ?? '',
            content: imagesHtml.isEmpty
                ? displayText
                : '$displayText$imagesHtml',
            guid: id,
            publishedAt: parseWeiboTime(raw['created_at']?.toString()),
          ),
        );
      }
      return FetchResult(
        route: route,
        source: 'webview',
        ok: true,
        items: items,
        meta: {'pageUrl': pageUrl, 'itemCount': items.length},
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

const String _webViewTimelineJs = r'''
(function() {
  try {
    var out = [];
    var seen = {};
    function addImages(target, m) {
      function add(u) {
        if (!u) return;
        u = String(u).trim();
        if (!u) return;
        if (u.indexOf("//") === 0) u = "https:" + u;
        if (u.indexOf("http://") === 0) u = "https://" + u.substring(7);
        if (u.indexOf("https://") !== 0) return;
        target.push(u);
      }
      function collect(raw) {
        if (!raw) return;
        if (Array.isArray(raw)) {
          for (var i = 0; i < raw.length; i++) collect(raw[i]);
          return;
        }
        if (typeof raw !== "object") return;
        var large = raw.large || raw.largest || raw.large_pic || raw.big;
        if (large && typeof large === "object" && large.url) add(large.url);
        else if (typeof large === "string") add(large);
        if (raw.url) add(raw.url);
        else if (raw.pic_url) add(raw.pic_url);
        else if (raw.src) add(raw.src);
        var info = raw.infoList || raw.info_list;
        if (info) collect(info);
      }
      collect(m.pics);
      if (m.page_info && m.page_info.page_pic) collect(m.page_info.page_pic);
    }
    function addMblog(m) {
      if (!m || typeof m !== "object") return;
      var id = String(m.id || m.mid || m.idstr || "");
      if (!id || seen[id]) return;
      var user = m.user || {};
      var author = user.screen_name || m.author || "";
      var images = [];
      addImages(images, m);
      var text = String(m.text || m.content || m.content_text || "");
      if (!text && images.length === 0) return;
      seen[id] = 1;
      out.push({
        id: id,
        text: text,
        created_at: String(m.created_at || m.created || ""),
        author: String(author),
        images: images
      });
    }
    function walk(x, d) {
      if (!x || d > 8) return;
      if (Array.isArray(x)) {
        for (var i = 0; i < x.length; i++) walk(x[i], d + 1);
        return;
      }
      if (typeof x !== "object") return;
      if (x.mblog && typeof x.mblog === "object") { addMblog(x.mblog); return; }
      if (x.id && (x.text !== undefined || x.content !== undefined) &&
          (x.user || x.created_at || x.created)) {
        addMblog(x);
        return;
      }
      for (var k in x) {
        if (k === "notes" || k === "comments" || k === "__proto__") continue;
        walk(x[k], d + 1);
      }
    }
    try { if (typeof $render_data !== "undefined") walk($render_data, 0); } catch (e) {}
    try { if (window.__render_data) walk(window.__render_data, 0); } catch (e) {}
    try { if (window.__INITIAL_STATE__) walk(window.__INITIAL_STATE__, 0); } catch (e) {}
    try { if (window.render_data) walk(window.render_data, 0); } catch (e) {}

    if (out.length === 0) {
      var anchors = document.querySelectorAll('a[href*="/detail/"],a[href*="/status/"]');
      for (var i = 0; i < anchors.length; i++) {
        var a = anchors[i];
        var href = a.getAttribute("href") || "";
        var m = href.match(/\/(?:detail|status)\/([A-Za-z0-9]+)/);
        if (!m) continue;
        var id = m[1];
        if (seen[id]) continue;
        var box = a;
        for (var d = 0; d < 8 && box.parentElement; d++) {
          var candidate = box.parentElement;
          var length = (candidate.innerText || "").length;
          if (length > 30) { box = candidate; break; }
          box = candidate;
        }
        var textEl = box.querySelector(".weibo-text, .txt, .text, p");
        var text = textEl ? (textEl.innerText || "") : (box.innerText || "");
        var authorEl = box.querySelector('a[href*="/u/"]');
        var author = authorEl ? (authorEl.innerText || "").trim() : "";
        var images = [];
        var imgs = box.querySelectorAll("img");
        for (var j = 0; j < imgs.length; j++) {
          var src = imgs[j].getAttribute("src") || imgs[j].getAttribute("data-src") || "";
          if (src.indexOf("sinaimg.cn") < 0) continue;
          if (src.indexOf("avatar") >= 0 || src.indexOf("tvax") >= 0 || src.indexOf("crop") >= 0) continue;
          images.push(src);
        }
        var timeEl = box.querySelector("time, .time, .m-text-cut");
        var timeText = timeEl ? (timeEl.innerText || "").trim() : "";
        if (!text && images.length === 0) continue;
        seen[id] = 1;
        out.push({
          id: id,
          text: text,
          created_at: timeText,
          author: author,
          images: images
        });
      }
    }
    return JSON.stringify({
      url: window.location.href,
      title: document.title || "",
      items: out
    });
  } catch (e) { return ""; }
})()
''';
