import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cookie_utils.dart';
import '../core/profile_url.dart';
import '../core/xiaohongshu_search.dart';
import '../data/local_cookie_store.dart';

/// Opens Xiaohongshu user search in an in-app WebView (using the same login
/// state) to map a 小红书号 to the 24-char user ID needed by the scraper.
class XiaohongshuResolvePage extends StatefulWidget {
  const XiaohongshuResolvePage({super.key, required this.query, this.store});

  final String query;
  final LocalCredentialStore? store;

  @override
  State<XiaohongshuResolvePage> createState() => _XiaohongshuResolvePageState();
}

class _XiaohongshuResolvePageState extends State<XiaohongshuResolvePage> {
  late final LocalCredentialStore _store =
      widget.store ?? LocalCredentialStore();
  InAppWebViewController? _controller;
  Timer? _poll;
  DateTime? _deadline;
  bool _resolving = false;
  bool _pageLoading = true;
  String? _message;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _deadline = DateTime.now().add(const Duration(seconds: 25));
    _poll = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => _tryResolve(),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _setMessage(String message) {
    if (mounted) setState(() => _message = message);
  }

  Future<void> _tryResolve() async {
    if (_finished || _resolving) return;
    final controller = _controller;
    if (controller == null) return;
    if (DateTime.now().isAfter(_deadline!)) {
      _poll?.cancel();
      _setMessage('未解析到该小红书号，请确认已登录并检查主页搜索是否显示该用户，然后点右上角重试。');
      return;
    }
    _resolving = true;
    try {
      final raw = await controller.evaluateJavascript(
        source: r'''
(function() {
  try {
    var state = window.__INITIAL_STATE__;
    var users = (state && state.search && state.search.userLists) ? state.search.userLists : [];
    var cards = [];
    var seen = {};
    var anchors = document.querySelectorAll('a[href*="/user/profile/"]');
    for (var i = 0; i < anchors.length; i++) {
      var a = anchors[i];
      var href = a.getAttribute('href') || '';
      var m = href.match(/\/user\/profile\/([0-9a-fA-F]{24})/);
      if (!m) continue;
      var id = m[1];
      if (seen[id]) continue;
      seen[id] = 1;
      var text = '';
      var el = a;
      for (var d = 0; d < 6 && el; d++) {
        var t = el.innerText || el.textContent || '';
        if (t && t.length >= 4) text = t;
        el = el.parentElement;
      }
      var name = '';
      var lines = text.split('\n').map(function(x) { return x.trim(); }).filter(function(x) { return x.length > 0; });
      for (var j = 0; j < lines.length; j++) {
        var line = lines[j];
        if (line.indexOf('小红书号') >= 0 || line.indexOf('粉丝') >= 0 || line.indexOf('关注') >= 0) continue;
        if (line.length <= 30) { name = line; break; }
      }
      cards.push({ id: id, text: text.slice(0, 600), href: href, name: name });
    }
    return JSON.stringify({ users: users, cards: cards });
  } catch (e) { return ""; }
})()
''',
      );
      dynamic decoded;
      if (raw is String && raw.isNotEmpty) {
        decoded = jsonDecode(raw);
      } else if (raw is Map || raw is List) {
        decoded = raw;
      }
      XiaohongshuUserMatch? match;
      if (decoded is Map) {
        match = findXiaohongshuUser(decoded['users'], widget.query);
        if (match == null && decoded['cards'] is List) {
          match = findXiaohongshuUserFromCards(
            List<dynamic>.from(decoded['cards'] as List),
            widget.query,
          );
        }
      } else if (decoded is List) {
        match = findXiaohongshuUser(decoded, widget.query);
      }
      if (match != null && isXiaohongshuUserId(match.userId)) {
        await _saveCookies(match.name);
        _finished = true;
        _poll?.cancel();
        if (mounted) Navigator.of(context).pop(match);
        return;
      }
    } catch (_) {
      // Keep polling while the page loads search results.
    } finally {
      _resolving = false;
    }
  }

  Future<void> _saveCookies(String name) async {
    try {
      final urls = [
        'https://www.xiaohongshu.com/',
        'https://edith.xiaohongshu.com/',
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
      if (!hasXiaohongshuSessionCookie(raw)) return;
      await _store.save(
        CookiePlatform.xiaohongshu,
        CookieRecord(
          cookie: raw,
          savedAt: DateTime.now(),
          account: name.isEmpty ? null : name,
        ),
      );
    } catch (_) {
      // Cookie persistence is best-effort; the user can still log in settings.
    }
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
    setState(() => _message = null);
    final url =
        'https://www.xiaohongshu.com/search_result?keyword=${Uri.encodeQueryComponent(widget.query)}&type=user';
    _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initialUrl =
        'https://www.xiaohongshu.com/search_result?keyword=${Uri.encodeQueryComponent(widget.query)}&type=user';
    return Scaffold(
      appBar: AppBar(
        title: const Text('解析小红书号'),
        actions: [TextButton(onPressed: _retry, child: const Text('重试'))],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  InAppWebView(
                    initialUrlRequest: URLRequest(url: WebUri(initialUrl)),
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
                  if (_pageLoading) const LinearProgressIndicator(minHeight: 2),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Text(
                _message ?? '正在搜索「${widget.query}」，加载到用户结果后会自动解析主页 ID。',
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
