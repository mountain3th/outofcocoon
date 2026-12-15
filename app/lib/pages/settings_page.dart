import 'package:material_ui/material_ui.dart';

import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/settings.dart';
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
        '连接成功，${overview.status.feeds.length} 位作者，${overview.status.pending} 条待推送。',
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
                const SizedBox(height: 10),
                TextField(
                  controller: _baseUrlController,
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
                    child: const Text('管理知乎 / B站 / RSS 订阅'),
                  ),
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
                Text('ReadHub 0.1.2', style: theme.textTheme.bodySmall),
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

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        letterSpacing: 1.2,
      ),
    );
  }
}
