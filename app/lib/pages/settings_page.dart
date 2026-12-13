import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/settings.dart';
import '../widgets/surface.dart';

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
  String? _testMessage;
  bool _testOk = false;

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
      return '服务地址需要是完整的 http(s) URL，例如 http://127.0.0.1:8787';
    }
    if (_tokenController.text.trim().isEmpty) {
      return 'API Token 不能为空';
    }
    return null;
  }

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      _showMessage(error);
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
      _showMessage('已保存，正在刷新阅读流');
    } catch (error) {
      if (mounted) _showMessage('保存失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    final error = _validate();
    if (error != null) {
      setState(() {
        _testOk = false;
        _testMessage = error;
      });
      return;
    }
    setState(() {
      _testing = true;
      _testMessage = null;
    });
    try {
      final api = ReadHubApi(
        baseUrl: _baseUrlController.text.trim(),
        token: _tokenController.text.trim(),
      );
      final overview = await api.fetchOverview();
      if (!mounted) return;
      setState(() {
        _testOk = true;
        _testMessage =
            '连接成功 · ${overview.status.feeds.length} 位作者 · ${overview.status.pending} 条待推送';
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testMessage = '连接失败：$error';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _pasteToken() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      _showMessage('剪贴板里没有文本');
      return;
    }
    _tokenController.text = text;
    setState(() => _testMessage = null);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '设置',
                  style: theme.textTheme.displaySmall?.copyWith(fontSize: 34),
                ),
                const SizedBox(height: 6),
                Text(
                  '连接服务、调整外观，以及一点网络说明。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 28),
                const SectionHeader(
                  title: '连接',
                  subtitle: 'ReadHub 服务地址与 API Token',
                ),
                const SizedBox(height: 12),
                SurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _baseUrlController,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: '服务地址',
                          hintText: 'http://127.0.0.1:8787',
                          prefixIcon: Icon(Icons.dns_outlined),
                        ),
                        onChanged: (_) {
                          if (_testMessage != null) {
                            setState(() => _testMessage = null);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _QuickFill(
                            label: '本机',
                            onTap: () => _setBaseUrl('http://127.0.0.1:8787'),
                          ),
                          _QuickFill(
                            label: 'Android 模拟器',
                            onTap: () => _setBaseUrl('http://10.0.2.2:8787'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _tokenController,
                        obscureText: _obscureToken,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'API Token',
                          hintText: '.env 里的 API_TOKEN',
                          prefixIcon: const Icon(Icons.key_rounded),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: _obscureToken ? '显示' : '隐藏',
                                onPressed: () => setState(
                                  () => _obscureToken = !_obscureToken,
                                ),
                                icon: Icon(
                                  _obscureToken
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                              IconButton(
                                tooltip: '从剪贴板粘贴',
                                onPressed: _pasteToken,
                                icon: const Icon(Icons.content_paste_rounded),
                              ),
                            ],
                          ),
                        ),
                        onChanged: (_) {
                          if (_testMessage != null) {
                            setState(() => _testMessage = null);
                          }
                        },
                      ),
                      if (_testMessage != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (_testOk
                                        ? const Color(0xFF3F9A6D)
                                        : scheme.error)
                                    .withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _testOk
                                    ? Icons.check_circle_rounded
                                    : Icons.error_outline_rounded,
                                size: 18,
                                color: _testOk
                                    ? const Color(0xFF3F9A6D)
                                    : scheme.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _testMessage!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: _testOk
                                        ? const Color(0xFF2F7A55)
                                        : scheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _testing ? null : _test,
                              icon: _testing
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.wifi_tethering_rounded,
                                      size: 19,
                                    ),
                              label: const Text('测试连接'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _saving ? null : _save,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.check_rounded, size: 19),
                              label: const Text('保存'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                const SectionHeader(title: '外观', subtitle: '跟随系统，或固定浅色 / 深色'),
                const SizedBox(height: 12),
                SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<AppThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AppThemeMode.system,
                          icon: Icon(Icons.brightness_auto_rounded, size: 18),
                          label: Text('跟随系统'),
                        ),
                        ButtonSegment(
                          value: AppThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined, size: 18),
                          label: Text('浅色'),
                        ),
                        ButtonSegment(
                          value: AppThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined, size: 18),
                          label: Text('深色'),
                        ),
                      ],
                      selected: {state.settings.themeMode},
                      onSelectionChanged: (selection) =>
                          state.setThemeMode(selection.first),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const SectionHeader(title: '网络', subtitle: '跨设备访问时需要额外注意'),
                const SizedBox(height: 12),
                SurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      const _InfoRow(
                        icon: Icons.laptop_mac_rounded,
                        title: '电脑 / 浏览器',
                        body: '直接使用 http://127.0.0.1:8787；Flutter Web 已支持跨域访问。',
                      ),
                      Divider(
                        height: 24,
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                      const _InfoRow(
                        icon: Icons.phone_android_rounded,
                        title: '手机 / 平板',
                        body:
                            '把 docker-compose.yml 的 8787 映射到局域网，或通过 Tailscale 访问，再填写对应的 http 地址。',
                      ),
                      Divider(
                        height: 24,
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                      const _InfoRow(
                        icon: Icons.lock_outline_rounded,
                        title: 'Token 安全',
                        body:
                            'API_TOKEN 只保存在本机偏好设置中，请求通过 Authorization 头发送，不写入日志。',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Center(
                  child: Text(
                    'ReadHub Client · 0.1.0',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _setBaseUrl(String value) {
    _baseUrlController.text = value;
    setState(() => _testMessage = null);
  }
}

class _QuickFill extends StatelessWidget {
  const _QuickFill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
      avatar: const Icon(Icons.bolt_rounded, size: 15),
      visualDensity: VisualDensity.compact,
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: ReadHubColors.seed.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 18, color: ReadHubColors.seed),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
