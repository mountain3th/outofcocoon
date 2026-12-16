import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cookie_utils.dart';
import '../data/cookie_validator.dart';
import '../data/local_cookie_store.dart';

/// Opens Zhihu / Bilibili login in a WebView, then extracts cookies through
/// the platform cookie manager and stores them in secure storage.
class CookieLoginPage extends StatefulWidget {
  const CookieLoginPage({super.key, required this.platform, this.store});

  final CookiePlatform platform;
  final LocalCredentialStore? store;

  @override
  State<CookieLoginPage> createState() => _CookieLoginPageState();
}

class _CookieLoginPageState extends State<CookieLoginPage> {
  late final LocalCredentialStore _store =
      widget.store ?? LocalCredentialStore();
  InAppWebViewController? _controller;
  Completer<void>? _pageLoadCompleter;
  bool _pageLoading = true;
  bool _busy = false;
  String? _message;
  bool _isError = false;

  Future<String> _readCookieHeader() async {
    final urls = switch (widget.platform) {
      CookiePlatform.zhihu => const [
        'https://www.zhihu.com/',
        'https://api.zhihu.com/',
      ],
      CookiePlatform.bilibili => const [
        'https://www.bilibili.com/',
        'https://passport.bilibili.com/',
        'https://api.bilibili.com/',
      ],
      CookiePlatform.weibo => const [
        'https://m.weibo.cn/',
        'https://weibo.com/',
        'https://passport.weibo.com/',
      ],
      CookiePlatform.xiaohongshu => const [
        'https://www.xiaohongshu.com/',
        'https://www.xiaohongshu.com/explore',
      ],
    };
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
    return mergeBrowserCookies(entries);
  }

  Future<void> _visitAndWait(String url) async {
    final controller = _controller;
    if (controller == null) return;
    final completer = Completer<void>();
    _pageLoadCompleter = completer;
    try {
      await controller.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    } catch (_) {
      // Wait for timeout below; the caller will re-check cookies.
    }
    try {
      await completer.future.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      // Page load may still be in progress; give JS a moment then re-check.
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  }

  void _setMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _isError = isError;
    });
  }

  Future<void> _finish() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      var rawCookie = await _readCookieHeader();
      if (widget.platform == CookiePlatform.zhihu) {
        var check = checkZhihuCookie(rawCookie);
        // Logged-in session may not have gone through the zse-ck challenge
        // yet; visiting /explore lets Zhihu's script set __zse_ck.
        if (check.hasSession && check.missing.contains('__zse_ck')) {
          _setMessage('正在刷新安全校验 Cookie…');
          await _visitAndWait('https://www.zhihu.com/explore');
          rawCookie = await _readCookieHeader();
          check = checkZhihuCookie(rawCookie);
        }
        if (!check.isComplete) {
          final hint = !check.hasSession
              ? '请先在页面完成知乎登录（未检测到登录态 z_c0）。'
              : '未检测到完整 Cookie，缺少：${check.missing.join('、')}。请等待页面加载完成后重试。';
          _setMessage(hint, isError: true);
          return;
        }
        await _store.save(
          CookiePlatform.zhihu,
          CookieRecord(cookie: rawCookie, savedAt: DateTime.now()),
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
        return;
      }

      if (widget.platform == CookiePlatform.weibo) {
        final result = await validateWeiboCookie(cookie: rawCookie);
        if (!result.valid) {
          _setMessage(result.message, isError: true);
          return;
        }
        await _store.save(
          CookiePlatform.weibo,
          CookieRecord(
            cookie: rawCookie,
            savedAt: DateTime.now(),
            account: result.account,
          ),
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
        return;
      }

      if (widget.platform == CookiePlatform.xiaohongshu) {
        if (!hasXiaohongshuSessionCookie(rawCookie)) {
          _setMessage('未检测到 web_session，请先在页面完成小红书登录。', isError: true);
          return;
        }
        await _store.save(
          CookiePlatform.xiaohongshu,
          CookieRecord(cookie: rawCookie, savedAt: DateTime.now()),
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
        return;
      }

      if (!hasBilibiliSessionCookie(rawCookie)) {
        _setMessage('未检测到 SESSDATA，请先在页面完成 B站登录。', isError: true);
        return;
      }
      final result = await validateBilibiliCookie(cookie: rawCookie);
      if (!result.valid) {
        _setMessage(result.message, isError: true);
        return;
      }
      await _store.save(
        CookiePlatform.bilibili,
        CookieRecord(
          cookie: rawCookie,
          savedAt: DateTime.now(),
          account: result.uname,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      _setMessage('读取或保存 Cookie 失败，请重试。', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = '登录${widget.platform.label}';
    if (kIsWeb) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('内置登录仅支持 Android / iOS 原生 App。'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: _busy ? null : _finish,
            child: _busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  )
                : const Text('完成'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  InAppWebView(
                    initialUrlRequest: URLRequest(
                      url: WebUri(widget.platform.loginUrl),
                    ),
                    initialSettings: InAppWebViewSettings(
                      userAgent: cookieScraperUserAgent,
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      databaseEnabled: true,
                      thirdPartyCookiesEnabled: true,
                      supportZoom: true,
                      useHybridComposition: true,
                      isInspectable: kDebugMode,
                    ),
                    onWebViewCreated: (controller) {
                      _controller = controller;
                    },
                    onLoadStart: (controller, url) {
                      if (mounted) setState(() => _pageLoading = true);
                    },
                    onLoadStop: (controller, url) {
                      if (mounted) setState(() => _pageLoading = false);
                      final completer = _pageLoadCompleter;
                      if (completer != null && !completer.isCompleted) {
                        completer.complete();
                      }
                    },
                  ),
                  if (_pageLoading) const LinearProgressIndicator(minHeight: 2),
                ],
              ),
            ),
            if (_message != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                color: _isError
                    ? theme.colorScheme.errorContainer
                    : theme.colorScheme.surfaceContainerHighest,
                child: Text(
                  _message!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _isError
                        ? theme.colorScheme.onErrorContainer
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Text(
                '登录完成后点击右上角“完成”。Cookie 仅保存在本机安全存储中，不会上传。',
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
