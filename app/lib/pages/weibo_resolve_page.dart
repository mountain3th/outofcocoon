import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cookie_utils.dart';
import '../core/weibo_search.dart';
import '../data/cookie_validator.dart';
import '../data/local_cookie_store.dart';

/// Resolves a Weibo username to a numeric UID using normal browser navigation:
/// - ASCII usernames: follow `weibo.com/n/<name>` profile redirects
/// - Chinese/non-ASCII nicknames: open Weibo's user search page in WebView
/// It never calls the search API directly, avoiding risk-control logouts.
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
  int _step = 0;
  bool _pageLoading = true;
  bool _finished = false;
  String? _message;
  List<WeiboUserMatch> _candidates = const [];

  bool get _useVanityPath => canUseWeiboVanityPath(widget.query);

  String get _desktopProfileUrl =>
      'https://weibo.com/n/${Uri.encodeComponent(widget.query)}';

  String get _mobileProfileUrl =>
      'https://m.weibo.cn/n/${Uri.encodeComponent(widget.query)}';

  String get _desktopSearchUrl =>
      'https://s.weibo.com/user?q=${Uri.encodeComponent(widget.query)}';

  String get _mobileSearchUrl =>
      'https://m.weibo.cn/search?containerid=${Uri.encodeQueryComponent('100103type=3&q=${widget.query}')}';

  List<String> get _steps => _useVanityPath
      ? [
          _desktopProfileUrl,
          _mobileProfileUrl,
          _desktopSearchUrl,
          _mobileSearchUrl,
        ]
      : [_desktopSearchUrl, _mobileSearchUrl];

  String get _initialUrl => _steps.first;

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
    _deadline = DateTime.now().add(const Duration(seconds: 30));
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
        'https://s.weibo.com/',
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

  Future<void> _goToStep(int step) async {
    if (step >= _steps.length) return;
    _step = step;
    final controller = _controller;
    if (controller == null) return;
    await controller.loadUrl(urlRequest: URLRequest(url: WebUri(_steps[step])));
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
      final raw = await controller.evaluateJavascript(
        source: r'''
(function() {
  try {
    var cards = [];
    var seen = {};
    var anchors = document.querySelectorAll('a[href*="/u/"],a[href*="/profile/"]');
    for (var i = 0; i < anchors.length; i++) {
      var a = anchors[i];
      var href = a.getAttribute('href') || '';
      var m = href.match(/(?:\/u\/|\/profile\/)(\d{5,})/) ||
              href.match(/weibo\.com\/(\d{5,})/);
      if (!m) continue;
      var id = m[1];
      if (seen[id]) continue;
      seen[id] = 1;
      var text = (a.innerText || a.textContent || '').trim();
      var el = a.parentElement;
      for (var d = 0; d < 6 && el; d++) {
        var t = (el.innerText || el.textContent || '').trim();
        if (t.length >= 2) {
          text = t;
          if (t.length > 260) break;
          if (t.indexOf('粉丝') >= 0 || t.indexOf('关注') >= 0) break;
        }
        el = el.parentElement;
      }
      var name = '';
      var lines = text.split('\n').map(function(x) { return x.trim(); }).filter(function(x) { return x.length > 0; });
      for (var j = 0; j < lines.length; j++) {
        var line = lines[j].replace(/^@/, '');
        if (line.indexOf('粉丝') >= 0 || line.indexOf('关注') >= 0 || line.indexOf('微博') >= 0) continue;
        if (line.indexOf('全部') >= 0 || line.indexOf('综合') >= 0 || line.indexOf('用户') >= 0) continue;
        if (line.indexOf('登录') >= 0 || line.indexOf('搜索') >= 0) continue;
        if (line.length <= 30) { name = line; break; }
      }
      cards.push({ id: id, href: href, text: text.slice(0, 500), name: name });
    }
    return JSON.stringify({ url: window.location.href, cards: cards });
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
        if (decoded['cards'] is List) {
          final cards = List<dynamic>.from(decoded['cards'] as List);
          final candidates = weiboUserCandidatesFromCards(cards);
          if (candidates.isNotEmpty &&
              (mounted && !_sameCandidates(candidates, _candidates))) {
            setState(() => _candidates = candidates);
          }
          match ??= findWeiboUserFromCards(cards, widget.query);
        }
        if (match != null) {
          await _finish(match);
          return;
        }
        if (_candidates.isNotEmpty && _message == null && mounted) {
          setState(() => _message = '已找到候选用户，请点击下方正确账号继续。');
        }
        final lowerUrl = pageUrl.toLowerCase();
        final needsNextStep =
            lowerUrl.contains('passport') ||
            lowerUrl.contains('visitor') ||
            lowerUrl.contains('login') ||
            DateTime.now().isAfter(
              _deadline!.subtract(Duration(seconds: _useVanityPath ? 20 : 18)),
            );
        if (needsNextStep && _step + 1 < _steps.length) {
          await _goToStep(_step + 1);
        }
      }
    } catch (_) {
      // Keep polling while the page loads.
    } finally {
      _resolving = false;
    }
  }

  bool _sameCandidates(List<WeiboUserMatch> a, List<WeiboUserMatch> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].uid != b[i].uid || a[i].name != b[i].name) return false;
    }
    return true;
  }

  Future<void> _finish(WeiboUserMatch match) async {
    if (_finished) return;
    await _saveCookiesOnlyIfMissing();
    _finished = true;
    _poll?.cancel();
    if (mounted) Navigator.of(context).pop(match);
  }

  Future<void> _saveCookiesOnlyIfMissing() async {
    try {
      final existing = await _store.load(CookiePlatform.weibo);
      if (existing != null) return;
      final urls = [
        'https://m.weibo.cn/',
        'https://weibo.com/',
        'https://s.weibo.com/',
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
    _step = 0;
    _deadline = DateTime.now().add(const Duration(seconds: 30));
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => _tryResolve(),
    );
    if (mounted) {
      setState(() {
        _message = null;
        _candidates = const [];
      });
    }
    _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(_initialUrl)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final searchingByNickname = !_useVanityPath;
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
                            url: WebUri(_initialUrl),
                          ),
                          initialSettings: InAppWebViewSettings(
                            userAgent: cookieScraperUserAgent,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _message ??
                        (searchingByNickname
                            ? '正在微博用户搜索页查找「${widget.query}」，如果页面要求登录请先完成登录。'
                            : '正在查找「@${widget.query}」的微博 UID，如果页面要求登录请先完成登录。'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_candidates.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final candidate in _candidates.take(8))
                          ActionChip(
                            label: Text(
                              candidate.name == null
                                  ? 'UID ${candidate.uid}'
                                  : '${candidate.name} (${candidate.uid})',
                            ),
                            onPressed: () => _finish(candidate),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
