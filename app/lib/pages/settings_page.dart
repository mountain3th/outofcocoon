import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../core/cookie_utils.dart';
import '../data/app_state.dart';
import '../data/cookie_validator.dart';
import '../data/local_cookie_store.dart';
import '../data/local_fetch/local_http.dart';
import '../data/local_fetch/local_xiaohongshu.dart';
import '../data/local_fetch/local_zhihu.dart';
import '../data/settings.dart';
import 'cookie_login_page.dart';
import 'subscriptions_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _credentialStore = LocalCredentialStore();
  CookieRecord? _zhihuRecord;
  CookieRecord? _bilibiliRecord;
  CookieRecord? _weiboRecord;
  CookieRecord? _xiaohongshuRecord;
  bool _credentialsLoading = true;
  bool _credentialsUnavailable = false;
  String? _credentialMessage;
  bool _credentialMessageIsError = false;
  final Set<CookiePlatform> _expiredCredentials = <CookiePlatform>{};
  final Set<CookiePlatform> _validatingCredentials = <CookiePlatform>{};
  int _validationGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (!_supportsCookieLogin()) {
      _credentialsLoading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCredentials();
    });
  }

  Future<void> _openSubscriptions() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SubscriptionsPage()));
  }

  Future<void> _loadCredentials() async {
    try {
      final zhihu = await _credentialStore.load(CookiePlatform.zhihu);
      final bilibili = await _credentialStore.load(CookiePlatform.bilibili);
      final weibo = await _credentialStore.load(CookiePlatform.weibo);
      final xiaohongshu = await _credentialStore.load(
        CookiePlatform.xiaohongshu,
      );
      if (!mounted) return;
      final generation = ++_validationGeneration;
      setState(() {
        _zhihuRecord = zhihu;
        _bilibiliRecord = bilibili;
        _weiboRecord = weibo;
        _xiaohongshuRecord = xiaohongshu;
        _credentialsLoading = false;
        _credentialsUnavailable = false;
        _expiredCredentials.clear();
        _validatingCredentials.clear();
      });
      unawaited(
        _validateCredentials(generation, {
          CookiePlatform.zhihu: zhihu,
          CookiePlatform.bilibili: bilibili,
          CookiePlatform.weibo: weibo,
          CookiePlatform.xiaohongshu: xiaohongshu,
        }),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _credentialsLoading = false;
        _credentialsUnavailable = true;
      });
    }
  }

  Future<void> _validateCredentials(
    int generation,
    Map<CookiePlatform, CookieRecord?> records,
  ) async {
    final entries = records.entries
        .where((entry) => entry.value != null)
        .toList(growable: false);
    if (entries.isEmpty) return;
    if (mounted && generation == _validationGeneration) {
      setState(() {
        _validatingCredentials.addAll(entries.map((entry) => entry.key));
      });
    }
    await Future.wait(
      entries.map((entry) async {
        final expired = await _isCookieExpired(entry.key, entry.value!.cookie);
        if (!mounted || generation != _validationGeneration) return;
        setState(() {
          _validatingCredentials.remove(entry.key);
          if (expired == true) {
            _expiredCredentials.add(entry.key);
          } else {
            _expiredCredentials.remove(entry.key);
          }
        });
      }),
    );
  }

  Future<bool?> _isCookieExpired(CookiePlatform platform, String cookie) async {
    try {
      switch (platform) {
        case CookiePlatform.zhihu:
          final http = DirectHttp();
          try {
            final client = ZhihuClient(http: http, cookiesRaw: cookie);
            final valid = await client.validateSession();
            return valid == null ? null : !valid;
          } finally {
            http.close();
          }
        case CookiePlatform.bilibili:
          final result = await validateBilibiliCookie(cookie: cookie);
          return result.expired ? true : null;
        case CookiePlatform.weibo:
          final result = await validateWeiboCookie(cookie: cookie);
          return result.expired ? true : null;
        case CookiePlatform.xiaohongshu:
          final http = DirectHttp();
          try {
            final client = XiaohongshuClient(
              http: http,
              cookie: cookie,
              allowWebViewFallback: false,
            );
            final valid = await client.validateSession();
            return valid == null ? null : !valid;
          } finally {
            http.close();
          }
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> _openLogin(CookiePlatform platform) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CookieLoginPage(platform: platform),
      ),
    );
    if (!mounted) return;
    if (saved == true) {
      setState(() {
        _credentialMessage = '${platform.label} Cookie 已保存到本机安全存储。';
        _credentialMessageIsError = false;
      });
      await _loadCredentials();
    }
  }

  Future<void> _clearCredential(CookiePlatform platform) async {
    try {
      await _credentialStore.clear(platform);
      if (!mounted) return;
      setState(() {
        _credentialMessage = '${platform.label} Cookie 已清除。';
        _credentialMessageIsError = false;
      });
      await _loadCredentials();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _credentialMessage = '清除 ${platform.label} Cookie 失败，请重试。';
        _credentialMessageIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final supportsCookieLogin = _supportsCookieLogin();
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
              children: [
                const _Label('订阅'),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _openSubscriptions,
                    child: const Text('管理订阅'),
                  ),
                ),
                const SizedBox(height: 34),
                const _Label('抓取凭证'),
                const SizedBox(height: 8),
                if (!supportsCookieLogin)
                  Text(
                    '内置登录仅支持 Android / iOS / macOS / Windows 原生端；Web 与 Linux 端无法使用 WebView 读取登录 Cookie。',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  )
                else ...[
                  Text(
                    '用于 App 端直连抓取。Cookie 只保存在本机安全存储，不会上传或写入日志。',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 4),
                  _CredentialTile(
                    platform: CookiePlatform.zhihu,
                    record: _zhihuRecord,
                    loading: _credentialsLoading,
                    unavailable: _credentialsUnavailable,
                    expired: _expiredCredentials.contains(CookiePlatform.zhihu),
                    validating: _validatingCredentials.contains(
                      CookiePlatform.zhihu,
                    ),
                    onLogin: () {
                      _openLogin(CookiePlatform.zhihu);
                    },
                    onClear: () {
                      _clearCredential(CookiePlatform.zhihu);
                    },
                  ),
                  _CredentialTile(
                    platform: CookiePlatform.bilibili,
                    record: _bilibiliRecord,
                    loading: _credentialsLoading,
                    unavailable: _credentialsUnavailable,
                    expired: _expiredCredentials.contains(
                      CookiePlatform.bilibili,
                    ),
                    validating: _validatingCredentials.contains(
                      CookiePlatform.bilibili,
                    ),
                    onLogin: () {
                      _openLogin(CookiePlatform.bilibili);
                    },
                    onClear: () {
                      _clearCredential(CookiePlatform.bilibili);
                    },
                  ),
                  _CredentialTile(
                    platform: CookiePlatform.weibo,
                    record: _weiboRecord,
                    loading: _credentialsLoading,
                    unavailable: _credentialsUnavailable,
                    expired: _expiredCredentials.contains(CookiePlatform.weibo),
                    validating: _validatingCredentials.contains(
                      CookiePlatform.weibo,
                    ),
                    onLogin: () {
                      _openLogin(CookiePlatform.weibo);
                    },
                    onClear: () {
                      _clearCredential(CookiePlatform.weibo);
                    },
                  ),
                  _CredentialTile(
                    platform: CookiePlatform.xiaohongshu,
                    record: _xiaohongshuRecord,
                    loading: _credentialsLoading,
                    unavailable: _credentialsUnavailable,
                    expired: _expiredCredentials.contains(
                      CookiePlatform.xiaohongshu,
                    ),
                    validating: _validatingCredentials.contains(
                      CookiePlatform.xiaohongshu,
                    ),
                    onLogin: () {
                      _openLogin(CookiePlatform.xiaohongshu);
                    },
                    onClear: () {
                      _clearCredential(CookiePlatform.xiaohongshu);
                    },
                  ),
                  if (_credentialMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _credentialMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _credentialMessageIsError
                              ? theme.colorScheme.error
                              : muted,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 34),
                const _Label('内容偏好'),
                const SizedBox(height: 8),
                if (state.readIds.isEmpty &&
                    state.dismissedCount == 0 &&
                    state.blockedSources.isEmpty)
                  Text(
                    '还没有已读、隐藏或屏蔽记录。首页条目右上角「更多」可以选择不感兴趣或屏蔽来源。',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  )
                else ...[
                  Text(
                    '已读 ${state.readIds.length} 条 · 已隐藏 ${state.dismissedCount} 条 · 已屏蔽来源 ${state.blockedSources.length} 个',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  if (state.blockedSources.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final source in state.blockedSources)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '已屏蔽：$source',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              state.unblockSource(source);
                            },
                            child: const Text('取消屏蔽'),
                          ),
                        ],
                      ),
                  ],
                  Wrap(
                    spacing: 8,
                    children: [
                      if (state.dismissedCount > 0)
                        TextButton(
                          onPressed: () {
                            state.restoreDismissed();
                          },
                          child: const Text('恢复已隐藏条目'),
                        ),
                      if (state.readIds.isNotEmpty)
                        TextButton(
                          onPressed: () {
                            state.clearReadHistory();
                          },
                          child: const Text('清除已读记录'),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 34),
                const _Label('自动更新'),
                const SizedBox(height: 8),
                DropdownButtonFormField<AutoRefreshInterval>(
                  key: const ValueKey('auto-refresh-interval-dropdown'),
                  initialValue: state.settings.autoRefreshInterval,
                  decoration: const InputDecoration(labelText: '后台自动更新'),
                  items: [
                    for (final interval in AutoRefreshInterval.values)
                      DropdownMenuItem(
                        value: interval,
                        child: Text(interval.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) state.setAutoRefreshInterval(value);
                  },
                ),
                const SizedBox(height: 4),
                Text(
                  state.settings.autoRefreshInterval.duration == null
                      ? '已关闭自动更新，仍可在首页手动刷新。'
                      : '应用运行时按所选间隔在后台抓取已启用订阅；Android / iOS 会注册系统后台任务，应用关闭后由系统按间隔（可能被延后）唤醒；回到应用时会检查是否已到更新时间。',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 34),
                const _Label('外观'),
                const SizedBox(height: 8),
                DropdownButtonFormField<AppThemeMode>(
                  initialValue: state.settings.themeMode,
                  decoration: const InputDecoration(labelText: '主题'),
                  items: const [
                    DropdownMenuItem(
                      value: AppThemeMode.system,
                      child: Text('跟随系统'),
                    ),
                    DropdownMenuItem(
                      value: AppThemeMode.light,
                      child: Text('浅色'),
                    ),
                    DropdownMenuItem(
                      value: AppThemeMode.dark,
                      child: Text('深色'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) state.setThemeMode(value);
                  },
                ),
                const SizedBox(height: 44),
                const _Label('关于'),
                const SizedBox(height: 8),
                Text('OutOfCocoon 0.1.3', style: theme.textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(
                  '抓取凭证与已读记录仅保存在本机。',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CredentialTile extends StatelessWidget {
  const _CredentialTile({
    required this.platform,
    required this.record,
    required this.loading,
    required this.unavailable,
    required this.expired,
    required this.validating,
    required this.onLogin,
    required this.onClear,
  });

  final CookiePlatform platform;
  final CookieRecord? record;
  final bool loading;
  final bool unavailable;
  final bool expired;
  final bool validating;
  final VoidCallback onLogin;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final String status;
    if (loading) {
      status = '读取中…';
    } else if (unavailable) {
      status = '当前平台安全存储不可用';
    } else if (record == null) {
      status = '未保存';
    } else if (expired) {
      status = '已过期，请重新登录';
    } else if (validating) {
      status = '正在校验登录状态… · ${_formatSavedAt(record!.savedAt)}';
    } else {
      final account = record!.account;
      status =
          '已保存${account == null ? '' : '（$account）'} · ${_formatSavedAt(record!.savedAt)}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${platform.label} Cookie',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: expired ? theme.colorScheme.error : muted,
                    fontWeight: expired ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: loading || unavailable ? null : onLogin,
            child: Text(record == null ? '登录获取' : '重新登录'),
          ),
          if (record != null && !unavailable)
            IconButton(
              tooltip: '清除',
              onPressed: loading ? null : onClear,
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
        ],
      ),
    );
  }
}

bool _supportsCookieLogin() {
  if (kIsWeb) return false;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => true,
    _ => false,
  };
}

String _formatSavedAt(DateTime time) {
  final local = time.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour:$minute';
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.2,
      ),
    );
  }
}
