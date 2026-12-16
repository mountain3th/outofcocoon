// Direct Bilibili fetching for the spike: user/dynamic, user/video, user/article.
//
// Mirrors the bundled RSSHub routes: dynamic needs a logged-in cookie plus
// `dm_img_*` params (no WBI signature), video uses WBI signing, and article
// lists opus posts and fetches each article page for content + pub time.

import 'dart:convert';
import 'dart:math';

import 'local_crypto.dart';
import 'local_http.dart';
import 'local_models.dart';

const String bilibiliUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.0.0 Safari/537.36';

Map<String, dynamic> _asMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<dynamic> _asList(dynamic v) => v is List ? v : const [];

int? _asInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v);
  return null;
}

class _BiliJson {
  _BiliJson({this.status, this.decoded, this.body = '', this.error});
  final int? status;
  final dynamic decoded;
  final String body;
  final String? error;
}

class _WebTicket {
  _WebTicket({this.ticket, this.createdAt, this.ttl, this.imgUrl, this.subUrl});
  final String? ticket;
  final int? createdAt;
  final int? ttl;
  final String? imgUrl;
  final String? subUrl;
}

class BilibiliClient {
  BilibiliClient({
    required this.http,
    required this.configuredCookies,
    this.politeDelay = const Duration(milliseconds: 250),
  });

  final DirectHttp http;
  final Map<String, String> configuredCookies;
  final Duration politeDelay;

  final Random _random = Random();
  String? _cachedVisitorCookie;
  String? _wbiMixin;

  // ---- cookie / fingerprint helpers ------------------------------------

  String _randHexUpper(int length) {
    const chars = '0123456789ABCDEF';
    return List<String>.generate(
      length,
      (_) => chars[_random.nextInt(16)],
    ).join();
  }

  String _lsid() {
    final ms = DateTime.now().millisecondsSinceEpoch;
    return '${_randHexUpper(8)}_${ms.toRadixString(16).toUpperCase()}';
  }

  String _uuid() {
    final ms = DateTime.now().millisecondsSinceEpoch;
    final tail = (ms % 100000).toString().padLeft(5, '0');
    return '${_randHexUpper(8)}-${_randHexUpper(4)}-${_randHexUpper(4)}-'
        '${_randHexUpper(4)}-${_randHexUpper(12)}${tail}infoc';
  }

  String _refreshLsid(String cookie) {
    return cookie.replaceAllMapped(
      RegExp(r'b_lsid=[0-9A-F]+_[0-9A-F]+'),
      (_) => 'b_lsid=${_lsid()}',
    );
  }

  /// Prefer `BILIBILI_COOKIE_<uid>`; RSSHub itself treats the suffix as a label
  /// and can pick any configured cookie. Match RSSHub by falling back to the
  /// first configured cookie.
  String? _configuredCookie(String uid) {
    if (configuredCookies.isEmpty) return null;
    final raw = configuredCookies[uid] ?? configuredCookies.values.first;
    return _refreshLsid(raw);
  }

  String get _configuredCookieMode {
    if (configuredCookies.isEmpty) return 'none';
    final keys = configuredCookies.keys.toList()..sort();
    return 'configured BILIBILI_COOKIE_* keys=${keys.length} (redacted)';
  }

  Future<_WebTicket> _genWebTicket() async {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final hexsign = hmacSha256Hex(
      utf8.encode('XgwSnGZ1p'),
      utf8.encode('ts$ts'),
    );
    final url =
        'https://api.bilibili.com/bapis/bilibili.api.ticket.v1.Ticket/GenWebTicket'
        '?key_id=ec02&hexsign=$hexsign&context%5Bts%5D=$ts&csrf=';
    final resp = await http.post(
      url,
      headers: {
        'User-Agent': bilibiliUserAgent,
        'Referer': 'https://www.bilibili.com/',
        'Accept': 'application/json, text/plain, */*',
      },
    );
    if (resp.status < 200 || resp.status >= 300) {
      throw StateError('GenWebTicket HTTP ${resp.status}');
    }
    final json = _asMap(jsonDecode(resp.body));
    if (json['code'] != 0) {
      throw StateError(
        'GenWebTicket code=${json['code']} ${json['message'] ?? ''}',
      );
    }
    final data = _asMap(json['data']);
    final nav = _asMap(data['nav']);
    return _WebTicket(
      ticket: data['ticket']?.toString(),
      createdAt: _asInt(data['created_at']),
      ttl: _asInt(data['ttl']),
      imgUrl: nav['img']?.toString(),
      subUrl: nav['sub']?.toString(),
    );
  }

  Future<String?> _visitorCookie() async {
    if (_cachedVisitorCookie != null) return _cachedVisitorCookie;
    try {
      final resp = await http.get(
        'https://api.bilibili.com/x/frontend/finger/spi',
        headers: {
          'User-Agent': bilibiliUserAgent,
          'Referer': 'https://www.bilibili.com/',
          'Accept': 'application/json, text/plain, */*',
        },
      );
      if (resp.status < 200 || resp.status >= 300) return null;
      final body = _asMap(jsonDecode(resp.body));
      if (body['code'] != 0) return null;
      final data = _asMap(body['data']);
      final b3 = data['b_3']?.toString() ?? '';
      final b4 = data['b_4']?.toString() ?? '';
      if (b3.isEmpty) return null;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final parts = <String>[
        'buvid3=$b3',
        'buvid4=${Uri.encodeComponent(b4)}',
        'b_nut=$now',
        '_uuid=${_uuid()}',
        'b_lsid=${_lsid()}',
        'buvid_fp=${_randHexUpper(32).toLowerCase()}',
      ];
      try {
        final ticket = await _genWebTicket();
        if (ticket.ticket != null && ticket.ticket!.isNotEmpty) {
          final expires = (ticket.createdAt ?? now) + (ticket.ttl ?? 259200);
          parts.add('bili_ticket=${ticket.ticket}');
          parts.add('bili_ticket_expires=$expires');
        }
      } catch (_) {
        // Ticket is optional for a visitor cookie.
      }
      _cachedVisitorCookie = parts.join('; ');
    } catch (_) {
      _cachedVisitorCookie = null;
    }
    return _cachedVisitorCookie;
  }

  Future<String?> _cookieFor(String uid) async {
    return _configuredCookie(uid) ?? await _visitorCookie();
  }

  // ---- DM fingerprint params (from RSSHub's bilibili-utils) -------------

  static final String _noWebglB64 = base64
      .encode(utf8.encode('no webgl'))
      .substring(0, base64.encode(utf8.encode('no webgl')).length - 2);

  int _gaussian(double mean, double sd) {
    final u1 = max(_random.nextDouble(), 1e-12);
    final u2 = _random.nextDouble();
    final z = sqrt(-2 * log(u1)) * cos(2 * pi * u2);
    return (z * sd + mean).round();
  }

  String _dmImgList() {
    final t = max(_gaussian(1245, 5), 0);
    final n = max(_gaussian(1285, 5), 0);
    final ts = max(_gaussian(30, 5), 0);
    return jsonEncode([
      {
        'x': 3 * t + 2 * n,
        'y': 4 * t - 5 * n,
        'z': 0,
        'timestamp': ts,
        'type': 0,
      },
    ]);
  }

  static String _b64NoPad(String text) {
    final s = base64.encode(utf8.encode(text));
    return s.substring(0, s.length - 2);
  }

  List<int> _w(double e, double t) {
    final n = _random.nextInt(514);
    return [(3 * e + 2 * t + n).round(), (4 * e - 4 * t + 2 * n).round(), n];
  }

  List<int> _t(double e, double t) {
    final n = _random.nextInt(114);
    return [(2 * e + 2 * t + 3 * n).round(), (4 * e - t + n).round(), n];
  }

  String _dmImgInter() {
    final t = _t(274, 601);
    final n = _w(134, 30);
    final r = _t(332, 64);
    final i = _w(1101, 338);
    final a = _w(0, 0);
    final o = _t(1245, 1285);
    return jsonEncode({
      'ds': [
        {
          't': 2,
          'c': _b64NoPad('clearfix g-search search-container'),
          'p': [t[0], t[2], t[1]],
          's': [n[2], n[0], n[1]],
        },
        {
          't': 2,
          'c': _b64NoPad('wrapper'),
          'p': [r[0], r[2], r[1]],
          's': [i[2], i[0], i[1]],
        },
      ],
      'wh': o,
      'of': a,
    });
  }

  List<MapEntry<String, String>> _dmParams() => [
    MapEntry('dm_img_list', _dmImgList()),
    MapEntry('dm_img_str', _noWebglB64),
    MapEntry('dm_cover_img_str', _noWebglB64),
    MapEntry('dm_img_inter', _dmImgInter()),
  ];

  // ---- WBI --------------------------------------------------------------

  Future<String> _getWbiMixin(String uid) async {
    if (_wbiMixin != null) return _wbiMixin!;
    String? img;
    String? sub;
    try {
      final ticket = await _genWebTicket();
      img = ticket.imgUrl;
      sub = ticket.subUrl;
    } catch (_) {
      img = null;
      sub = null;
    }
    if (img == null || sub == null || img.isEmpty || sub.isEmpty) {
      final cookie = await _cookieFor(uid) ?? '';
      final resp = await http.get(
        'https://api.bilibili.com/x/web-interface/nav',
        headers: {
          'User-Agent': bilibiliUserAgent,
          'Referer': 'https://www.bilibili.com/',
          'Accept': 'application/json, text/plain, */*',
          if (cookie.isNotEmpty) 'Cookie': cookie,
        },
      );
      if (resp.status < 200 || resp.status >= 300) {
        throw StateError('WBI keys: nav HTTP ${resp.status}');
      }
      final body = _asMap(jsonDecode(resp.body));
      final wbi = _asMap(_asMap(body['data'])['wbi_img']);
      img = wbi['img_url']?.toString();
      sub = wbi['sub_url']?.toString();
    }
    if (img == null || sub == null || img.isEmpty || sub.isEmpty) {
      throw StateError('WBI keys unavailable');
    }
    final imgKey = img.split('/').last.split('.').first;
    final subKey = sub.split('/').last.split('.').first;
    final raw = imgKey + subKey;
    const table = [
      46,
      47,
      18,
      2,
      53,
      8,
      23,
      32,
      15,
      50,
      10,
      31,
      58,
      3,
      45,
      35,
      27,
      43,
      5,
      49,
      33,
      9,
      42,
      19,
      29,
      28,
      14,
      39,
      12,
      38,
      41,
      13,
      37,
      48,
      7,
      16,
      24,
      55,
      40,
      61,
      26,
      17,
      0,
      1,
      60,
      51,
      30,
      4,
      22,
      25,
      54,
      21,
      56,
      59,
      6,
      63,
      57,
      62,
      11,
      36,
      20,
      34,
      44,
      52,
    ];
    final buf = StringBuffer();
    for (final idx in table) {
      if (idx < raw.length) buf.write(raw[idx]);
    }
    final mixin = buf.toString();
    _wbiMixin = mixin.length > 32 ? mixin.substring(0, 32) : mixin;
    return _wbiMixin!;
  }

  String _encodeParams(Iterable<MapEntry<String, String>> params) {
    return params
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
  }

  String _wbiSignedQuery(List<MapEntry<String, String>> params, String mixin) {
    final sorted = List<MapEntry<String, String>>.from(params)
      ..sort((a, b) => a.key.compareTo(b.key));
    final encoded = _encodeParams(sorted);
    final wts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final wRid = md5Hex('$encoded&wts=$wts$mixin');
    return '$encoded&w_rid=$wRid&wts=$wts';
  }

  // ---- HTTP helpers -----------------------------------------------------

  Future<_BiliJson> _getJson(
    String url, {
    required String referer,
    String? origin,
    String? cookie,
  }) async {
    final headers = <String, String>{
      'User-Agent': bilibiliUserAgent,
      'Referer': referer,
      'Accept': 'application/json, text/plain, */*',
      if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    };
    if (origin != null) headers['Origin'] = origin;
    try {
      final resp = await http.get(url, headers: headers);
      dynamic decoded;
      try {
        decoded = jsonDecode(resp.body);
      } catch (_) {
        decoded = null;
      }
      return _BiliJson(status: resp.status, decoded: decoded, body: resp.body);
    } catch (e) {
      return _BiliJson(error: e.toString());
    }
  }

  String _formatBiliError(_BiliJson resp) {
    if (resp.error != null) return resp.error!;
    final status = resp.status;
    if (resp.decoded is Map) {
      final map = _asMap(resp.decoded);
      final code = map['code'];
      final message = map['message'];
      final hint = switch (code) {
        -352 => ' (risk control / 风控校验)',
        -412 => ' (request was banned / 风控)',
        -799 => ' (rate limited)',
        -101 => ' (not logged in)',
        _ => '',
      };
      return 'HTTP $status code=$code: $message$hint';
    }
    return 'HTTP $status: ${snippet(stripHtml(resp.body), 180)}';
  }

  // ---- dynamic ----------------------------------------------------------

  String _dynamicTitle(Map<String, dynamic> major) {
    if (major.isEmpty) return '';
    final none = _asMap(major['none']);
    if (none.isNotEmpty && none['tips'] != null) return none['tips'].toString();
    final courses = _asMap(major['courses']);
    if (courses.isNotEmpty) {
      return '${courses['title'] ?? ''} - ${courses['sub_title'] ?? ''}';
    }
    final liveRcmd = _asMap(major['live_rcmd']);
    if (liveRcmd['content'] is String) {
      try {
        final info = _asMap(
          _asMap(jsonDecode(liveRcmd['content']))['live_play_info'],
        );
        return info['title']?.toString() ?? '';
      } catch (_) {}
    }
    final type = major['type']?.toString() ?? '';
    final key = type.replaceFirst('MAJOR_TYPE_', '').toLowerCase();
    return _asMap(major[key])['title']?.toString() ?? '';
  }

  String _dynamicDescText(Map<String, dynamic> modules) {
    final md = _asMap(modules['module_dynamic']);
    var text = _asMap(md['desc'])['text']?.toString() ?? '';
    final major = _asMap(md['major']);
    if (major.isEmpty) return text;
    final common = _asMap(major['common']);
    if (common['desc'] != null) {
      final d = common['desc'].toString();
      return text.isNotEmpty ? '$text<br>//转发自: $d' : d;
    }
    final live = _asMap(major['live']);
    if (live.isNotEmpty) {
      return '${live['desc_first'] ?? ''}<br>${live['desc_second'] ?? ''}';
    }
    final liveRcmd = _asMap(major['live_rcmd']);
    if (liveRcmd['content'] is String) {
      try {
        final info = _asMap(
          _asMap(jsonDecode(liveRcmd['content']))['live_play_info'],
        );
        return '${info['area_name'] ?? ''}·${_asMap(info['watched_show'])['text_large'] ?? ''}';
      } catch (_) {}
    }
    final opus = _asMap(major['opus']);
    if (opus.isNotEmpty) {
      return _asMap(opus['summary'])['text']?.toString() ?? '';
    }
    final type = major['type']?.toString() ?? '';
    final key = type.replaceFirst('MAJOR_TYPE_', '').toLowerCase();
    return _asMap(major[key])['desc']?.toString() ?? '';
  }

  String _renderArchive(Map<String, dynamic> archive, {bool embed = true}) {
    final aid = archive['aid']?.toString() ?? '';
    final bvid = archive['bvid']?.toString() ?? '';
    final cover = archive['cover']?.toString() ?? '';
    final desc = archive['desc']?.toString() ?? '';
    final buf = StringBuffer();
    if (embed && (aid.isNotEmpty || bvid.isNotEmpty)) {
      final query = [
        if (aid.isNotEmpty) 'aid=$aid',
        if (bvid.isNotEmpty) 'bvid=$bvid',
      ].join('&');
      buf.write(
        '<iframe width="640" height="360" src="https://player.bilibili.com/player.html?$query" '
        'frameborder="0" allowfullscreen="true"></iframe><br>',
      );
    }
    if (cover.isNotEmpty) {
      buf.write('<img src="${cover.replaceFirst('http://', 'https://')}"><br>');
    }
    if (desc.isNotEmpty) buf.write(desc);
    return buf.toString();
  }

  String _archiveIframe(Map<String, dynamic> archive) {
    final aid = archive['aid']?.toString() ?? '';
    final bvid = archive['bvid']?.toString() ?? '';
    if (aid.isEmpty && bvid.isEmpty) return '';
    final query = [
      if (aid.isNotEmpty) 'aid=$aid',
      if (bvid.isNotEmpty) 'bvid=$bvid',
    ].join('&');
    return '<iframe width="640" height="360" src="https://player.bilibili.com/player.html?$query" '
        'frameborder="0" allowfullscreen="true"></iframe>';
  }

  String _dynamicDescription(
    Map<String, dynamic> modules, {
    String? dynamicType,
  }) {
    final parts = <String>[];
    final md = _asMap(modules['module_dynamic']);
    final major = _asMap(md['major']);
    final rawTitle = _dynamicTitle(major).trim();
    if (rawTitle.isNotEmpty) parts.add(rawTitle);
    final descText = _dynamicDescText(modules);
    if (descText.isNotEmpty) parts.add(descText);

    if (major.isNotEmpty) {
      final type = major['type']?.toString() ?? '';
      final key = type.replaceFirst('MAJOR_TYPE_', '').toLowerCase();
      if (type == 'MAJOR_TYPE_ARCHIVE') {
        final archive = _asMap(major['archive']);
        final iframe = _archiveIframe(archive);
        if (iframe.isNotEmpty) parts.add(iframe);
        final cover = archive['cover']?.toString() ?? '';
        if (cover.isNotEmpty) {
          parts.add('<img src="${cover.replaceFirst('http://', 'https://')}">');
        }
        final bvid = archive['bvid']?.toString() ?? '';
        final aid = archive['aid']?.toString() ?? '';
        if (bvid.isNotEmpty || aid.isNotEmpty) {
          final href =
              'https://www.bilibili.com/video/${bvid.isNotEmpty ? bvid : 'av$aid'}';
          parts.add('视频地址：<a href="$href">$href</a>');
        }
      } else if (type == 'MAJOR_TYPE_OPUS' || type == 'MAJOR_TYPE_DRAW') {
        final opus = _asMap(major['opus']);
        final draw = _asMap(major['draw']);
        for (final p in _asList(opus['pics'])) {
          final url = _asMap(p)['url']?.toString() ?? '';
          if (url.isNotEmpty) parts.add('<img src="$url">');
        }
        for (final p in _asList(draw['items'])) {
          final url = _asMap(p)['src']?.toString() ?? '';
          if (url.isNotEmpty) parts.add('<img src="$url">');
        }
        final jump = opus['jump_url']?.toString() ?? '';
        if (jump.isNotEmpty) {
          final href = jump.startsWith('//')
              ? 'https:$jump'
              : (jump.startsWith('http') ? jump : 'https:$jump');
          final label = dynamicType == 'DYNAMIC_TYPE_ARTICLE'
              ? '专栏地址：'
              : (dynamicType == 'DYNAMIC_TYPE_DRAW' ? '图文地址：' : '地址：');
          parts.add('$label<a href="$href">$href</a>');
        }
      } else if (type == 'MAJOR_TYPE_ARTICLE') {
        final article = _asMap(major['article']);
        for (final p in _asList(article['covers'])) {
          final url = _asMap(p)['url']?.toString() ?? '';
          if (url.isNotEmpty) parts.add('<img src="$url">');
        }
        final id = article['id'];
        if (id != null) {
          final href = 'https://www.bilibili.com/read/cv$id';
          parts.add('专栏地址：<a href="$href">$href</a>');
        }
      } else {
        final cover = _asMap(major[key])['cover']?.toString() ?? '';
        if (cover.isNotEmpty) parts.add('<img src="$cover">');
      }
    }

    final origRaw = modules['orig'];
    final orig = _asMap(origRaw);
    if (orig.isNotEmpty) {
      final origModules = _asMap(orig['modules']);
      final origAuthor =
          _asMap(origModules['module_author'])['name']?.toString() ?? '';
      final origTitle = _dynamicTitle(
        _asMap(_asMap(origModules['module_dynamic'])['major']),
      );
      final origDesc = _dynamicDescription(
        origModules,
        dynamicType: orig['type']?.toString(),
      );
      final forward = StringBuffer('//转发自: @$origAuthor: ');
      if (origTitle.isNotEmpty) forward.write('$origTitle ');
      if (origDesc.isNotEmpty) forward.write('<br>$origDesc');
      parts.add(forward.toString());
    }
    return parts.where((e) => e.isNotEmpty).join('<br>');
  }

  Future<FetchResult> fetchDynamic(String uid) async {
    final endpoint =
        'https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/space';
    final params = <MapEntry<String, String>>[
      const MapEntry('offset', ''),
      MapEntry('host_mid', uid),
      const MapEntry('platform', 'web'),
      const MapEntry(
        'features',
        'itemOpusStyle,listOnlyfans,opusBigCover,onlyfansVote',
      ),
      ..._dmParams(),
    ];
    final url = '$endpoint?${_encodeParams(params)}';
    final meta = <String, dynamic>{
      'endpoint': endpoint,
      'requestParams': params
          .map((e) => '${e.key}=${snippet(e.value, 60)}')
          .toList(),
      'wbiSigned': false,
      'cookieMode': _configuredCookieMode,
      'headers': ['User-Agent', 'Referer', 'Accept', 'Cookie'],
    };
    var cookie = await _cookieFor(uid);
    var resp = await _getJson(
      url,
      referer: 'https://space.bilibili.com/$uid/',
      cookie: cookie,
    );
    if (resp.decoded is Map && _asMap(resp.decoded)['code'] == -352) {
      meta['retriedWithVisitorCookie'] = true;
      await Future<void>.delayed(politeDelay);
      cookie = await _visitorCookie();
      resp = await _getJson(
        url,
        referer: 'https://space.bilibili.com/$uid/',
        cookie: cookie,
      );
    }
    meta['httpStatus'] = resp.status;
    final decoded = _asMap(resp.decoded);
    if (resp.error != null || resp.status != 200 || decoded['code'] != 0) {
      meta['apiCode'] = decoded['code'];
      meta['apiMessage'] = decoded['message'];
      return FetchResult(
        route: 'bilibili/dynamic/$uid',
        source: 'direct',
        ok: false,
        items: const [],
        httpStatus: resp.status,
        error: _formatBiliError(resp),
        meta: meta,
      );
    }
    final data = _asMap(decoded['data']);
    final rawItems = <dynamic>[..._asList(data['items'])];
    var hasMoreDynamic = data['has_more'] == true;
    var dynamicOffset = data['offset']?.toString() ?? '';
    var dynamicPages = 1;
    while (hasMoreDynamic && dynamicOffset.isNotEmpty && dynamicPages < 3) {
      await Future<void>.delayed(politeDelay);
      final nextParams = <MapEntry<String, String>>[
        MapEntry('offset', dynamicOffset),
        ...params.skip(1),
      ];
      final nextResp = await _getJson(
        '$endpoint?${_encodeParams(nextParams)}',
        referer: 'https://space.bilibili.com/$uid/',
        cookie: cookie,
      );
      final nextDecoded = _asMap(nextResp.decoded);
      if (nextResp.error != null ||
          nextResp.status != 200 ||
          nextDecoded['code'] != 0) {
        meta['paginationStoppedAt'] = dynamicPages + 1;
        break;
      }
      final nextData = _asMap(nextDecoded['data']);
      final nextItems = _asList(nextData['items']);
      if (nextItems.isEmpty) break;
      rawItems.addAll(nextItems);
      hasMoreDynamic = nextData['has_more'] == true;
      dynamicOffset = nextData['offset']?.toString() ?? '';
      dynamicPages++;
    }
    meta['pagesFetched'] = dynamicPages;
    meta['rawItemCount'] = rawItems.length;
    final items = <FeedItem>[];
    final opusCache =
        <String, ({String? title, String? content, List<String> images})?>{};
    final videoCache =
        <String, ({String? title, String? content, String? cover})?>{};
    var authorName = uid;
    var face = '';
    for (var i = 0; i < rawItems.length; i++) {
      final item = _asMap(rawItems[i]);
      final modules = _asMap(item['modules']);
      final moduleAuthor = _asMap(modules['module_author']);
      final name = moduleAuthor['name']?.toString() ?? '';
      if (i == 0) {
        if (name.isNotEmpty) authorName = name;
        face = moduleAuthor['face']?.toString() ?? '';
      }
      final descText = _dynamicDescText(modules);
      final major = _asMap(_asMap(modules['module_dynamic'])['major']);
      final rawTitle = _dynamicTitle(major).trim();
      var title = rawTitle.isNotEmpty ? rawTitle : descText;
      final idStr = item['id_str']?.toString() ?? item['id']?.toString() ?? '';
      final pubTs = _asInt(moduleAuthor['pub_ts']);
      var content = _dynamicDescription(
        modules,
        dynamicType: item['type']?.toString(),
      );
      final opusMatch = RegExp(r'https?://(?:www\.)?bilibili\.com/opus/(\d+)')
          .firstMatch(content);
      if (opusMatch != null) {
        final opusUrl = 'https://www.bilibili.com/opus/${opusMatch.group(1)}';
        final details = opusCache.containsKey(opusUrl)
            ? opusCache[opusUrl]
            : await fetchBilibiliOpusDetails(opusUrl, http: http);
        opusCache[opusUrl] = details;
        if (details != null &&
            ((details.content != null && details.content!.isNotEmpty) ||
                details.images.isNotEmpty)) {
          final cleaned = content
              .replaceAll(
                RegExp(
                  r'(?:图文地址|专栏地址|地址)[：:]\s*<a[^>]*>[^<]*</a>',
                  caseSensitive: false,
                ),
                '',
              )
              .replaceAll(
                RegExp(
                  r'<a[^>]*>https?://[^<]*/opus/[^<]*</a>',
                  caseSensitive: false,
                ),
                '',
              )
              .trim();
          final parts = <String>[
            if (cleaned.isNotEmpty) cleaned,
            if (details.content != null && details.content!.isNotEmpty)
              details.content!,
            for (final image in details.images) '<img src="$image">',
          ];
          content = parts.join('<br>');
          if (title.trim().isEmpty &&
              details.title != null &&
              details.title!.isNotEmpty) {
            title = details.title!;
          }
        }
      }
      final videoMatch = RegExp(
        r'https?://(?:www\.)?bilibili\.com/video/(BV[0-9A-Za-z]+|av\d+)',
        caseSensitive: false,
      ).firstMatch(content);
      if (videoMatch != null) {
        final videoUrl =
            'https://www.bilibili.com/video/${videoMatch.group(1)}';
        final details = videoCache.containsKey(videoUrl)
            ? videoCache[videoUrl]
            : await fetchBilibiliVideoDetails(videoUrl, http: http);
        videoCache[videoUrl] = details;
        final cleaned = content
            .replaceAll(
              RegExp(
                r'(?:视频地址|地址)[：:]\s*<a[^>]*>[^<]*</a>',
                caseSensitive: false,
              ),
              '',
            )
            .replaceAll(
              RegExp(
                r'<iframe\b[^>]*>.*?</iframe>',
                caseSensitive: false,
                dotAll: true,
              ),
              '',
            )
            .trim();
        final parts = <String>[
          if (cleaned.isNotEmpty) cleaned,
          if (details != null &&
              details.content != null &&
              details.content!.isNotEmpty &&
              !cleaned.contains(details.content!))
            details.content!,
          if (details != null &&
              details.cover != null &&
              details.cover!.isNotEmpty)
            '<img src="${details.cover}">',
        ];
        content = parts.join('<br>');
        if (title.trim().isEmpty &&
            details != null &&
            details.title != null &&
            details.title!.isNotEmpty) {
          title = details.title!;
        }
      }
      items.add(
        FeedItem(
          title: title,
          link: idStr.isEmpty ? '' : 'https://t.bilibili.com/$idStr',
          author: name,
          content: content,
          publishedAt: pubTs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(pubTs * 1000, isUtc: true),
        ),
      );
    }
    meta['itemCount'] = items.length;
    meta['authorName'] = authorName;
    meta['feedAvatar'] = face;
    return FetchResult(
      route: 'bilibili/dynamic/$uid',
      source: 'direct',
      ok: true,
      feedTitle: '$authorName 的 bilibili 动态',
      feedLink: 'https://space.bilibili.com/$uid/dynamic',
      feedDescription: '$authorName 的 bilibili 动态',
      items: items,
      httpStatus: resp.status,
      meta: meta,
    );
  }

  // ---- video ------------------------------------------------------------

  Future<Map<String, dynamic>> _fetchUserCard(String uid) async {
    try {
      final resp = await http.get(
        'https://api.bilibili.com/x/web-interface/card?mid=$uid',
        headers: {
          'User-Agent': bilibiliUserAgent,
          'Referer': 'https://space.bilibili.com/$uid/',
          'Accept': 'application/json, text/plain, */*',
        },
      );
      if (resp.status >= 200 && resp.status < 300) {
        final body = _asMap(jsonDecode(resp.body));
        if (body['code'] == 0) {
          final card = _asMap(_asMap(body['data'])['card']);
          if ((card['name']?.toString() ?? '').isNotEmpty) return card;
        }
      }
    } catch (_) {
      // Ignore; caller falls back to uid/author on items.
    }
    return {};
  }

  Future<FetchResult> fetchVideo(String uid) async {
    final endpoint = 'https://api.bilibili.com/x/space/wbi/arc/search';
    final baseParams = <MapEntry<String, String>>[
      MapEntry('mid', uid),
      const MapEntry('ps', '30'),
      const MapEntry('tid', '0'),
      const MapEntry('pn', '1'),
      const MapEntry('keyword', ''),
      const MapEntry('order', 'pubdate'),
      const MapEntry('platform', 'web'),
      const MapEntry('web_location', '1550101'),
      const MapEntry('order_avoided', 'true'),
      ..._dmParams(),
    ];
    final meta = <String, dynamic>{
      'endpoint': endpoint,
      'requestParams': baseParams
          .map((e) => '${e.key}=${snippet(e.value, 60)}')
          .toList(),
      'wbiSigned': true,
      'cookieMode': _configuredCookieMode,
      'headers': ['User-Agent', 'Referer', 'Origin', 'Accept', 'Cookie'],
    };
    final cookie = await _cookieFor(uid);
    String primaryError = '';
    List<Map<String, dynamic>> vlist = <Map<String, dynamic>>[];
    var usedFallback = false;
    int? lastHttpStatus;
    String? wbiMixin;
    List<MapEntry<String, String>> videoParamsForPage(int page) => [
      for (final entry in baseParams)
        MapEntry(entry.key, entry.key == 'pn' ? '$page' : entry.value),
    ];
    try {
      wbiMixin = await _getWbiMixin(uid);
      final query = _wbiSignedQuery(baseParams, wbiMixin);
      final url = '$endpoint?$query';
      final resp = await _getJson(
        url,
        referer: 'https://space.bilibili.com/$uid',
        origin: 'https://space.bilibili.com',
        cookie: cookie,
      );
      meta['primaryHttpStatus'] = resp.status;
      lastHttpStatus = resp.status;
      final decoded = _asMap(resp.decoded);
      if (resp.error == null && resp.status == 200 && decoded['code'] == 0) {
        final data = _asMap(decoded['data']);
        final list = _asMap(data['list']);
        vlist = _asList(list['vlist']).map(_asMap).toList();
        meta['primaryCode'] = 0;
        var videoPages = 1;
        while (vlist.length >= 30 && videoPages < 3) {
          final nextPage = videoPages + 1;
          await Future<void>.delayed(politeDelay);
          final nextQuery = _wbiSignedQuery(
            videoParamsForPage(nextPage),
            wbiMixin,
          );
          final nextResp = await _getJson(
            '$endpoint?$nextQuery',
            referer: 'https://space.bilibili.com/$uid',
            origin: 'https://space.bilibili.com',
            cookie: cookie,
          );
          final nextDecoded = _asMap(nextResp.decoded);
          if (nextResp.error != null ||
              nextResp.status != 200 ||
              nextDecoded['code'] != 0) {
            meta['paginationStoppedAt'] = nextPage;
            break;
          }
          final nextList = _asMap(_asMap(nextDecoded['data'])['list']);
          final pageItems = _asList(nextList['vlist']).map(_asMap).toList();
          if (pageItems.isEmpty) break;
          vlist.addAll(pageItems);
          videoPages = nextPage;
          if (pageItems.length < 30) break;
        }
        meta['pagesFetched'] = videoPages;
      } else {
        meta['primaryCode'] = decoded['code'];
        primaryError = _formatBiliError(resp);
      }
    } catch (e) {
      meta['primaryCode'] = null;
      primaryError = e.toString();
    }

    if (vlist.isEmpty) {
      // RSSHub fallback: /x/series/recArchivesByKeywords (no WBI).
      usedFallback = true;
      meta['usedFallback'] = true;
      meta['fallbackEndpoint'] =
          'https://api.bilibili.com/x/series/recArchivesByKeywords';
      await Future<void>.delayed(politeDelay);
      final fallbackUrl =
          'https://api.bilibili.com/x/series/recArchivesByKeywords'
          '?mid=$uid&keywords=&ps=30&pn=1&orderby=senddate';
      final resp = await _getJson(
        fallbackUrl,
        referer: 'https://space.bilibili.com/$uid',
        origin: 'https://space.bilibili.com',
        cookie: cookie,
      );
      meta['fallbackHttpStatus'] = resp.status;
      lastHttpStatus = resp.status;
      final decoded = _asMap(resp.decoded);
      if (resp.error != null || resp.status != 200 || decoded['code'] != 0) {
        meta['fallbackCode'] = decoded['code'];
        return FetchResult(
          route: 'bilibili/video/$uid',
          source: 'direct',
          ok: false,
          items: const [],
          httpStatus: resp.status,
          error: 'primary: $primaryError; fallback: ${_formatBiliError(resp)}',
          meta: meta,
        );
      }
      meta['fallbackCode'] = 0;
      final archives = _asList(_asMap(decoded['data'])['archives']);
      vlist = archives.map((raw) {
        final a = _asMap(raw);
        return <String, dynamic>{
          'aid': a['aid'],
          'bvid': a['bvid'],
          'created': a['pubdate'],
          'description': a['desc'] ?? '',
          'length': a['duration']?.toString() ?? '',
          'pic': a['pic'] ?? '',
          'title': a['title'] ?? '',
          'author': a['author'] ?? '',
          'comment': a['comment'] ?? '',
        };
      }).toList();
    } else {
      meta['usedFallback'] = usedFallback;
    }

    final card = await _fetchUserCard(uid);
    var authorName = card['name']?.toString() ?? '';
    final face = card['face']?.toString() ?? '';
    if (authorName.isEmpty && vlist.isNotEmpty) {
      authorName = vlist.first['author']?.toString() ?? '';
    }
    if (authorName.isEmpty) authorName = uid;

    final items = <FeedItem>[];
    for (final raw in vlist) {
      final v = Map<String, dynamic>.from(raw);
      final aid = v['aid']?.toString() ?? '';
      final bvid = v['bvid']?.toString() ?? '';
      final created = _asInt(v['created']);
      final pic = (v['pic'] ?? v['cover'] ?? '').toString().replaceFirst(
        'http://',
        'https://',
      );
      final desc = v['description']?.toString() ?? '';
      final link = (created ?? 0) > 1589990400 && bvid.isNotEmpty
          ? 'https://www.bilibili.com/video/$bvid'
          : 'https://www.bilibili.com/video/av$aid';
      final content = _renderArchive({
        'aid': aid,
        'bvid': bvid,
        'cover': pic,
        'desc': desc,
      }, embed: true);
      items.add(
        FeedItem(
          title: v['title']?.toString() ?? '',
          link: link,
          author: authorName,
          content: content,
          publishedAt: created == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  created * 1000,
                  isUtc: true,
                ),
        ),
      );
    }
    meta['itemCount'] = items.length;
    meta['authorName'] = authorName;
    meta['feedAvatar'] = face;
    return FetchResult(
      route: 'bilibili/video/$uid',
      source: 'direct',
      ok: true,
      feedTitle: '$authorName 的 bilibili 空间',
      feedLink: 'https://space.bilibili.com/$uid',
      feedDescription: '$authorName 的 bilibili 空间',
      items: items,
      httpStatus: lastHttpStatus,
      meta: meta,
    );
  }

  // ---- article (opus) ---------------------------------------------------

  String? _extractDivByClass(String html, String className) {
    final openRe = RegExp(r'<div\b[^>]*>', caseSensitive: false);
    final tokenRe = RegExp(r'<div\b[^>]*>|</div>', caseSensitive: false);
    final classRe = RegExp(r'class\s*=\s*"([^"]*)"', caseSensitive: false);
    for (final m in openRe.allMatches(html)) {
      final tag = m.group(0)!;
      final classMatch = classRe.firstMatch(tag);
      if (classMatch == null) continue;
      final classes = classMatch.group(1)!.trim().split(RegExp(r'\s+'));
      if (!classes.contains(className)) continue;
      final contentStart = m.end;
      var depth = 1;
      for (final t in tokenRe.allMatches(html, contentStart)) {
        final token = t.group(0)!;
        if (token.toLowerCase().startsWith('</div')) {
          depth--;
          if (depth == 0) return html.substring(contentStart, t.start).trim();
        } else if (!token.endsWith('/>')) {
          depth++;
        }
      }
      return html.substring(contentStart).trim();
    }
    return null;
  }

  String? _extractOpusContent(String html) =>
      _extractDivByClass(html, 'opus-module-content');

  String? _extractOpusTitle(String html) {
    final raw = _extractDivByClass(html, 'opus-module-title');
    if (raw == null) return null;
    final text = normalizeWhitespace(stripHtml(raw));
    return text.isEmpty ? null : text;
  }

  List<String> _extractOpusImages(String html) {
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
      if (!url.contains('hdslb.com/bfs/')) continue;
      if (url.contains('/bfs/face/') ||
          url.contains('/bfs/static/') ||
          url.contains('/bfs/garb/') ||
          url.contains('/bfs/video/')) {
        continue;
      }
      if (seen.add(url)) out.add(url);
    }
    return out;
  }

  DateTime? _extractOpusPubDate(String html) {
    final start = html.indexOf('window.__INITIAL_STATE__');
    if (start >= 0) {
      final eq = html.indexOf('=', start);
      final end = html.indexOf(';(function', eq);
      final segment = eq >= 0
          ? html.substring(eq + 1, end > eq ? end : null)
          : '';
      final m = RegExp(r'"pub_ts"\s*:\s*"?(\d+)"?').firstMatch(segment);
      final ts = m == null ? null : int.tryParse(m.group(1)!);
      if (ts != null) {
        return DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true);
      }
    }
    final textMatch = RegExp(r'opus-module-author__pub__text[^>]*>\s*([^<]+)')
        .firstMatch(html);
    if (textMatch != null) {
      final text = textMatch.group(1)!.trim();
      final m = RegExp(r'(\d{4})年(\d{1,2})月(\d{1,2})日\s*(\d{1,2}):(\d{2})')
          .firstMatch(text);
      if (m != null) {
        final local = DateTime.utc(
          int.parse(m.group(1)!),
          int.parse(m.group(2)!),
          int.parse(m.group(3)!),
          int.parse(m.group(4)!),
          int.parse(m.group(5)!),
        );
        return local.subtract(const Duration(hours: 8));
      }
    }
    return null;
  }

  Future<FetchResult> fetchArticle(String uid) async {
    final listEndpoint =
        'https://api.bilibili.com/x/polymer/web-dynamic/v1/opus/feed/space';
    final meta = <String, dynamic>{
      'endpoint': listEndpoint,
      'request': 'GET $listEndpoint?host_mid=$uid',
      'cookieMode': 'list: none; article pages: $_configuredCookieMode',
      'headers': ['User-Agent', 'Referer', 'Accept'],
    };
    final card = await _fetchUserCard(uid);
    var authorName = card['name']?.toString() ?? '';
    if (authorName.isEmpty) authorName = uid;
    final rawItems = <dynamic>[];
    var articleOffset = '';
    var articlePages = 0;
    int? firstListStatus;
    while (articlePages < 2) {
      final listUrl = articleOffset.isEmpty
          ? '$listEndpoint?host_mid=$uid'
          : '$listEndpoint?host_mid=$uid&offset=${Uri.encodeQueryComponent(articleOffset)}';
      final listResp = await _getJson(
        listUrl,
        referer: 'https://space.bilibili.com/$uid/article',
      );
      if (articlePages == 0) {
        meta['httpStatus'] = listResp.status;
        firstListStatus = listResp.status;
      }
      final listJson = _asMap(listResp.decoded);
      if (listResp.error != null ||
          listResp.status != 200 ||
          listJson['code'] != 0) {
        if (articlePages == 0) {
          meta['apiCode'] = listJson['code'];
          return FetchResult(
            route: 'bilibili/article/$uid',
            source: 'direct',
            ok: false,
            items: const [],
            httpStatus: listResp.status,
            error: _formatBiliError(listResp),
            meta: meta,
          );
        }
        meta['paginationStoppedAt'] = articlePages + 1;
        break;
      }
      final listData = _asMap(listJson['data']);
      final pageItems = _asList(listData['items']);
      rawItems.addAll(pageItems);
      articlePages++;
      final nextOffset = listData['offset']?.toString() ?? '';
      if (listData['has_more'] != true ||
          nextOffset.isEmpty ||
          nextOffset == articleOffset ||
          pageItems.isEmpty) {
        break;
      }
      articleOffset = nextOffset;
      await Future<void>.delayed(politeDelay);
    }
    meta['pagesFetched'] = articlePages;
    meta['rawItemCount'] = rawItems.length;
    final cookie = await _cookieFor(uid);
    final items = <FeedItem>[];
    final pageStatuses = <int?>[];
    for (final raw in rawItems) {
      final item = _asMap(raw);
      final jump = item['jump_url']?.toString() ?? '';
      final url = _normalizeBilibiliArticleUrl(jump);
      if (url == null) continue;
      final feedContent = item['content']?.toString() ?? '';
      var title = feedContent;
      String content = feedContent;
      var pageImages = const <String>[];
      DateTime? published;
      try {
        final resp = await http.get(
          url,
          headers: {
            'User-Agent': bilibiliUserAgent,
            'Referer': 'https://space.bilibili.com/$uid/article',
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
          },
        );
        pageStatuses.add(resp.status);
        if (resp.status >= 200 && resp.status < 300) {
          final pageTitle = _extractOpusTitle(resp.body);
          if (pageTitle != null && pageTitle.isNotEmpty) title = pageTitle;
          content = _extractOpusContent(resp.body) ?? feedContent;
          pageImages = _extractOpusImages(resp.body);
          published = _extractOpusPubDate(resp.body);
        }
      } catch (_) {
        pageStatuses.add(null);
      }
      final imagesHtml = pageImages.map((image) => '<img src="$image">').join();
      items.add(
        FeedItem(
          title: title,
          link: url,
          author: authorName,
          content: imagesHtml.isEmpty ? content : '$imagesHtml$content',
          publishedAt: published,
        ),
      );
      if (politeDelay > Duration.zero) await Future<void>.delayed(politeDelay);
    }
    meta['itemCount'] = items.length;
    meta['articlePageStatuses'] = pageStatuses;
    meta['authorName'] = authorName;
    return FetchResult(
      route: 'bilibili/article/$uid',
      source: 'direct',
      ok: true,
      feedTitle: '$authorName 的 bilibili 图文',
      feedLink: 'https://space.bilibili.com/$uid/article',
      feedDescription: '$authorName 的 bilibili 图文',
      items: items,
      httpStatus: firstListStatus ?? 200,
      meta: meta,
    );
  }

  String? _normalizeBilibiliArticleUrl(String raw) {
    if (raw.isEmpty) return null;
    try {
      final uri = raw.startsWith('//')
          ? Uri.parse('https:$raw')
          : Uri.parse(raw);
      if (uri.scheme != 'https') return null;
      final host = uri.host.toLowerCase();
      if (host != 'bilibili.com' && !host.endsWith('.bilibili.com')) {
        return null;
      }
      return uri.toString();
    } catch (_) {
      return null;
    }
  }
}

/// Fetches and extracts a Bilibili opus (图文) page on demand, e.g. for old
/// locally cached items that were stored before full content was kept.
Future<({String? title, String? content, List<String> images})?>
fetchBilibiliOpusDetails(String url, {DirectHttp? http}) async {
  final ownsHttp = http == null;
  final client = http ?? DirectHttp();
  try {
    if (Uri.tryParse(url) == null) return null;
    final resp = await client.get(
      url,
      headers: {
        'User-Agent': bilibiliUserAgent,
        'Referer': 'https://www.bilibili.com/',
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      },
    );
    if (resp.status < 200 || resp.status >= 300) return null;
    final extractor = BilibiliClient(http: client, configuredCookies: const {});
    final rawTitle = extractor._extractOpusTitle(resp.body);
    final rawContent = extractor._extractOpusContent(resp.body);
    final title = rawTitle == null ? null : normalizeWhitespace(rawTitle);
    final content = rawContent == null ? null : htmlToPlainText(rawContent);
    final images = extractor._extractOpusImages(resp.body);
    return (
      title: title == null || title.isEmpty ? null : title,
      content: content == null || content.isEmpty ? null : content,
      images: images,
    );
  } catch (_) {
    return null;
  } finally {
    if (ownsHttp) client.close();
  }
}

Future<({String? title, String? content, String? cover})?>
fetchBilibiliVideoDetails(String url, {DirectHttp? http}) async {
  final ownsHttp = http == null;
  final client = http ?? DirectHttp();
  try {
    final bv = RegExp(
      r'/video/(BV[0-9A-Za-z]+)',
      caseSensitive: false,
    ).firstMatch(url)?.group(1);
    final av = RegExp(
      r'/video/av(\d+)',
      caseSensitive: false,
    ).firstMatch(url)?.group(1);
    if ((bv == null || bv.isEmpty) && (av == null || av.isEmpty)) {
      return null;
    }
    final query = bv != null && bv.isNotEmpty ? 'bvid=$bv' : 'aid=$av';
    final resp = await client.get(
      'https://api.bilibili.com/x/web-interface/view?$query',
      headers: {
        'User-Agent': bilibiliUserAgent,
        'Referer': 'https://www.bilibili.com/',
        'Accept': 'application/json, text/plain, */*',
      },
    );
    if (resp.status < 200 || resp.status >= 300) return null;
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['code'] != 0) return null;
    final data = _asMap(decoded['data']);
    var cover = data['pic']?.toString() ?? '';
    if (cover.startsWith('//')) cover = 'https:$cover';
    if (cover.startsWith('http://')) {
      cover = 'https://${cover.substring('http://'.length)}';
    }
    final title = data['title']?.toString().trim() ?? '';
    final desc = data['desc']?.toString().trim() ?? '';
    return (
      title: title.isEmpty ? null : title,
      content: desc.isEmpty ? null : desc,
      cover: cover.isEmpty ? null : cover,
    );
  } catch (_) {
    return null;
  } finally {
    if (ownsHttp) client.close();
  }
}
