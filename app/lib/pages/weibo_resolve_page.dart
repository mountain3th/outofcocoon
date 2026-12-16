import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cookie_utils.dart';
import '../core/weibo_search.dart';
import '../data/cookie_validator.dart';
import '../data/local_cookie_store.dart';

/// Opens Weibo with the saved login cookie and resolves a username (or
/// `weibo.com/n/<name>` URL) into the numeric UID required by the scraper.
class WeiboResolvePage extends StatefulWidget {
  const WeiboResolvePage({super.key, required this.query, this.store});

  final String query;
  final LocalCredentialStore? store;

  @override
  State<WeiboResolvePage> createState() => _WeiboResolvePageState();
}

class _WeiboResolvePageState extends State<WeiboResolvePage> {
  late final LocalCredentialStore _store =
      widget.store ?? LocalCredentialStore();
  InAppWebViewController? _controller;
  Timer? _poll;
  DateTime? _deadline;
  bool _cookiesReady = false;
  bool _resolving = false;
  bool _pageLoading = true;
  bool _finished = false;
  String? _message;

  String get _profileUrl => 'https://m.weibo.cn/';

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _prepare() async {
    await _injectCookies();
    if (!mounted) return;
    _deadline = DateTime.now().add(const Duration(seconds: 25));
    setState(() => _cookiesReady = true);
    _poll = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => _tryResolve(),
    );
  }

  Future<void> _injectCookies() async {
    try {
      final record = await _store.load(CookiePlatform.weibo);
      if (record == null) return;
      final pairs = parseCookieHeader(record.cookie);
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
  }

  Future<void> _tryResolve() async {
    if (_finished || _resolving || !_cookiesReady) return;
    final controller = _controller;
    if (controller == null) return;
    if (DateTime.now().isAfter(_deadline!)) {
      _poll?.cancel();
      if (mounted) {
        setState(() => _message = '未解析到该微博用户名，请确认已登录微博并能打开用户主页，然后点右上角重试。');
      }
      return;
    }
    _resolving = true;
    try {
      final queryJson = jsonEncode(widget.query);
      final raw = await controller.evaluateJavascript(
        source:
            '''
(function() {
  try {
    var q = $queryJson;
    if (!window.__wbLookupStarted) {
      window.__wbLookupStarted = true;
      var url = '/api/container/getIndex?containerid=' +
        encodeURIComponent('100103type=3&q=' + q);
      fetch(url, {
        credentials: 'include',
        headers: {
          'X-Requested-With': 'XMLHttpRequest',
          'MWeibo-Pwa': '1',
          'Accept': 'application/json, text/plain, */*'
        }
      }).then(function(r) { return r.text(); })
        .then(function(t) { window.__wbLookup = { status: 1, body: t }; })
        .catch(function(e) { window.__wbLookup = { status: -1, error: String(e) }; });
    }
    var cards = [];
    var seen = {};
    var anchors = document.querySelectorAll('a[href*="/u/"],a[href*="/profile/"]');
    for (var i = 0; i < anchors.length; i++) {
      var a = anchors[i];
      var href = a.getAttribute('href') || '';
      var m = href.match(/(?:\\/u\\/|\\/profile\\/)(\\d{5,})/);
      if (!m) continue;
      var id = m[1];
      if (seen[id]) continue;
      seen[id] = 1;
      var text = '';
      var el = a;
      for (var d = 0; d < 6 && el; d++) {
        var t = el.innerText || el.textContent || '';
        if (t && t.length >= 2) text = t;
        el = el.parentElement;
      }
      var name = '';
      var lines = text.split('\n').map(function(x) { return x.trim(); }).filter(function(x) { return x.length > 0; });
      for (var j = 0; j < lines.length; j++) {
        var line = lines[j].replace(/^@/, '');
        if (line.indexOf('粉丝') >= 0 || line.indexOf('关注') >= 0 || line.indexOf('微博') >= 0) continue;
        if (line.length <= 30) { name = line; break; }
      }
      cards.push({ id: id, href: href, text: text.slice(0, 500), name: name });
    }
    return JSON.stringify({
      url: window.location.href,
      cards: cards,
      lookup: window.__wbLookup || null
    });
  } catch (e) { return ""; }
})()
''',
      );
      dynamic decoded;
      if (raw is String && raw.isNotEmpty) {
        decoded = jsonDecode(raw);
      } else if (raw is Map) {
        decoded = raw;
      }
      if (decoded is Map) {
        WeiboUserMatch? match;
        final pageUrl = decoded['url']?.toString() ?? '';
        final uidFromUrl = extractWeiboUidFromUrl(pageUrl);
        if (uidFromUrl != null) {
          match = WeiboUserMatch(uid: uidFromUrl);
        }
        if (match == null) {
          final lookup = decoded['lookup'];
          if (lookup is Map &&
              lookup['status'] == 1 &&
              lookup['body'] is String) {
            try {
              final payload = jsonDecode(lookup['body'] as String);
              match = findWeiboUserInPayload(
                payload,
                widget.query,
                exactOnly: true,
              );
            } catch (_) {}
          }
        }
        if (match == null && decoded['cards'] is List) {
          match = findWeiboUserFromCards(
            List<dynamic>.from(decoded['cards'] as List),
            widget.query,
          );
        }
        if (match != null) {
          await _saveCookies();
          _finished = true;
          _poll?.cancel();
          if (mounted) Navigator.of(context).pop(match);
          return;
        }
      }
    } catch (_) {
      // Keep polling while the page loads / fetch completes.
    } finally {
      _resolving = false;
    }
  }

  Future<void> _saveCookies() async {
    try {
      final urls = [
        'https://m.weibo.cn/',
        'https://weibo.com/',
        'https://passport.weibo.com/',
      ];
      final entries = <BrowserCookie>[];
      final manager = CookieManager.instance();
      for (final url in urls) {
        final cookies = await manager.getCookies(url: WebUri(url));
        for (final cookie in cookies) {
          entries.add(
            BrowserCookie(
              name: cookie.name,
              value: cookie.value?.toString() ?? '',
              domain: cookie.domain ?? '',
              path: cookie.path ?? '/',
            ),
          );
        }
      }
      final raw = mergeBrowserCookies(entries);
      final result = await validateWeiboCookie(cookie: raw);
      if (!result.valid) return;
      await _store.save(
        CookiePlatform.weibo,
        CookieRecord(
          cookie: raw,
          savedAt: DateTime.now(),
          account: result.account,
        ),
      );
    } catch (_) {}
  }

  void _retry() {
    _finished = false;
    _resolving = false;
    _deadline = DateTime.now().add(const Duration(seconds: 25));
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => _tryResolve(),
    );
    if (mounted) setState(() => _message = null);
    _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(_profileUrl)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('解析微博用户名'),
        actions: [TextButton(onPressed: _retry, child: const Text('重试'))],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: _cookiesReady
                  ? Stack(
                      children: [
                        InAppWebView(
                          initialUrlRequest: URLRequest(
                            url: WebUri(_profileUrl),
                          ),
                          initialSettings: InAppWebViewSettings(
                            userAgent: weiboMobileUserAgent,
                            javaScriptEnabled: true,
                            domStorageEnabled: true,
                            databaseEnabled: true,
                            thirdPartyCookiesEnabled: true,
                            supportZoom: true,
                            useHybridComposition: true,
                          ),
                          onWebViewCreated: (controller) {
                            _controller = controller;
                          },
                          onLoadStart: (controller, url) {
                            if (mounted) setState(() => _pageLoading = true);
                          },
                          onLoadStop: (controller, url) {
                            if (mounted) setState(() => _pageLoading = false);
                            _tryResolve();
                          },
                        ),
                        if (_pageLoading)
                          const LinearProgressIndicator(minHeight: 2),
                      ],
                    )
                  : const Center(child: CircularProgressIndicator()),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Text(
                _message ?? '正在查找「@${widget.query}」的微博 UID，如果页面要求登录请先完成登录。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
