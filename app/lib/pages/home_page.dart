import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../widgets/back_to_top_button.dart';
import '../widgets/feed_mix_view.dart';
import 'roam_page.dart';
import 'item_detail_page.dart';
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
  SubscriptionPlatform? _selectedPlatform;
  final _feedFilterState = FeedFilterState();
  final _scrollController = ScrollController();
  bool _showBackToTop = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    final show = _scrollController.hasClients && _scrollController.offset > 400;
    if (show == _showBackToTop) return;
    setState(() => _showBackToTop = show);
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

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

  Future<void> _openItem(ReadHubItem item) async {
    await AppScope.of(context).markItemRead(item.id);
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ItemDetailPage(item: item)));
  }

  void _dismissItem(ReadHubItem item) {
    AppScope.of(context).dismissItem(item.id);
  }

  void _blockSource(ReadHubItem item) {
    AppScope.of(context).blockSource(item.source);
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

  Future<void> _openRoam() async {
    final state = AppScope.of(context);
    final items = state.settings.isConfigured
        ? state.visibleItems(_overview?.items ?? const [])
        : state.visibleItems(state.local.items);
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => RoamPage(items: items)));
  }

  Future<void> _openSubscriptions() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SubscriptionsPage()));
  }

  void _onPlatformFilterChanged(SubscriptionPlatform? platform) {
    if (platform == _selectedPlatform) return;
    setState(() => _selectedPlatform = platform);
  }

  Future<void> _refreshLocal() async {
    final state = AppScope.of(context);
    await state.refreshLocal(platform: _selectedPlatform);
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
        scrollController: _scrollController,
        showBackToTop: _showBackToTop,
        onBackToTop: _scrollToTop,
        onRefresh: _refreshLocal,
        onSearch: _openSearch,
        onSettings: _openSettings,
        onRoam: _openRoam,
        refreshTooltip: _selectedPlatform == null
            ? '刷新全部平台'
            : '仅刷新${_selectedPlatform!.label}',
        onOpenSubscriptions: _openSubscriptions,
        onOpenItem: _openItem,
        onDismissItem: _dismissItem,
        onBlockSource: _blockSource,
        onPlatformFilterChanged: _onPlatformFilterChanged,
        filterState: _feedFilterState,
      );
    }
    return Scaffold(
      floatingActionButton: _showBackToTop
          ? BackToTopButton(onPressed: _scrollToTop)
          : null,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 56),
                children: [
                  _TopBar(
                    loading: _loading,
                    onRefresh: _load,
                    onSearch: _openSearch,
                    onRoam: _openRoam,
                    refreshTooltip: '刷新全部平台',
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
                    if (state.visibleItems(_overview!.items).isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          _overview!.items.isEmpty
                              ? '暂无条目。'
                              : '当前条目被「不感兴趣」或「屏蔽来源」隐藏，可在 设置 → 内容偏好 恢复。',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      )
                    else
                      FeedMixView(
                        items: state.visibleItems(_overview!.items),
                        readIds: state.readIds,
                        onOpenItem: _openItem,
                        onDismissItem: _dismissItem,
                        onBlockSource: _blockSource,
                        onPlatformFilterChanged: _onPlatformFilterChanged,
                        filterState: _feedFilterState,
                      ),
                    const SizedBox(height: 32),
                    Text(
                      '由后端定时采集',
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
    required this.onRoam,
    required this.refreshTooltip,
    required this.onSettings,
  });

  final bool loading;
  final Future<void> Function() onRefresh;
  final VoidCallback onSearch;
  final VoidCallback onRoam;
  final String refreshTooltip;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            '茧外 · OutOfCocoon',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        IconButton(
          tooltip: '随机漫游',
          onPressed: onRoam,
          visualDensity: VisualDensity.compact,
          color: theme.colorScheme.primary,
          icon: const Icon(Icons.casino_outlined, size: 20),
        ),
        IconButton(
          tooltip: '搜索',
          onPressed: onSearch,
          visualDensity: VisualDensity.compact,
          color: theme.colorScheme.primary,
          icon: const Icon(Icons.search_rounded, size: 20),
        ),
        IconButton(
          tooltip: refreshTooltip,
          onPressed: loading ? null : () => onRefresh(),
          visualDensity: VisualDensity.compact,
          color: loading
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.primary,
          icon: const Icon(Icons.refresh_rounded, size: 20),
        ),
        IconButton(
          tooltip: '设置',
          onPressed: onSettings,
          visualDensity: VisualDensity.compact,
          color: theme.colorScheme.primary,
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
    final itemCount = overview?.items.length ?? 0;
    final String title;
    if (hasError && status == null) {
      title = '连接失败';
    } else if (status == null) {
      title = '正在同步';
    } else if (itemCount == 0) {
      title = '还没有内容';
    } else {
      title = '每日新鲜事';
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
    required this.scrollController,
    required this.showBackToTop,
    required this.onBackToTop,
    required this.onRefresh,
    required this.onSearch,
    required this.onSettings,
    required this.onRoam,
    required this.refreshTooltip,
    required this.onOpenSubscriptions,
    required this.onOpenItem,
    required this.onDismissItem,
    required this.onBlockSource,
    required this.onPlatformFilterChanged,
    required this.filterState,
  });

  final AppState state;
  final ScrollController scrollController;
  final bool showBackToTop;
  final VoidCallback onBackToTop;
  final Future<void> Function() onRefresh;
  final VoidCallback onSearch;
  final VoidCallback onSettings;
  final VoidCallback onRoam;
  final String refreshTooltip;
  final VoidCallback onOpenSubscriptions;
  final Future<void> Function(ReadHubItem item) onOpenItem;
  final void Function(ReadHubItem item) onDismissItem;
  final void Function(ReadHubItem item) onBlockSource;
  final ValueChanged<SubscriptionPlatform?> onPlatformFilterChanged;
  final FeedFilterState filterState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final local = state.local;
    final allItems = local.items;
    final items = state.visibleItems(allItems);
    final refreshing = state.localRefreshing;
    final errors = [
      if (state.localError != null) state.localError!,
      ...local.errors,
    ];
    final now = DateTime.now();
    final title = items.isEmpty
        ? (allItems.isNotEmpty
              ? '内容已隐藏'
              : (refreshing ? '正在抓取本地内容' : '还没有本地内容'))
        : '每日新鲜事';
    return Scaffold(
      floatingActionButton: showBackToTop
          ? BackToTopButton(onPressed: onBackToTop)
          : null,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                controller: scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 56),
                children: [
                  _TopBar(
                    loading: refreshing,
                    onRefresh: onRefresh,
                    onSearch: onSearch,
                    onRoam: onRoam,
                    refreshTooltip: refreshTooltip,
                    onSettings: onSettings,
                  ),
                  const SizedBox(height: 36),
                  Text(
                    '${chineseDate(now)} · ${weekdayLabel(now)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 8),
                  Text(title, style: theme.textTheme.headlineSmall),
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
                            allItems.isNotEmpty
                                ? '当前条目被「不感兴趣」或「屏蔽来源」隐藏，可在 设置 → 内容偏好 恢复。'
                                : local.subscriptions.isEmpty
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
                    if (refreshing)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    const SizedBox(height: 16),
                    FeedMixView(
                      items: items,
                      readIds: state.readIds,
                      onOpenItem: onOpenItem,
                      onDismissItem: onDismissItem,
                      onBlockSource: onBlockSource,
                      onPlatformFilterChanged: onPlatformFilterChanged,
                      filterState: filterState,
                    ),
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
