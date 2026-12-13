import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../widgets/brand.dart';
import '../widgets/item_card.dart';
import '../widgets/surface.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Overview? _overview;
  String? _error;
  bool _loading = true;
  int _requestId = 0;
  int _revision = -1;
  String _filter = 'all';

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
        _error = null;
        final validFilters = <String>{
          'all',
          'pending',
          ...ItemType.values
              .where((type) => overview.countType(type) > 0)
              .map((type) => type.value),
        };
        if (!validFilters.contains(_filter)) _filter = 'all';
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showDigest(Overview overview) {
    final digest = overview.digest;
    if (digest == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => _DigestSheet(digest: digest, onOpenUrl: _openUrl),
    );
  }

  List<ReadHubItem> _visibleItems(Overview overview) {
    return switch (_filter) {
      'pending' =>
        overview.items.where((item) => item.pending).toList(growable: false),
      'all' => overview.items,
      _ =>
        overview.items
            .where((item) => item.type.value == _filter)
            .toList(growable: false),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.settings.isConfigured) {
      return _Onboarding(onOpenSettings: widget.onOpenSettings);
    }
    final overview = _overview;
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        edgeOffset: 8,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Header(
                          overview: overview,
                          loading: _loading,
                          hasError: _error != null,
                          onRefresh: _load,
                          onOpenSettings: widget.onOpenSettings,
                        ),
                        const SizedBox(height: 22),
                        _Greeting(),
                        const SizedBox(height: 20),
                        if (_error != null) ...[
                          InlineError(
                            message: _error!,
                            onRetry: _load,
                            onSettings: widget.onOpenSettings,
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (overview == null)
                          _InitialLoading(loading: _loading, onRetry: _load)
                        else ...[
                          _DigestHero(
                            overview: overview,
                            onOpen: () => _showDigest(overview),
                          ),
                          const SizedBox(height: 14),
                          _Stats(overview: overview),
                          if (overview.status.feeds.isNotEmpty) ...[
                            const SizedBox(height: 28),
                            SectionHeader(
                              title: '订阅动态',
                              subtitle:
                                  '${overview.status.feeds.length} 位作者 · 采集于 ${relativeTime(overview.status.lastIngestAt)}',
                            ),
                            const SizedBox(height: 12),
                            _Feeds(feeds: overview.status.feeds),
                          ],
                          const SizedBox(height: 28),
                          SectionHeader(
                            title: '条目',
                            subtitle:
                                '${overview.items.length} 条已采集，${overview.status.pending} 条待推送',
                            trailing: _loading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 12),
                          _FilterBar(
                            overview: overview,
                            selected: _filter,
                            onSelected: (value) =>
                                setState(() => _filter = value),
                          ),
                          const SizedBox(height: 14),
                          _ItemsList(
                            items: _visibleItems(overview),
                            onOpenUrl: _openUrl,
                          ),
                        ],
                        const SizedBox(height: 30),
                        const _Footer(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.overview,
    required this.loading,
    required this.hasError,
    required this.onRefresh,
    required this.onOpenSettings,
  });

  final Overview? overview;
  final bool loading;
  final bool hasError;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final connected = overview != null && !hasError;
    final dotColor = hasError
        ? scheme.error
        : loading
        ? ReadHubColors.amber
        : connected
        ? const Color(0xFF3F9A6D)
        : scheme.outline;
    final label = hasError
        ? '连接异常'
        : loading
        ? '同步中'
        : connected
        ? '已连接'
        : '未连接';
    return Row(
      children: [
        const BrandLockup(),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StatusDot(color: dotColor, size: 7),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: '刷新',
          onPressed: loading ? null : () => onRefresh(),
          icon: const Icon(Icons.refresh_rounded),
        ),
        IconButton(
          tooltip: '设置',
          onPressed: onOpenSettings,
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${greeting(now)}，这是你的阅读时间',
          style: theme.textTheme.displaySmall?.copyWith(fontSize: 31),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: ReadHubColors.amber,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${chineseDate(now)} · ${weekdayLabel(now)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DigestHero extends StatelessWidget {
  const _DigestHero({required this.overview, required this.onOpen});

  final Overview overview;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final digest = overview.digest;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (digest == null) {
      return SurfaceCard(
        padding: const EdgeInsets.all(22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: ReadHubColors.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.hourglass_top_rounded,
                color: ReadHubColors.amber,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '第一期日报还在路上',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '每天 19:00 会把当天的新动态汇总成一封邮件，这里会同步显示摘要和条目。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final base = scheme.primary;
    final end = Color.lerp(
      base,
      Colors.black,
      theme.brightness == Brightness.dark ? 0.35 : 0.42,
    )!;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [base, end],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: base.withValues(alpha: 0.24),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Positioned(
              right: -38,
              top: -52,
              child: _Bubble(size: 170, opacity: 0.08),
            ),
            Positioned(
              right: 60,
              bottom: -46,
              child: _Bubble(size: 118, opacity: 0.06),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: Colors.white,
                              size: 13,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '最新日报',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        relativeTime(digest.sentAt),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    digest.subject.isEmpty ? '最新一期阅读摘要' : digest.subject,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      height: 1.28,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    digest.summary?.trim().isNotEmpty == true
                        ? digest.summary!
                        : '本期没有生成 LLM 综述，点开查看完整条目。',
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.82),
                      height: 1.62,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Icon(
                        Icons.article_outlined,
                        color: Colors.white70,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${digest.itemCount} 条动态',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        onPressed: onOpen,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: end,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        icon: const Icon(Icons.menu_book_rounded, size: 17),
                        label: const Text('阅读摘要'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: opacity),
          width: 18,
        ),
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.overview});

  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final status = overview.status;
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            icon: Icons.mark_email_unread_outlined,
            value: '${status.pending}',
            label: '待推送',
            accent: ReadHubColors.amber,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCard(
            icon: Icons.people_alt_outlined,
            value: '${status.feeds.length}',
            label: '订阅作者',
            accent: const Color(0xFF3F6FAE),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCard(
            icon: Icons.sync_rounded,
            value: shortRelativeTime(status.lastIngestAt),
            label: '最近采集',
            accent: const Color(0xFF3F9A6D),
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 13),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accent),
          const SizedBox(height: 12),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Feeds extends StatelessWidget {
  const _Feeds({required this.feeds});

  final List<FeedStatus> feeds;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: feeds
          .map((feed) {
            return Container(
              padding: const EdgeInsets.fromLTRB(11, 8, 12, 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.8),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StatusDot(
                    color: feed.healthy
                        ? const Color(0xFF3F9A6D)
                        : scheme.error,
                    size: 7,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    feed.name,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${feed.itemCount}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (!feed.healthy) ...[
                    const SizedBox(width: 5),
                    Tooltip(
                      message: feed.lastError ?? '',
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 14,
                        color: scheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            );
          })
          .toList(growable: false),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.overview,
    required this.selected,
    required this.onSelected,
  });

  final Overview overview;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final pending = overview.items.where((item) => item.pending).length;
    final options = <(String, String)>[
      ('all', '全部 ${overview.items.length}'),
      ('pending', '待推送 $pending'),
      ...ItemType.values
          .where((type) => overview.countType(type) > 0)
          .map(
            (type) => (type.value, '${type.label} ${overview.countType(type)}'),
          ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: options
            .map((option) {
              final isSelected = option.$1 == selected;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(option.$2),
                  selected: isSelected,
                  showCheckmark: false,
                  onSelected: (_) => onSelected(option.$1),
                  labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: isSelected
                          ? Colors.transparent
                          : Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}

class _ItemsList extends StatelessWidget {
  const _ItemsList({required this.items, required this.onOpenUrl});

  final List<ReadHubItem> items;
  final Future<void> Function(String url) onOpenUrl;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.inbox_rounded,
        title: '这里还没有条目',
        message: '新动态会在每小时采集后出现，稍后再来看看。',
      );
    }
    return Column(
      children: [
        for (var index = 0; index < items.length; index++) ...[
          ReadHubItemCard(
            item: items[index],
            onTap: () => onOpenUrl(items[index].url),
          ),
          if (index != items.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _InitialLoading extends StatelessWidget {
  const _InitialLoading({required this.loading, required this.onRetry});

  final bool loading;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!loading) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: '暂时没有拿到数据',
        message: '检查服务是否启动，以及设置里的地址和 Token 是否正确。',
        action: FilledButton.icon(
          onPressed: () => onRetry(),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('重试'),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 54),
      alignment: Alignment.center,
      child: Column(
        children: [
          const SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(height: 14),
          Text(
            '正在同步你的阅读流…',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        children: [
          const BrandMark(size: 28),
          const SizedBox(height: 8),
          Text(
            'ReadHub · 每天 19:00 汇总一次',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _DigestSheet extends StatelessWidget {
  const _DigestSheet({required this.digest, required this.onOpenUrl});

  final Digest digest;
  final Future<void> Function(String url) onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return FractionallySizedBox(
      heightFactor: 0.82,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  digest.subject.isEmpty ? '最新日报' : digest.subject,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${dateTimeLabel(digest.sentAt ?? DateTime.now())} · ${digest.itemCount} 条动态',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
              children: [
                if (digest.summary?.trim().isNotEmpty == true) ...[
                  Container(
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Text(
                      digest.summary!,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.7),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                for (final item in digest.items) ...[
                  ReadHubItemCard(item: item, onTap: () => onOpenUrl(item.url)),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Onboarding extends StatelessWidget {
  const _Onboarding({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 36),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const BrandLockup(),
                const SizedBox(height: 44),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Icon(
                    Icons.link_rounded,
                    color: scheme.primary,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  '连接你的\n私人阅读流',
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontSize: 38,
                    height: 1.16,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '填入 ReadHub 服务地址和 API Token，就能在手机、平板和电脑上查看每天的知乎摘要。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 28),
                const _Step(
                  index: '01',
                  text: '在 .env 中设置 API_TOKEN，并启动 readhub-digest',
                ),
                const SizedBox(height: 12),
                const _Step(index: '02', text: '手机与电脑访问同一网络，或通过 Tailscale 连接'),
                const SizedBox(height: 12),
                const _Step(index: '03', text: '输入服务地址和 Token，开始阅读'),
                const SizedBox(height: 30),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onOpenSettings,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: const Text('去设置连接'),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Token 只保存在本机，不会上传到第三方。',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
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

class _Step extends StatelessWidget {
  const _Step({required this.index, required this.text});

  final String index;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Text(
            index,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
