// Direct Zhihu fetching for the spike: people/activities, answers, posts, pins.
//
// Mirrors the endpoints and signing logic used by the bundled RSSHub routes in
// the readhub-rsshub container. Zhihu's web API requires the x-zse-96
// signature and, for v3/v4 endpoints, usable browser cookies (d_c0 and
// __zse_ck). When ZHIHU_COOKIES is empty this client records the real failure
// instead of silently falling back to a browser.

import 'dart:convert';
import 'dart:math';

import 'local_crypto.dart';
import 'local_http.dart';
import 'local_models.dart';

const String zhihuUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.0.0 Safari/537.36';

const List<int> _xZseZk = [
  1170614578,
  1024848638,
  1413669199,
  -343334464,
  -766094290,
  -1373058082,
  -143119608,
  -297228157,
  1933479194,
  -971186181,
  -406453910,
  460404854,
  -547427574,
  -1891326262,
  -1679095901,
  2119585428,
  -2029270069,
  2035090028,
  -1521520070,
  -5587175,
  -77751101,
  -2094365853,
  -1243052806,
  1579901135,
  1321810770,
  456816404,
  -1391643889,
  -229302305,
  330002838,
  -788960546,
  363569021,
  -1947871109,
];

const List<int> _xZseZb = [
  20,
  223,
  245,
  7,
  248,
  2,
  194,
  209,
  87,
  6,
  227,
  253,
  240,
  128,
  222,
  91,
  237,
  9,
  125,
  157,
  230,
  93,
  252,
  205,
  90,
  79,
  144,
  199,
  159,
  197,
  186,
  167,
  39,
  37,
  156,
  198,
  38,
  42,
  43,
  168,
  217,
  153,
  15,
  103,
  80,
  189,
  71,
  191,
  97,
  84,
  247,
  95,
  36,
  69,
  14,
  35,
  12,
  171,
  28,
  114,
  178,
  148,
  86,
  182,
  32,
  83,
  158,
  109,
  22,
  255,
  94,
  238,
  151,
  85,
  77,
  124,
  254,
  18,
  4,
  26,
  123,
  176,
  232,
  193,
  131,
  172,
  143,
  142,
  150,
  30,
  10,
  146,
  162,
  62,
  224,
  218,
  196,
  229,
  1,
  192,
  213,
  27,
  110,
  56,
  231,
  180,
  138,
  107,
  242,
  187,
  54,
  120,
  19,
  44,
  117,
  228,
  215,
  203,
  53,
  239,
  251,
  127,
  81,
  11,
  133,
  96,
  204,
  132,
  41,
  115,
  73,
  55,
  249,
  147,
  102,
  48,
  122,
  145,
  106,
  118,
  74,
  190,
  29,
  16,
  174,
  5,
  177,
  129,
  63,
  113,
  99,
  31,
  161,
  76,
  246,
  34,
  211,
  13,
  60,
  68,
  207,
  160,
  65,
  111,
  82,
  165,
  67,
  169,
  225,
  57,
  112,
  244,
  155,
  51,
  236,
  200,
  233,
  58,
  61,
  47,
  100,
  137,
  185,
  64,
  17,
  70,
  234,
  163,
  219,
  108,
  170,
  166,
  59,
  149,
  52,
  105,
  24,
  212,
  78,
  173,
  45,
  0,
  116,
  226,
  119,
  136,
  206,
  135,
  175,
  195,
  25,
  92,
  121,
  208,
  126,
  139,
  3,
  75,
  141,
  21,
  130,
  98,
  241,
  40,
  154,
  66,
  184,
  49,
  181,
  46,
  243,
  88,
  101,
  183,
  8,
  23,
  72,
  188,
  104,
  179,
  210,
  134,
  250,
  201,
  164,
  89,
  216,
  202,
  220,
  50,
  221,
  152,
  140,
  33,
  235,
  214,
];

const String _xZseChars =
    '6fpLRqJO8M/c3jnYxFkUVC4ZIG12SiH=5v0mXDazWBTsuw7QetbKdoPyAl+hN9rgE';

int _u32(int v) => v & 0xFFFFFFFF;

int _signed32(int v) {
  final x = v & 0xFFFFFFFF;
  return x >= 0x80000000 ? x - 0x100000000 : x;
}

int _rotlSigned(int v, int n) =>
    _signed32(_u32((_u32(v) << n) | (_u32(v) >> (32 - n))));

void _arrSet(int e, List<int> t, int n) {
  final x = e & 0xFFFFFFFF;
  t[n] = (x >> 24) & 255;
  t[n + 1] = (x >> 16) & 255;
  t[n + 2] = (x >> 8) & 255;
  t[n + 3] = x & 255;
}

int _arrGet(List<int> e, int t) {
  final x =
      ((e[t] & 255) << 24) |
      ((e[t + 1] & 255) << 16) |
      ((e[t + 2] & 255) << 8) |
      (e[t + 3] & 255);
  return _signed32(x);
}

int _xZseC(int e) {
  final t = List<int>.filled(4, 0);
  final n = List<int>.filled(4, 0);
  _arrSet(e, t, 0);
  n[0] = _xZseZb[t[0]];
  n[1] = _xZseZb[t[1]];
  n[2] = _xZseZb[t[2]];
  n[3] = _xZseZb[t[3]];
  final r = _arrGet(n, 0);
  return _signed32(
    r ^
        _rotlSigned(r, 2) ^
        _rotlSigned(r, 10) ^
        _rotlSigned(r, 18) ^
        _rotlSigned(r, 24),
  );
}

List<int> _xZseR(List<int> e) {
  final t = List<int>.filled(16, 0);
  final n = List<int>.filled(36, 0);
  n[0] = _arrGet(e, 0);
  n[1] = _arrGet(e, 4);
  n[2] = _arrGet(e, 8);
  n[3] = _arrGet(e, 12);
  for (var i = 0; i < 32; i++) {
    final x = _xZseC(_signed32(n[i + 1] ^ n[i + 2] ^ n[i + 3] ^ _xZseZk[i]));
    n[i + 4] = _signed32(n[i] ^ x);
  }
  _arrSet(n[35], t, 0);
  _arrSet(n[34], t, 4);
  _arrSet(n[33], t, 8);
  _arrSet(n[32], t, 12);
  return t;
}

List<int> _xZseX(List<int> e, List<int> t) {
  final n = <int>[];
  var remaining = e.length;
  var i = 0;
  var key = t;
  while (remaining > 0) {
    final r = List<int>.filled(16, 0);
    for (var a = 0; a < 16; a++) {
      final idx = 16 * i + a;
      final v = idx < e.length ? e[idx] : 0;
      r[a] = v ^ key[a];
    }
    key = _xZseR(r);
    n.addAll(key);
    remaining -= 16;
    i++;
  }
  return n;
}

List<int> _xZseF(String e, {int? firstRandom}) {
  final t = <int>[];
  for (final c in e.codeUnits) {
    t.add(c);
  }
  t.insert(0, 0);
  t.insert(0, firstRandom ?? (Random().nextDouble() * 127).floor());
  for (var i = 0; i < 15; i++) {
    t.add(14);
  }
  final n = t.sublist(0, 16);
  const r = [
    48,
    53,
    57,
    48,
    53,
    51,
    102,
    55,
    100,
    49,
    53,
    101,
    48,
    49,
    100,
    55,
  ];
  final i = List<int>.filled(16, 0);
  for (var a = 0; a < 16; a++) {
    i[a] = n[a] ^ r[a] ^ 42;
  }
  final a = _xZseR(i);
  final o = t.sublist(16, 48);
  final s = _xZseX(o, a);
  return [...a, ...s];
}

String _xZseD(int e) {
  var t = '';
  for (final n in const [0, 6, 12, 18]) {
    final r = (e >> n) & 63;
    t += _xZseChars[r];
  }
  return t;
}

String _xZseP(String e, {int? firstRandom}) {
  final t = _xZseF(e, firstRandom: firstRandom);
  var n = 0;
  var r = '';
  for (var idx = 0; idx < t.length; idx++) {
    final i = t[t.length - idx - 1];
    final a = idx % 4;
    final o = idx % 3;
    final s = _u32((i ^ ((58 >> (8 * a)) & 255)) << (8 * o));
    n = _u32(n | s);
    if (o == 2) {
      r += _xZseD(n);
      n = 0;
    }
  }
  return r;
}

/// Mirrors RSSHub's `m(path, d_c0)` header helper -> x-zse-96 value.
String zhihuXZse96(String pathWithQuery, String dC0, {int? firstRandom}) {
  final md5 = md5Hex('101_3_3.0+$pathWithQuery+$dC0');
  return '2.0_${_xZseP(md5, firstRandom: firstRandom)}';
}

String _sanitizeZhihuHtml(String html) {
  var s = html
      .replaceAll(
        RegExp(
          r'<(script|style)\b[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .replaceAll(
        RegExp(r'''\son\w+\s*=\s*(?:"[^"]*"|'[^']*')''', caseSensitive: false),
        '',
      );
  return s.trim();
}

String _pinDescription(
  Map<String, dynamic> target, {
  required bool activitiesStyle,
  String? prefix,
}) {
  final content = target['content'];
  if (content is! List) return prefix ?? '';
  final buf = StringBuffer(prefix ?? '');
  for (final raw in content) {
    if (raw is! Map) continue;
    final c = Map<String, dynamic>.from(raw);
    final type = c['type']?.toString() ?? '';
    switch (type) {
      case 'text':
        final text = c['content'] ?? c['own_text'] ?? '';
        if (activitiesStyle) {
          buf.write('<p>$text</p>');
        } else {
          buf.write('<div>$text</div>');
        }
        break;
      case 'image':
        var url = c['url']?.toString() ?? '';
        if (activitiesStyle) url = url.replaceAll('xl', 'r');
        buf.write('<img src="$url" />');
        break;
      case 'link':
        final url = c['url']?.toString() ?? '';
        final title = c['title']?.toString() ?? '';
        final img = c['image_url']?.toString() ?? '';
        buf.write('<div><a href="$url">$title</a><br><img src="$img" /></div>');
        break;
      case 'link_card':
        final url = (c['url']?.toString() ?? '').split('?').first;
        buf.write('<p><a href="$url" target="_blank"></a></p>');
        break;
      case 'video':
        final playlist = c['playlist'];
        if (playlist is List && playlist.isNotEmpty) {
          final preferred = playlist.whereType<Map>().firstWhere(
            (p) => p['quality'] == 'hd',
            orElse: () => Map<String, dynamic>.from(playlist.last as Map),
          );
          final url = preferred['url'] ?? preferred['play_url'] ?? '';
          final width = preferred['width'] ?? '';
          final height = preferred['height'] ?? '';
          buf.write(
            '<p><video controls width="$width" height="$height" src="$url"></video></p>',
          );
        }
        break;
      default:
        break;
    }
  }
  return buf.toString();
}

class ZhihuFetchOutcome {
  ZhihuFetchOutcome({required this.result, required this.meta});
  final FetchResult result;
  final Map<String, dynamic> meta;
}

class ZhihuClient {
  ZhihuClient({required this.http, required this.cookiesRaw});

  final DirectHttp http;
  final String cookiesRaw;

  late final Map<String, String> _cookies = parseCookiePairs(cookiesRaw);

  bool get hasUsableCookiePair {
    final d = _cookies['d_c0'] ?? '';
    final z = _cookies['__zse_ck'] ?? '';
    return d.isNotEmpty && z.isNotEmpty;
  }

  String get cookieMode {
    if (hasUsableCookiePair) {
      return 'configured ZHIHU_COOKIES (d_c0 + __zse_ck)';
    }
    if (cookiesRaw.trim().isEmpty) return 'none (ZHIHU_COOKIES empty)';
    return 'partial ZHIHU_COOKIES (missing d_c0 or __zse_ck)';
  }

  Future<_ApiJson> _apiGetJson({
    required String pathWithQuery,
    required String referer,
    bool needsAuth = true,
  }) async {
    final meta = <String, dynamic>{
      'request': 'GET https://www.zhihu.com$pathWithQuery',
      'signed': needsAuth,
      'cookieMode': needsAuth ? cookieMode : 'none (public endpoint)',
      'headers': needsAuth
          ? [
              'User-Agent',
              'Referer',
              'Accept',
              'x-api-version: 3.0.91',
              'x-zse-96: 2.0_*',
              'x-app-za: OS=Web',
              'x-zse-93: 101_3_3.0',
              if (hasUsableCookiePair) 'Cookie: ZHIHU_COOKIES (redacted)',
            ]
          : ['User-Agent', 'Referer', 'Accept'],
    };
    final headers = <String, String>{
      'User-Agent': zhihuUserAgent,
      'Referer': referer,
      'Accept': 'application/json, text/plain, */*',
    };
    if (needsAuth) {
      if (!hasUsableCookiePair) {
        meta['cookieMode'] = cookieMode;
        return _ApiJson(
          null,
          false,
          null,
          '需要有效的知乎登录 Cookie（缺少 d_c0 或 __zse_ck），请到设置 → 抓取凭证重新登录知乎。',
          meta,
        );
      }
      final dC0 = _cookies['d_c0'] ?? '';
      headers['x-api-version'] = '3.0.91';
      headers['x-zse-96'] = zhihuXZse96(pathWithQuery, dC0);
      headers['x-app-za'] = 'OS=Web';
      headers['x-zse-93'] = '101_3_3.0';
      headers['Cookie'] = cookiesRaw;
    }

    try {
      final resp = await http.get(
        'https://www.zhihu.com$pathWithQuery',
        headers: headers,
      );
      meta['httpStatus'] = resp.status;
      meta['contentType'] = resp.headers['content-type'] ?? '';
      final body = resp.body;
      dynamic decoded;
      try {
        decoded = jsonDecode(body);
      } catch (_) {
        decoded = null;
      }
      if (resp.status >= 200 && resp.status < 300 && decoded != null) {
        return _ApiJson(resp.status, true, decoded, null, meta);
      }
      final error = _formatZhihuError(resp.status, body, decoded);
      meta['responseSnippet'] = snippet(body, 200);
      return _ApiJson(resp.status, false, decoded, error, meta);
    } catch (e) {
      return _ApiJson(null, false, null, e.toString(), meta);
    }
  }

  String _formatZhihuError(int status, String body, dynamic decoded) {
    if (decoded is Map) {
      final err = decoded['error'];
      if (err is Map) {
        final code = err['code'];
        final name = err['name'];
        final message = err['message'];
        return 'HTTP $status code=$code${name != null ? ' ($name)' : ''}: $message';
      }
      final msg = decoded['message'] ?? decoded['error'];
      if (msg != null) return 'HTTP $status: $msg';
    }
    final text = stripHtml(body);
    return 'HTTP $status: ${snippet(text.isEmpty ? body : text, 180)}';
  }

  /// Returns true when the saved cookie is logged in, false when the
  /// session is missing/expired, or null when the check itself failed
  /// (network error / unknown response).
  Future<bool?> validateSession() async {
    if (!hasUsableCookiePair) return false;
    final result = await _apiGetJson(
      pathWithQuery: '/api/v4/me',
      referer: 'https://www.zhihu.com/',
      needsAuth: true,
    );
    if (result.status == null) return null;
    if (result.status == 401 || result.status == 403) return false;
    if (result.status! >= 500) return null;
    final decoded = result.decoded;
    if (decoded is Map) {
      if (decoded['id'] != null ||
          decoded['url_token'] != null ||
          decoded['name'] != null) {
        return true;
      }
      if (decoded['error'] != null) return false;
    }
    if (!result.ok) return result.status == 400 ? false : null;
    return null;
  }

  // ---- pins -------------------------------------------------------------

  Future<ZhihuFetchOutcome> fetchPins(String id) async {
    final items = <FeedItem>[];
    final seenLinks = <String>{};
    final meta = <String, dynamic>{
      'request': 'GET https://api.zhihu.com/pins/$id/moments?limit=10&offset=*',
      'signed': false,
      'cookieMode': 'none (public endpoint)',
      'headers': ['User-Agent', 'Referer', 'Accept'],
    };
    int? firstStatus;
    var pagesFetched = 0;
    try {
      for (var page = 0; page < 4; page++) {
        final offset = page * 10;
        final url =
            'https://api.zhihu.com/pins/$id/moments?limit=10&offset=$offset';
        final resp = await http.get(
          url,
          headers: {
            'User-Agent': zhihuUserAgent,
            'Referer': 'https://www.zhihu.com/people/$id',
            'Accept': 'application/json, text/plain, */*',
          },
        );
        if (page == 0) {
          meta['httpStatus'] = resp.status;
          firstStatus = resp.status;
        }
        if (resp.status < 200 || resp.status >= 300) {
          if (page == 0) {
            meta['responseSnippet'] = snippet(resp.body, 200);
            return ZhihuFetchOutcome(
              result: FetchResult(
                route: 'zhihu/pins/$id',
                source: 'direct',
                ok: false,
                items: const [],
                httpStatus: resp.status,
                error: _formatZhihuError(
                  resp.status,
                  resp.body,
                  _tryJson(resp.body),
                ),
                meta: meta,
              ),
              meta: meta,
            );
          }
          meta['paginationStoppedAt'] = page + 1;
          break;
        }
        final decoded = jsonDecode(resp.body);
        if (decoded is! Map) {
          if (page == 0) {
            return ZhihuFetchOutcome(
              result: FetchResult(
                route: 'zhihu/pins/$id',
                source: 'direct',
                ok: false,
                items: const [],
                httpStatus: resp.status,
                error: 'unexpected pins response shape',
                meta: meta,
              ),
              meta: meta,
            );
          }
          break;
        }
        final data = decoded['data'];
        if (data is! List || data.isEmpty) break;
        pagesFetched++;
        for (final raw in data) {
          if (raw is! Map) continue;
          final targetRaw = raw['target'] ?? raw;
          if (targetRaw is! Map) continue;
          final target = Map<String, dynamic>.from(targetRaw);
          final created = target['created'];
          final idValue = target['id']?.toString() ?? '';
          final link = idValue.isEmpty
              ? ''
              : 'https://www.zhihu.com/pin/$idValue';
          if (link.isEmpty || !seenLinks.add(link)) continue;
          final author = (target['author'] is Map)
              ? (target['author']['name']?.toString() ?? '')
              : '';
          var desc = _pinDescription(target, activitiesStyle: false);
          final origin = target['origin_pin'];
          if (origin is Map) {
            final originAuthor = origin['author'] is Map
                ? (origin['author']['name']?.toString() ?? '')
                : '';
            final prefix =
                '<a href="https://www.zhihu.com${origin['author'] is Map ? (origin['author']['url'] ?? '') : ''}">'
                '$originAuthor</a>：';
            desc +=
                ' <a href="https://www.zhihu.com/pin/${origin['id']}">转发原文</a>： '
                '${_pinDescription(Map<String, dynamic>.from(origin), activitiesStyle: false, prefix: prefix)}';
          }
          items.add(
            FeedItem(
              title: (target['excerpt_title']?.toString() ?? '').trim(),
              link: link,
              author: author,
              content: desc,
              publishedAt: created is num
                  ? DateTime.fromMillisecondsSinceEpoch(
                      (created * 1000).round(),
                      isUtc: true,
                    )
                  : null,
            ),
          );
        }
        final paging = _pagingFrom(decoded);
        if (_zhihuNextPath(paging) == null || data.length < 10) break;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      final firstName = items.isNotEmpty ? items.first.author : id;
      meta['pagesFetched'] = pagesFetched;
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/pins/$id',
          source: 'direct',
          ok: true,
          feedTitle: '$firstName的知乎想法',
          feedLink: 'https://www.zhihu.com/people/$id/pins',
          items: items,
          httpStatus: firstStatus,
          meta: meta,
        ),
        meta: meta,
      );
    } catch (e) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/pins/$id',
          source: 'direct',
          ok: false,
          items: const [],
          error: e.toString(),
          meta: meta,
        ),
        meta: meta,
      );
    }
  }

  // ---- activities -------------------------------------------------------

  Future<ZhihuFetchOutcome> fetchActivities(String id) async {
    final initialPath =
        '/api/v3/moments/$id/activities?limit=5&desktop=true&ws_qiangzhisafe=0';
    final profileUrl = 'https://www.zhihu.com/people/$id';
    final api = await _apiGetJson(
      pathWithQuery: initialPath,
      referer: profileUrl,
    );
    final meta = api.meta;
    if (!api.ok) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/activities/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: api.status,
          error: api.error,
          meta: meta,
        ),
        meta: meta,
      );
    }
    final decoded = api.decoded;
    final firstData = _extractDataList(decoded);
    if (firstData == null) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/activities/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: api.status,
          error:
              'unexpected activities response shape (${decoded.runtimeType})',
          meta: meta,
        ),
        meta: meta,
      );
    }
    final dataList = <dynamic>[...firstData];
    var paging = _pagingFrom(decoded);
    var pagesFetched = 1;
    while (pagesFetched < 4) {
      final nextPath = _zhihuNextPath(paging);
      if (nextPath == null) break;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final nextApi = await _apiGetJson(
        pathWithQuery: nextPath,
        referer: profileUrl,
      );
      if (!nextApi.ok) {
        meta['paginationStoppedAt'] = pagesFetched + 1;
        break;
      }
      final nextData = _extractDataList(nextApi.decoded);
      if (nextData == null || nextData.isEmpty) break;
      dataList.addAll(nextData);
      paging = _pagingFrom(nextApi.decoded);
      pagesFetched++;
    }
    if (paging != null) meta['paging'] = paging;
    meta['pagesFetched'] = pagesFetched;
    final items = <FeedItem>[];
    final seenLinks = <String>{};
    final skippedTypes = <String>[];
    String actorName = id;
    String actorHeadline = '';
    String actorAvatar = '';
    if (dataList.isNotEmpty && dataList.first is Map) {
      final actor = dataList.first['actor'];
      if (actor is Map) {
        actorName = actor['name']?.toString() ?? id;
        actorHeadline = (actor['headline'] ?? actor['description'] ?? '')
            .toString();
        actorAvatar = actor['avatar_url']?.toString() ?? '';
      }
    }
    for (final raw in dataList) {
      if (raw is! Map) continue;
      final activity = Map<String, dynamic>.from(raw);
      final targetRaw = activity['target'];
      if (targetRaw is! Map) continue;
      final target = Map<String, dynamic>.from(targetRaw);
      final type = target['type']?.toString() ?? '';
      String title = '';
      String author = '';
      String desc = '';
      String link = '';
      switch (type) {
        case 'answer':
          final question = target['question'] is Map
              ? target['question']
              : const {};
          title = question['title']?.toString() ?? '';
          author = target['author'] is Map
              ? (target['author']['name']?.toString() ?? '')
              : '';
          desc = _sanitizeZhihuHtml(target['content']?.toString() ?? '');
          link =
              'https://www.zhihu.com/question/${question['id']}/answer/${target['id']}';
          break;
        case 'article':
          title = target['title']?.toString() ?? '';
          author = target['author'] is Map
              ? (target['author']['name']?.toString() ?? '')
              : '';
          desc = _sanitizeZhihuHtml(target['content']?.toString() ?? '');
          link = 'https://zhuanlan.zhihu.com/p/${target['id']}';
          break;
        case 'pin':
          title = stripHtml(target['excerpt_title']?.toString() ?? '');
          author = target['author'] is Map
              ? (target['author']['name']?.toString() ?? '')
              : '';
          desc = _pinDescription(target, activitiesStyle: true);
          link = 'https://www.zhihu.com/pin/${target['id']}';
          break;
        case 'question':
          title = target['title']?.toString() ?? '';
          author = target['author'] is Map
              ? (target['author']['name']?.toString() ?? '')
              : '';
          desc = _sanitizeZhihuHtml(target['detail']?.toString() ?? '');
          link = 'https://www.zhihu.com/question/${target['id']}';
          break;
        case 'collection':
          title = target['title']?.toString() ?? '';
          link = 'https://www.zhihu.com/collection/${target['id']}';
          break;
        case 'column':
          title = target['title']?.toString() ?? '';
          desc =
              '<p>${target['intro'] ?? ''}</p><p><img src="${target['image_url'] ?? ''}"/></p>';
          link = 'https://zhuanlan.zhihu.com/${target['id']}';
          break;
        case 'topic':
          title = target['name']?.toString() ?? '';
          desc =
              '<p>${target['introduction'] ?? ''}</p><p>话题关注者人数：${target['followers_count'] ?? ''}</p>';
          link = 'https://www.zhihu.com/topic/${target['id']}';
          break;
        case 'live':
          title = target['subject']?.toString() ?? '';
          desc = (target['description']?.toString() ?? '').replaceAll(
            RegExp(r'\r?\n'),
            '<br>',
          );
          link = 'https://www.zhihu.com/lives/${target['id']}';
          break;
        case 'roundtable':
          title = target['name']?.toString() ?? '';
          desc = target['description']?.toString() ?? '';
          link = 'https://www.zhihu.com/roundtable/${target['id']}';
          break;
        default:
          skippedTypes.add(type);
          continue;
      }
      final action = activity['action_text']?.toString() ?? '';
      final created = activity['created_time'];
      if (link.isNotEmpty && !seenLinks.add(link)) continue;
      items.add(
        FeedItem(
          title: '$actorName$action: $title',
          link: link,
          author: author,
          content: desc,
          publishedAt: created is num
              ? DateTime.fromMillisecondsSinceEpoch(
                  (created * 1000).round(),
                  isUtc: true,
                )
              : null,
        ),
      );
    }
    if (skippedTypes.isNotEmpty) meta['skippedTypes'] = skippedTypes;
    meta['feedAvatar'] = actorAvatar;
    return ZhihuFetchOutcome(
      result: FetchResult(
        route: 'zhihu/activities/$id',
        source: 'direct',
        ok: true,
        feedTitle: '$actorName的知乎动态',
        feedLink: '$profileUrl/activities',
        feedDescription: actorHeadline,
        items: items,
        httpStatus: api.status,
        meta: meta,
      ),
      meta: meta,
    );
  }

  // ---- answers ----------------------------------------------------------

  Future<ZhihuFetchOutcome> fetchAnswers(String id) async {
    final initialPath =
        '/api/v4/members/$id/answers?limit=7&include=data%5B*%5D.is_normal,content';
    final profileUrl = 'https://www.zhihu.com/people/$id';
    final api = await _apiGetJson(
      pathWithQuery: initialPath,
      referer: profileUrl,
    );
    final meta = api.meta;
    if (!api.ok) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/answers/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: api.status,
          error: api.error,
          meta: meta,
        ),
        meta: meta,
      );
    }
    final decoded = api.decoded;
    final firstData = _extractDataList(decoded);
    if (firstData == null) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/answers/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: api.status,
          error: 'unexpected answers response shape (${decoded.runtimeType})',
          meta: meta,
        ),
        meta: meta,
      );
    }
    final dataList = <dynamic>[...firstData];
    var paging = _pagingFrom(decoded);
    var pagesFetched = 1;
    while (pagesFetched < 4) {
      final nextPath = _zhihuNextPath(paging);
      if (nextPath == null) break;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final nextApi = await _apiGetJson(
        pathWithQuery: nextPath,
        referer: profileUrl,
      );
      if (!nextApi.ok) {
        meta['paginationStoppedAt'] = pagesFetched + 1;
        break;
      }
      final nextData = _extractDataList(nextApi.decoded);
      if (nextData == null || nextData.isEmpty) break;
      dataList.addAll(nextData);
      paging = _pagingFrom(nextApi.decoded);
      pagesFetched++;
    }
    if (paging != null) meta['paging'] = paging;
    meta['pagesFetched'] = pagesFetched;
    final items = <FeedItem>[];
    final seenLinks = <String>{};
    for (final raw in dataList) {
      if (raw is! Map) continue;
      final answer = Map<String, dynamic>.from(raw);
      final question = answer['question'] is Map
          ? answer['question']
          : const {};
      final author = answer['author'] is Map
          ? (answer['author']['name']?.toString() ?? '')
          : '';
      final created = answer['created_time'];
      final link =
          'https://www.zhihu.com/question/${question['id']}/answer/${answer['id']}';
      if (!seenLinks.add(link)) continue;
      items.add(
        FeedItem(
          title: question['title']?.toString() ?? '',
          link: link,
          author: author,
          content: _sanitizeZhihuHtml(answer['content']?.toString() ?? ''),
          publishedAt: created is num
              ? DateTime.fromMillisecondsSinceEpoch(
                  (created * 1000).round(),
                  isUtc: true,
                )
              : null,
        ),
      );
    }
    final authorName = items.isNotEmpty ? items.first.author : id;
    return ZhihuFetchOutcome(
      result: FetchResult(
        route: 'zhihu/answers/$id',
        source: 'direct',
        ok: true,
        feedTitle: '$authorName的知乎回答',
        feedLink: '$profileUrl/answers',
        items: items,
        httpStatus: api.status,
        meta: meta,
      ),
      meta: meta,
    );
  }

  // ---- posts (articles) -------------------------------------------------

  Future<ZhihuFetchOutcome> fetchPosts(String id) async {
    final profileUrl = 'https://www.zhihu.com/people/$id';
    final profileApi = await _apiGetJson(
      pathWithQuery: '/api/v4/members/$id',
      referer: profileUrl,
    );
    final meta = <String, dynamic>{'profile': profileApi.meta};
    if (!profileApi.ok) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/posts/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: profileApi.status,
          error: 'profile request failed: ${profileApi.error}',
          meta: meta,
        ),
        meta: meta,
      );
    }
    final profile = profileApi.decoded is Map
        ? Map<String, dynamic>.from(profileApi.decoded as Map)
        : <String, dynamic>{};
    final include =
        'data[*].comment_count,suggest_edit,is_normal,thumbnail_extra_info,thumbnail,can_comment,comment_permission,admin_closed_comment,content,voteup_count,created,updated,upvoted_followees,voting,review_info,reaction_instruction,is_labeled,label_info;data[*].vessay_info;data[*].author.badge[?(type=best_answerer)].topics;data[*].author.vip_info;';
    final query = Uri(
      queryParameters: {
        'include': include,
        'offset': '0',
        'limit': '20',
        'sort_by': 'created',
      },
    ).query;
    final initialPath = '/api/v4/members/$id/articles?$query';
    final api = await _apiGetJson(
      pathWithQuery: initialPath,
      referer: profileUrl,
    );
    meta['articles'] = api.meta;
    if (!api.ok) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/posts/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: api.status,
          error: api.error,
          meta: meta,
        ),
        meta: meta,
      );
    }
    final decoded = api.decoded;
    final firstData = _extractDataList(decoded);
    if (firstData == null) {
      return ZhihuFetchOutcome(
        result: FetchResult(
          route: 'zhihu/posts/$id',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: api.status,
          error: 'unexpected articles response shape (${decoded.runtimeType})',
          meta: meta,
        ),
        meta: meta,
      );
    }
    final dataList = <dynamic>[...firstData];
    var paging = _pagingFrom(decoded);
    var pagesFetched = 1;
    while (pagesFetched < 3) {
      final nextPath = _zhihuNextPath(paging);
      if (nextPath == null) break;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final nextApi = await _apiGetJson(
        pathWithQuery: nextPath,
        referer: profileUrl,
      );
      if (!nextApi.ok) {
        meta['paginationStoppedAt'] = pagesFetched + 1;
        break;
      }
      final nextData = _extractDataList(nextApi.decoded);
      if (nextData == null || nextData.isEmpty) break;
      dataList.addAll(nextData);
      paging = _pagingFrom(nextApi.decoded);
      pagesFetched++;
    }
    if (paging != null) meta['paging'] = paging;
    meta['pagesFetched'] = pagesFetched;
    final items = <FeedItem>[];
    final seenLinks = <String>{};
    for (final raw in dataList) {
      if (raw is! Map) continue;
      final article = Map<String, dynamic>.from(raw);
      final author = article['author'] is Map
          ? (article['author']['name']?.toString() ?? '')
          : '';
      final created = article['created'];
      final link = 'https://zhuanlan.zhihu.com/p/${article['id']}';
      if (!seenLinks.add(link)) continue;
      items.add(
        FeedItem(
          title: article['title']?.toString() ?? '',
          link: link,
          author: author,
          content: _sanitizeZhihuHtml(article['content']?.toString() ?? ''),
          publishedAt: created is num
              ? DateTime.fromMillisecondsSinceEpoch(
                  (created * 1000).round(),
                  isUtc: true,
                )
              : null,
        ),
      );
    }
    final name = profile['name']?.toString() ?? id;
    return ZhihuFetchOutcome(
      result: FetchResult(
        route: 'zhihu/posts/$id',
        source: 'direct',
        ok: true,
        feedTitle: '$name 的知乎文章',
        feedLink: '$profileUrl/posts',
        feedDescription: profile['headline']?.toString() ?? '',
        items: items,
        httpStatus: api.status,
        meta: meta,
      ),
      meta: meta,
    );
  }

  /// Public profile lookup used when adding a subscription with an empty name.
  Future<String?> fetchProfileName(String id) async {
    final api = await _apiGetJson(
      pathWithQuery: '/api/v4/members/$id',
      referer: 'https://www.zhihu.com/people/$id',
    );
    if (!api.ok || api.decoded is! Map) return null;
    final name = api.decoded['name']?.toString().trim();
    return name == null || name.isEmpty ? null : name;
  }
}

List<dynamic>? _extractDataList(dynamic decoded) {
  if (decoded is List) return decoded;
  if (decoded is Map && decoded['data'] is List) {
    return List<dynamic>.from(decoded['data'] as List);
  }
  return null;
}

Map<String, dynamic>? _pagingFrom(dynamic decoded) {
  if (decoded is Map && decoded['paging'] is Map) {
    return Map<String, dynamic>.from(decoded['paging'] as Map);
  }
  return null;
}

String? _zhihuNextPath(Map<String, dynamic>? paging) {
  if (paging == null || paging['is_end'] == true) return null;
  final next = paging['next']?.toString() ?? '';
  if (next.isEmpty) return null;
  final uri = Uri.tryParse(next);
  if (uri == null) return null;
  return uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
}

dynamic _tryJson(String body) {
  try {
    return jsonDecode(body);
  } catch (_) {
    return null;
  }
}

class _ApiJson {
  _ApiJson(this.status, this.ok, this.decoded, this.error, this.meta);
  final int? status;
  final bool ok;
  final dynamic decoded;
  final String? error;
  final Map<String, dynamic> meta;
}

/// Known-answer test vector produced by the bundled RSSHub JS implementation
/// with a fixed first random byte.
void selfTestZhihuSignature() {
  const path =
      '/api/v3/moments/xiao-peng-61-47/activities?limit=5&desktop=true&ws_qiangzhisafe=0';
  const expected =
      '2.0_OSt2z6VXztXpmpvXkGb7b3odX+YPaaKIezx0CWY1WkFbURwxSbeTZ7Fjy0KTgwXA';
  final got = zhihuXZse96(path, 'abc', firstRandom: 42);
  if (got != expected) {
    throw StateError('zhihu x-zse-96 self-test failed: $got');
  }
}
