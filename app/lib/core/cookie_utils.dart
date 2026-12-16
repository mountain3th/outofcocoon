/// Cookie parsing/validation helpers shared by the in-app login flow.
///
/// Keep this file free of Flutter plugin imports so it is easy to unit test.
library;

enum CookiePlatform {
  zhihu('zhihu', '知乎', 'https://www.zhihu.com/signin'),
  bilibili('bilibili', 'B站', 'https://passport.bilibili.com/login'),
  weibo(
    'weibo',
    '微博',
    'https://passport.weibo.com/sso/signin?entry=wapsso&source=wapssowb&url=https%3A%2F%2Fm.weibo.cn%2F',
  ),
  xiaohongshu('xiaohongshu', '小红书', 'https://www.xiaohongshu.com/explore');

  const CookiePlatform(this.key, this.label, this.loginUrl);

  final String key;
  final String label;
  final String loginUrl;
}

/// User-Agent used both by the login WebView and by the future scraper, so
/// browser-issued cookies (especially Zhihu `__zse_ck`) stay consistent.
const String weiboMobileUserAgent =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 '
    'Mobile/15E148 Safari/604.1';

const String cookieScraperUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.0.0 Safari/537.36';

class BrowserCookie {
  const BrowserCookie({
    required this.name,
    required this.value,
    this.domain = '',
    this.path = '/',
  });

  final String name;
  final String value;
  final String domain;
  final String path;
}

/// Parses a raw `name=value; name2=value2` Cookie header.
Map<String, String> parseCookieHeader(String raw) {
  final result = <String, String>{};
  for (final part in raw.split(';')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final index = trimmed.indexOf('=');
    if (index <= 0) continue;
    final name = trimmed.substring(0, index).trim();
    final value = trimmed.substring(index + 1).trim();
    if (name.isNotEmpty) result[name] = value;
  }
  return result;
}

bool _moreSpecific(BrowserCookie candidate, BrowserCookie current) {
  if (candidate.path.length != current.path.length) {
    return candidate.path.length > current.path.length;
  }
  return candidate.domain.length > current.domain.length;
}

/// Builds a Cookie header from WebView cookies, deduplicating repeated names
/// by preferring the most specific path/domain.
String mergeBrowserCookies(Iterable<BrowserCookie> cookies) {
  final byName = <String, BrowserCookie>{};
  for (final cookie in cookies) {
    if (cookie.name.isEmpty || cookie.value.isEmpty) continue;
    final current = byName[cookie.name];
    if (current == null || _moreSpecific(cookie, current)) {
      byName[cookie.name] = cookie;
    }
  }
  return byName.values
      .map((cookie) => '${cookie.name}=${cookie.value}')
      .join('; ');
}

/// Cookies required for native Zhihu web API requests.
///
/// `d_c0` + `__zse_ck` are needed for the `x-zse-96` signature; `z_c0` is the
/// logged-in session cookie, so requiring it prevents saving a guest session.
const List<String> zhihuRequiredCookies = ['d_c0', '__zse_ck', 'z_c0'];

class ZhihuCookieCheck {
  const ZhihuCookieCheck({required this.names, required this.missing});

  final Set<String> names;
  final List<String> missing;

  bool get isComplete => missing.isEmpty;
  bool get hasSession => names.contains('z_c0');
}

ZhihuCookieCheck checkZhihuCookie(String rawCookie) {
  final cookies = parseCookieHeader(rawCookie);
  final missing = zhihuRequiredCookies
      .where((name) => (cookies[name] ?? '').isEmpty)
      .toList(growable: false);
  return ZhihuCookieCheck(names: cookies.keys.toSet(), missing: missing);
}

bool hasBilibiliSessionCookie(String rawCookie) {
  final cookies = parseCookieHeader(rawCookie);
  return (cookies['SESSDATA'] ?? '').isNotEmpty;
}

bool hasXiaohongshuSessionCookie(String rawCookie) {
  final cookies = parseCookieHeader(rawCookie);
  return (cookies['web_session'] ?? '').isNotEmpty;
}
