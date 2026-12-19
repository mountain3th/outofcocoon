import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
  SubscriptionPlatform? _selectedPlatform;
  final _feedFilterState = FeedFilterState();
  final _scrollController = ScrollController();
  bool _showBackToTop = false;
  final _filterHeaderVisible = ValueNotifier<bool>(true);
  double _lastScrollOffset = 0;
  double _scrollDirectionDelta = 0;
  bool _showHistory = false;
  bool _onboardingChecked = false;
  bool _autoRefreshRequested = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_onboardingChecked) return;
    final state = AppScope.of(context);
    if (!state.loaded) return;
    _onboardingChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = AppScope.of(context);
      if (state.shouldShowOnboarding) {
        _showOnboarding();
      } else {
        _autoRefreshIfNeeded();
      }
    });
  }

  void _autoRefreshIfNeeded() {
    if (_autoRefreshRequested) return;
    final state = AppScope.of(context);
    if (!state.loaded) return;
    if (!state.local.subscriptions.any(
      (subscription) => subscription.enabled,
    )) {
      return;
    }
    _autoRefreshRequested = true;
    final neededPlatforms = state.platformsNeedingAutoRefresh();
    if (neededPlatforms.isEmpty) return;
    unawaited(state.refreshLocal(platforms: neededPlatforms));
  }

  Future<void> _showOnboarding() async {
    final action = await showDialog<_OnboardingAction>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const _OnboardingDialog(),
    );
    if (!mounted) return;
    await AppScope.of(context).completeOnboarding();
    if (!mounted) return;
    if (action == _OnboardingAction.subscriptions) {
      await _openSubscriptions();
    } else if (action == _OnboardingAction.credentials) {
      await _openSettings();
    }
    if (!mounted) return;
    _autoRefreshIfNeeded();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _filterHeaderVisible.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final showBackToTop = offset > 400;
    var nextHeaderVisible = _filterHeaderVisible.value;
    final delta = offset - _lastScrollOffset;
    _lastScrollOffset = offset;
    if (offset <= 24) {
      _scrollDirectionDelta = 0;
      nextHeaderVisible = true;
    } else if (delta != 0) {
      if ((delta > 0 && _scrollDirectionDelta < 0) ||
          (delta < 0 && _scrollDirectionDelta > 0)) {
        _scrollDirectionDelta = 0;
      }
      _scrollDirectionDelta += delta;
      if (_scrollDirectionDelta > 10) {
        nextHeaderVisible = false;
        _scrollDirectionDelta = 0;
      } else if (_scrollDirectionDelta < -8) {
        nextHeaderVisible = true;
        _scrollDirectionDelta = 0;
      }
    }
    if (nextHeaderVisible != _filterHeaderVisible.value) {
      _filterHeaderVisible.value = nextHeaderVisible;
    }
    if (showBackToTop != _showBackToTop) {
      setState(() => _showBackToTop = showBackToTop);
    }
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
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
    final items = state.visibleItems(state.local.items);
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
    final beforeIds = state.local.items.map((item) => item.id).toSet();
    await state.refreshLocal(platform: _selectedPlatform);
    if (!mounted) return;
    final unmutedErrors = state.local.feedErrors
        .where((error) => !state.isErrorMuted(error.key))
        .toList(growable: false);
    if (state.localError != null && !state.isErrorMuted('__local__')) {
      _toast('本地抓取失败：${state.localError}');
    } else if (unmutedErrors.isNotEmpty) {
      _toast(unmutedErrors.first.display);
    } else {
      final afterIds = state.local.items.map((item) => item.id).toSet();
      final added = afterIds.difference(beforeIds).length;
      _toast(added > 0 ? '刷新完成，新增 $added 条内容' : '刷新完成，暂无新内容');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return _LocalHomeView(
      state: state,
      scrollController: _scrollController,
      showBackToTop: _showBackToTop,
      headerVisible: _filterHeaderVisible,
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
      showHistory: _showHistory,
      onShowHistory: () => setState(() => _showHistory = true),
      onShowToday: () => setState(() => _showHistory = false),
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
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.6,
                    ),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  'assets/branding/app_icon.png',
                  key: const ValueKey('brand-icon'),
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '茧外',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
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
          tooltip: loading ? '正在刷新…' : refreshTooltip,
          onPressed: loading ? null : () => onRefresh(),
          visualDensity: VisualDensity.compact,
          color: loading
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.primary,
          icon: loading
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.primary,
                  ),
                )
              : const Icon(Icons.refresh_rounded, size: 20),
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

class _LocalHomeView extends StatelessWidget {
  const _LocalHomeView({
    required this.state,
    required this.scrollController,
    required this.showBackToTop,
    required this.headerVisible,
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
    required this.showHistory,
    required this.onShowHistory,
    required this.onShowToday,
  });

  final AppState state;
  final ScrollController scrollController;
  final bool showBackToTop;
  final ValueNotifier<bool> headerVisible;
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
  final bool showHistory;
  final VoidCallback onShowHistory;
  final VoidCallback onShowToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final local = state.local;
    final allItems = local.items;
    final visibleItems = state.visibleItems(allItems);
    final now = DateTime.now();
    bool isToday(DateTime? time) {
      if (time == null) return false;
      final localTime = time.toLocal();
      return localTime.year == now.year &&
          localTime.month == now.month &&
          localTime.day == now.day;
    }

    final todayItems = visibleItems
        .where((item) => isToday(item.displayTime))
        .toList(growable: false);
    final historyCount = visibleItems.length - todayItems.length;
    final items = showHistory ? visibleItems : todayItems;
    final refreshing = state.localRefreshing;
    final errorNotices = <({String key, String text})>[
      if (state.localError != null && !state.isErrorMuted('__local__'))
        (key: '__local__', text: state.localError!),
      for (final error in local.feedErrors)
        if (!state.isErrorMuted(error.key))
          (key: error.key, text: error.display),
    ];
    final emptyState = Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            allItems.isEmpty
                ? (local.subscriptions.isEmpty
                      ? '还没有本地订阅。可在「设置 → 订阅」的推荐源里一键添加常用源，或手动添加自己的订阅；需要登录的平台请先在「抓取凭证」登录。'
                      : '点击下方按钮开始抓取。知乎/B站需要先在设置里的「抓取凭证」完成登录；想法和 RSS 可以直接抓取。')
                : visibleItems.isEmpty
                ? (local.subscriptions.any(
                        (subscription) => !subscription.enabled,
                      )
                      ? '当前没有可显示内容：部分订阅已停用或条目被隐藏，可在 设置 → 订阅 重新启用，或到 内容偏好 恢复隐藏条目。'
                      : '当前条目被「不感兴趣」或「屏蔽来源」隐藏，可在 设置 → 内容偏好 恢复。')
                : '今天暂无新内容。',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 20),
          if (!showHistory && historyCount > 0) ...[
            OutlinedButton.icon(
              onPressed: onShowHistory,
              icon: const Icon(Icons.history_rounded, size: 18),
              label: Text('回看历史数据（$historyCount 条）'),
            ),
            const SizedBox(height: 10),
          ],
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
          ] else ...[
            FilledButton(
              onPressed: onOpenSubscriptions,
              child: const Text('添加推荐源'),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: onOpenSubscriptions,
              child: const Text('管理订阅'),
            ),
          ],
          const SizedBox(height: 6),
          TextButton(onPressed: onSettings, child: const Text('抓取凭证设置')),
        ],
      ),
    );
    final firstNotice = errorNotices.isEmpty ? null : errorNotices.first;
    final noticeText = firstNotice == null
        ? null
        : errorNotices.length > 1
        ? '${firstNotice.text}（另有 ${errorNotices.length - 1} 条）'
        : firstNotice.text;
    return Scaffold(
      floatingActionButton: showBackToTop
          ? BackToTopButton(onPressed: onBackToTop)
          : null,
      bottomNavigationBar: firstNotice == null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                key: const ValueKey('error-notice-bar'),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  border: Border(
                    top: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        noticeText!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        state.muteError(firstNotice.key);
                      },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('不再提醒'),
                    ),
                    IconButton(
                      tooltip: '检查抓取凭证',
                      onPressed: onSettings,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.settings_outlined, size: 18),
                    ),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: onRefresh,
                    displacement: 16,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned.fill(
                          child: items.isNotEmpty
                              ? FeedMixView(
                                  key: ValueKey(
                                    showHistory ? 'feed-history' : 'feed-today',
                                  ),
                                  items: items,
                                  showHeader: false,
                                  standaloneScroll: true,
                                  listPadding: const EdgeInsets.fromLTRB(
                                    24,
                                    116,
                                    24,
                                    56,
                                  ),
                                  readIds: state.readIds,
                                  onOpenItem: onOpenItem,
                                  onDismissItem: onDismissItem,
                                  onBlockSource: onBlockSource,
                                  onPlatformFilterChanged:
                                      onPlatformFilterChanged,
                                  filterState: filterState,
                                  scrollController: scrollController,
                                  priorityIds: local.frontItemIds,
                                  trailing: showHistory
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                            bottom: 12,
                                          ),
                                          child: Center(
                                            child: OutlinedButton.icon(
                                              onPressed: onShowToday,
                                              icon: const Icon(
                                                Icons.today_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('仅看今天'),
                                            ),
                                          ),
                                        )
                                      : historyCount > 0
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                            bottom: 12,
                                          ),
                                          child: Center(
                                            child: OutlinedButton.icon(
                                              onPressed: onShowHistory,
                                              icon: const Icon(
                                                Icons.history_rounded,
                                                size: 18,
                                              ),
                                              label: Text(
                                                '回看历史数据（$historyCount 条）',
                                              ),
                                            ),
                                          ),
                                        )
                                      : null,
                                )
                              : ListView(
                                  controller: scrollController,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    24,
                                    76,
                                    24,
                                    56,
                                  ),
                                  children: [
                                    if (refreshing)
                                      const _LoadingLine(loading: true)
                                    else
                                      emptyState,
                                  ],
                                ),
                        ),
                        if (items.isNotEmpty && refreshing)
                          const Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: RepaintBoundary(
                            child: ValueListenableBuilder<bool>(
                              valueListenable: headerVisible,
                              builder: (context, visible, _) {
                                return IgnorePointer(
                                  ignoring: !visible,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) {
                                      final tween = Tween<Offset>(
                                        begin: const Offset(0, -1),
                                        end: Offset.zero,
                                      );
                                      return SlideTransition(
                                        position: tween.animate(animation),
                                        child: child,
                                      );
                                    },
                                    child: visible
                                        ? Material(
                                            key: const ValueKey(
                                              'filter-header-visible',
                                            ),
                                            color: theme.colorScheme.surface,
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                        24,
                                                        16,
                                                        24,
                                                        4,
                                                      ),
                                                  child: _TopBar(
                                                    loading: refreshing,
                                                    onRefresh: onRefresh,
                                                    onSearch: onSearch,
                                                    onRoam: onRoam,
                                                    refreshTooltip:
                                                        refreshTooltip,
                                                    onSettings: onSettings,
                                                  ),
                                                ),
                                                if (items.isNotEmpty)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.fromLTRB(
                                                          24,
                                                          6,
                                                          24,
                                                          8,
                                                        ),
                                                    child: FeedFilterHeader(
                                                      items: items,
                                                      filters: filterState,
                                                      onPlatformChanged:
                                                          onPlatformFilterChanged,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          )
                                        : const SizedBox.shrink(
                                            key: ValueKey(
                                              'filter-header-hidden',
                                            ),
                                          ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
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
}

enum _OnboardingAction { skip, subscriptions, credentials }

class _OnboardingDialog extends StatelessWidget {
  const _OnboardingDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/branding/app_icon.png',
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '欢迎使用茧外',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '茧外在手机本地直接抓取和浏览内容，不需要服务器，也不需要注册账号。',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 16),
              const _OnboardingStep(
                icon: Icons.auto_awesome_outlined,
                title: '先添加常用合集',
                description: '在「订阅」顶部选一个免登录合集，B站、小宇宙、豆瓣等源一键加入并后台抓取。',
              ),
              const _OnboardingStep(
                icon: Icons.lock_open_rounded,
                title: '需要登录的平台',
                description: '知乎、微博、小红书先在「抓取凭证」用内置网页登录，Cookie 只保存在本机。',
              ),
              const _OnboardingStep(
                icon: Icons.today_rounded,
                title: '只看今天的新内容',
                description: '首页默认只展示当天条目，点底部「回看历史数据」再查看旧内容；下拉即可刷新。',
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(_OnboardingAction.subscriptions),
                  child: const Text('去添加推荐合集'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_OnboardingAction.credentials),
                  child: const Text('去登录抓取凭证'),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_OnboardingAction.skip),
                  child: const Text('先逛逛'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingStep extends StatelessWidget {
  const _OnboardingStep({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
