import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../widgets/item_tile.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'subscriptions_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Overview? _overview;
  String? _error;
  bool _loading = true;
  int _requestId = 0;
  int _revision = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (_revision == state.revision) return;
    _revision = state.revision;
    if (!state.settings.isConfigured) {
      _loading = false;
      _overview = null;
      _error = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    if (!state.settings.isConfigured) return;
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final overview = await state.createApi().fetchOverview();
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _overview = overview;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = '加载失败：$error';
        _loading = false;
      });
    }
  }

  Future<void> _openUrl(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme) {
      _toast('链接无效');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) _toast('无法打开链接');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  Future<void> _openSearch() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
  }

  Future<void> _openSubscriptions() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SubscriptionsPage()));
  }

  Future<void> _refreshLocal() async {
    final state = AppScope.of(context);
    await state.refreshLocal();
    if (!mounted) return;
    if (state.localError != null) {
      _toast('本地抓取失败：${state.localError}');
    } else if (state.local.errors.isNotEmpty) {
      _toast(state.local.errors.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.settings.isConfigured) {
      return _LocalHomeView(
        state: state,
        onRefresh: _refreshLocal,
        onSearch: _openSearch,
        onSettings: _openSettings,
        onOpenSubscriptions: _openSubscriptions,
        onOpenUrl: _openUrl,
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 56),
                children: [
                  _TopBar(
                    loading: _loading,
                    onRefresh: _load,
                    onSearch: _openSearch,
                    onSettings: _openSettings,
                  ),
                  const SizedBox(height: 44),
                  _Header(overview: _overview, hasError: _error != null),
                  const SizedBox(height: 28),
                  const Divider(),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    _ErrorLine(
                      message: _error!,
                      onRetry: _load,
                      onSettings: _openSettings,
                    ),
                  ],
                  if (_overview == null)
                    _LoadingLine(loading: _loading)
                  else ...[
                    if (_error == null) const SizedBox(height: 4),
                    const SizedBox(height: 20),
                    _DigestBlock(digest: _overview!.digest),
                    const SizedBox(height: 28),
                    const Divider(),
                    const SizedBox(height: 20),
                    _ItemsSection(overview: _overview!, onOpenUrl: _openUrl),
                    const SizedBox(height: 32),
                    Text(
                      '每天 19:00 更新',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.loading,
    required this.onRefresh,
    required this.onSearch,
    required this.onSettings,
  });

  final bool loading;
  final Future<void> Function() onRefresh;
  final VoidCallback onSearch;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          'ReadHub',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.3),
        ),
        const Spacer(),
        IconButton(
          tooltip: '搜索',
          onPressed: onSearch,
          icon: const Icon(Icons.search_rounded, size: 20),
        ),
        IconButton(
          tooltip: '刷新',
          onPressed: loading ? null : () => onRefresh(),
          icon: const Icon(Icons.refresh_rounded, size: 20),
        ),
        IconButton(
          tooltip: '设置',
          onPressed: onSettings,
          icon: const Icon(Icons.settings_outlined, size: 20),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.overview, required this.hasError});

  final Overview? overview;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = DateTime.now();
    final status = overview?.status;
    final String title;
    if (hasError && status == null) {
      title = '连接失败';
    } else if (status == null) {
      title = '正在同步';
    } else if (status.pending > 0) {
      title = '有 ${status.pending} 条新动态';
    } else {
      title = '今天没有新动态';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${chineseDate(now)} · ${weekdayLabel(now)}',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        const SizedBox(height: 8),
        Text(title, style: theme.textTheme.headlineSmall),
        if (status != null) ...[
          const SizedBox(height: 6),
          Text(
            '${status.feeds.length} 位作者 · 最近同步 ${relativeTime(status.lastIngestAt)}',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ],
    );
  }
}

class _DigestBlock extends StatelessWidget {
  const _DigestBlock({required this.digest});

  final Digest? digest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (digest == null) {
      return Text(
        '今天还没有生成日报。',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '今日摘要',
          style: theme.textTheme.labelSmall?.copyWith(
            color: muted,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          digest!.subject.isEmpty ? '最新一期' : digest!.subject,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          digest!.summary?.trim().isNotEmpty == true
              ? digest!.summary!
              : '本期没有摘要。',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        Text(
          '${dateTimeLabel(digest!.sentAt ?? DateTime.now())} · ${digest!.itemCount} 条',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

class _ItemsSection extends StatelessWidget {
  const _ItemsSection({required this.overview, required this.onOpenUrl});

  final Overview overview;
  final Future<void> Function(String url) onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final items = overview.items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('条目', style: theme.textTheme.titleMedium),
            const Spacer(),
            Text(
              '${items.length}',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              '暂无条目。',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          )
        else
          for (var index = 0; index < items.length; index++) ...[
            ItemTile(
              item: items[index],
              onTap: () => onOpenUrl(items[index].url),
            ),
            if (index != items.length - 1) const Divider(),
          ],
      ],
    );
  }
}

class _LoadingLine extends StatelessWidget {
  const _LoadingLine({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (!loading) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 56),
      child: Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 1.5),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({
    required this.message,
    required this.onRetry,
    required this.onSettings,
  });

  final String message;
  final Future<void> Function() onRetry;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
        TextButton(onPressed: () => onRetry(), child: const Text('重试')),
        TextButton(onPressed: onSettings, child: const Text('设置')),
      ],
    );
  }
}

class _LocalHomeView extends StatelessWidget {
  const _LocalHomeView({
    required this.state,
    required this.onRefresh,
    required this.onSearch,
    required this.onSettings,
    required this.onOpenSubscriptions,
    required this.onOpenUrl,
  });

  final AppState state;
  final Future<void> Function() onRefresh;
  final VoidCallback onSearch;
  final VoidCallback onSettings;
  final VoidCallback onOpenSubscriptions;
  final Future<void> Function(String url) onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final local = state.local;
    final items = local.items;
    final refreshing = state.localRefreshing;
    final enabledCount = local.subscriptions
        .where((subscription) => subscription.enabled)
        .length;
    final errors = [
      if (state.localError != null) state.localError!,
      ...local.errors,
    ];
    final now = DateTime.now();
    final title = items.isEmpty
        ? (refreshing ? '正在抓取本地内容' : '还没有本地内容')
        : '本地 ${items.length} 条内容';
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 56),
                children: [
                  _TopBar(
                    loading: refreshing,
                    onRefresh: onRefresh,
                    onSearch: onSearch,
                    onSettings: onSettings,
                  ),
                  const SizedBox(height: 36),
                  Text(
                    '${chineseDate(now)} · ${weekdayLabel(now)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 8),
                  Text(title, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 6),
                  Text(
                    '$enabledCount 个订阅 · 最近同步 ${local.lastSyncAt == null ? '尚未同步' : relativeTime(local.lastSyncAt)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '本地模式：内容直接抓取自手机网络，未连接后端。',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  if (errors.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    for (final error in errors.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          error,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: onSettings,
                        child: const Text('检查抓取凭证'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Divider(),
                  if (refreshing && items.isEmpty)
                    const _LoadingLine(loading: true)
                  else if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            local.subscriptions.isEmpty
                                ? '还没有本地订阅。请先到「设置 → 订阅」添加知乎 / B站 / RSS 订阅，并在「抓取凭证」完成登录，然后回到首页刷新。'
                                : '点击下方按钮开始抓取。知乎/B站需要先在设置里的「抓取凭证」完成登录；想法和 RSS 可以直接抓取。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (local.subscriptions.isNotEmpty) ...[
                            FilledButton(
                              onPressed: () {
                                onRefresh();
                              },
                              child: const Text('立即抓取'),
                            ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: onOpenSubscriptions,
                              child: const Text('管理订阅'),
                            ),
                          ] else
                            FilledButton(
                              onPressed: onOpenSubscriptions,
                              child: const Text('管理订阅'),
                            ),
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: onSettings,
                            child: const Text('抓取凭证设置'),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text('条目', style: theme.textTheme.titleMedium),
                        const Spacer(),
                        Text(
                          '${items.length}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (var index = 0; index < items.length; index++) ...[
                      ItemTile(
                        item: items[index],
                        onTap: () => onOpenUrl(items[index].url),
                      ),
                      if (index != items.length - 1) const Divider(),
                    ],
                    const SizedBox(height: 32),
                    Text(
                      '数据仅保存在本机',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
