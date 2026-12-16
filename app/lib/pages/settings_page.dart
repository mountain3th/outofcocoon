import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../core/cookie_utils.dart';
import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/local_cookie_store.dart';
import '../data/settings.dart';
import 'cookie_login_page.dart';
import 'subscriptions_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _baseUrlController = TextEditingController();
  final _tokenController = TextEditingController();
  bool _initialized = false;
  bool _obscureToken = true;
  bool _saving = false;
  bool _testing = false;
  String? _message;
  bool _isError = false;

  final _credentialStore = LocalCredentialStore();
  CookieRecord? _zhihuRecord;
  CookieRecord? _bilibiliRecord;
  CookieRecord? _weiboRecord;
  CookieRecord? _xiaohongshuRecord;
  bool _credentialsLoading = true;
  bool _credentialsUnavailable = false;
  String? _credentialMessage;
  bool _credentialMessageIsError = false;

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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    final settings = AppScope.of(context).settings;
    _baseUrlController.text = settings.baseUrl;
    _tokenController.text = settings.token;
    _initialized = true;
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  String? _validate() {
    final raw = _baseUrlController.text.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return '请输入完整的 http(s) 地址。';
    }
    if (_tokenController.text.trim().isEmpty) return 'API Token 不能为空。';
    return null;
  }

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      _setMessage(error, isError: true);
      return;
    }
    final state = AppScope.of(context);
    setState(() => _saving = true);
    try {
      await state.saveSettings(
        state.settings.copyWith(
          baseUrl: _baseUrlController.text.trim(),
          token: _tokenController.text.trim(),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) _setMessage('保存失败：$error', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    final error = _validate();
    if (error != null) {
      _setMessage(error, isError: true);
      return;
    }
    setState(() {
      _testing = true;
      _message = null;
    });
    try {
      final api = ReadHubApi(
        baseUrl: _baseUrlController.text.trim(),
        token: _tokenController.text.trim(),
      );
      final overview = await api.fetchOverview();
      if (!mounted) return;
      _setMessage(
        '连接成功，${overview.status.feeds.length} 位作者，${overview.items.length} 条内容。',
      );
    } on ApiException catch (error) {
      if (mounted) _setMessage(error.message, isError: true);
    } catch (error) {
      if (mounted) _setMessage('连接失败：$error', isError: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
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
      setState(() {
        _zhihuRecord = zhihu;
        _bilibiliRecord = bilibili;
        _weiboRecord = weibo;
        _xiaohongshuRecord = xiaohongshu;
        _credentialsLoading = false;
        _credentialsUnavailable = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _credentialsLoading = false;
        _credentialsUnavailable = true;
      });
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

  void _setMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _isError = isError;
    });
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
                const _Label('连接'),
                const SizedBox(height: 6),
                Text(
                  '可选。未填写 API Token 时使用本地模式：在下方「抓取凭证」登录后即可直接抓取和浏览。',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _baseUrlController,
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '服务地址',
                    hintText: 'http://127.0.0.1:8787',
                  ),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: _tokenController,
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  obscureText: _obscureToken,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'API Token',
                    suffixIcon: IconButton(
                      tooltip: _obscureToken ? '显示' : '隐藏',
                      onPressed: () =>
                          setState(() => _obscureToken = !_obscureToken),
                      icon: Icon(
                        _obscureToken
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    TextButton(
                      onPressed: _testing ? null : _test,
                      child: _testing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                              ),
                            )
                          : const Text('测试连接'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                              ),
                            )
                          : const Text('保存'),
                    ),
                  ],
                ),
                if (_message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _message!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _isError ? theme.colorScheme.error : muted,
                    ),
                  ),
                ],
                const SizedBox(height: 34),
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
                  'Token 仅保存在本机，请求通过 Authorization 头发送。',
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
    required this.onLogin,
    required this.onClear,
  });

  final CookiePlatform platform;
  final CookieRecord? record;
  final bool loading;
  final bool unavailable;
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
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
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
