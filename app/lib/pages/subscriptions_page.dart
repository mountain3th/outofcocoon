import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/app_state.dart';
import '../core/profile_url.dart';
import '../core/weibo_search.dart';
import '../core/xiaohongshu_search.dart';
import '../data/models.dart';
import '../data/recommended_sources.dart';
import 'weibo_resolve_page.dart';
import 'xiaohongshu_resolve_page.dart';

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({super.key});

  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  List<Subscription> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    if (!mounted) return;
    setState(() {
      _items = state.local.subscriptions;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AddSubscriptionPage()),
    );
    if (added == true && mounted) {
      AppScope.of(context).subscriptionsChanged();
      await _load();
    }
  }

  bool _isRecommendedAdded(RecommendedSource source, List<Subscription> subs) {
    return subs.any(
      (subscription) =>
          subscription.platform == source.platform &&
          subscription.identifier == source.identifier,
    );
  }

  int _addedCount(RecommendedCollection collection, List<Subscription> subs) {
    return collection.items
        .where((source) => _isRecommendedAdded(source, subs))
        .length;
  }

  Future<void> _addRecommendedSource(RecommendedSource source) async {
    final state = AppScope.of(context);
    if (_isRecommendedAdded(source, state.local.subscriptions)) return;
    try {
      await state.addLocalSubscription(
        platform: source.platform,
        name: source.name,
        identifier: source.identifier,
        source: source.source,
      );
      unawaited(state.refreshLocal(platform: source.platform));
      if (!mounted) return;
      setState(() => _items = state.local.subscriptions);
      state.subscriptionsChanged();
      _showMessage('已添加「${source.name}」，正在后台抓取。');
    } catch (error) {
      if (mounted) _showMessage('添加失败：$error');
    }
  }

  Future<void> _addCollection(RecommendedCollection collection) async {
    final state = AppScope.of(context);
    final platforms = <SubscriptionPlatform>{};
    var added = 0;
    for (final source in collection.items) {
      if (_isRecommendedAdded(source, state.local.subscriptions)) continue;
      try {
        await state.addLocalSubscription(
          platform: source.platform,
          name: source.name,
          identifier: source.identifier,
          source: source.source,
        );
        added++;
        platforms.add(source.platform);
      } catch (_) {}
    }
    if (added > 0 && platforms.isNotEmpty) {
      unawaited(() async {
        for (final platform in platforms) {
          await state.refreshLocal(platform: platform);
        }
      }());
    }
    if (!mounted) return;
    setState(() => _items = state.local.subscriptions);
    state.subscriptionsChanged();
    _showMessage(
      added == 0
          ? '合集「${collection.title}」已全部添加。'
          : '已添加合集「${collection.title}」的 $added 个源，正在后台抓取。',
    );
  }

  Future<void> _toggle(Subscription subscription, bool enabled) async {
    final state = AppScope.of(context);
    try {
      await state.setLocalSubscriptionEnabled(subscription.id, enabled);
      if (!mounted) return;
      setState(() {
        _items = state.local.subscriptions;
      });
      state.subscriptionsChanged();
    } catch (error) {
      if (mounted) _showMessage('操作失败：$error');
    }
  }

  Future<void> _delete(Subscription subscription) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除订阅？'),
        content: Text('${subscription.name} 将不再采集。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final state = AppScope.of(context);
    try {
      await state.deleteLocalSubscription(subscription.id);
      if (!mounted) return;
      setState(() {
        _items = state.local.subscriptions;
      });
      state.subscriptionsChanged();
    } catch (error) {
      if (mounted) _showMessage('删除失败：$error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: const Text('订阅'),
        actions: [
          IconButton(
            tooltip: '添加订阅',
            onPressed: _add,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
                children: [
                  const _SectionLabel('推荐合集'),
                  const SizedBox(height: 4),
                  Text(
                    '每个合集包含多个免登录订阅，点「添加合集」整包加入并后台抓取；展开可查看包含的源。',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 8),
                  for (final collection in kRecommendedCollections)
                    _CollectionCard(
                      collection: collection,
                      addedCount: _addedCount(collection, _items),
                      isSourceAdded: (source) =>
                          _isRecommendedAdded(source, _items),
                      onAddCollection: () => _addCollection(collection),
                      onAddSource: _addRecommendedSource,
                    ),
                  const SizedBox(height: 18),
                  const Divider(),
                  const SizedBox(height: 12),
                  const _SectionLabel('我的订阅'),
                  const SizedBox(height: 4),
                  if (_error != null) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                        TextButton(onPressed: _load, child: const Text('重试')),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (_loading && _items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 64),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 1.5),
                        ),
                      ),
                    )
                  else if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 48),
                      child: Column(
                        children: [
                          Text(
                            '还没有手动订阅，可从上方合集一键添加。',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: _add,
                            child: const Text('添加自定义订阅'),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Text(
                      '${_items.length} 个订阅',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 4),
                    for (var index = 0; index < _items.length; index++) ...[
                      _SubscriptionRow(
                        subscription: _items[index],
                        onToggle: (enabled) => _toggle(_items[index], enabled),
                        onDelete: () => _delete(_items[index]),
                      ),
                      if (index != _items.length - 1) const Divider(),
                    ],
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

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

class _CollectionCard extends StatefulWidget {
  const _CollectionCard({
    required this.collection,
    required this.addedCount,
    required this.isSourceAdded,
    required this.onAddCollection,
    required this.onAddSource,
  });

  final RecommendedCollection collection;
  final int addedCount;
  final bool Function(RecommendedSource source) isSourceAdded;
  final VoidCallback onAddCollection;
  final ValueChanged<RecommendedSource> onAddSource;

  @override
  State<_CollectionCard> createState() => _CollectionCardState();
}

class _CollectionCardState extends State<_CollectionCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final collection = widget.collection;
    final total = collection.items.length;
    final allAdded = widget.addedCount >= total;
    final platforms = collection.items
        .map((item) => item.platform.label)
        .toSet()
        .join(' / ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _expanded = !_expanded),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                collection.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              _expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 18,
                              color: muted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          collection.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$total 个订阅 · $platforms',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (allAdded)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '已添加',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  FilledButton(
                    onPressed: widget.onAddCollection,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    child: Text(widget.addedCount == 0 ? '添加合集' : '补齐合集'),
                  ),
              ],
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 8),
              child: Column(
                children: [
                  for (final source in collection.items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            widget.isSourceAdded(source)
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            size: 16,
                            color: widget.isSourceAdded(source)
                                ? theme.colorScheme.primary
                                : muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${source.name}（${source.platform.label} · ${source.sourceLabel}）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          if (!widget.isSourceAdded(source))
                            TextButton(
                              onPressed: () => widget.onAddSource(source),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              child: const Text('添加'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SubscriptionRow extends StatelessWidget {
  const _SubscriptionRow({
    required this.subscription,
    required this.onToggle,
    required this.onDelete,
  });

  final Subscription subscription;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${subscription.platform.label} · ${subscription.sourcesLabel}',
                  style: theme.textTheme.labelSmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 3),
                Text(subscription.name, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  subscription.identifier,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          Switch(value: subscription.enabled, onChanged: onToggle),
          IconButton(
            tooltip: '删除',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

class AddSubscriptionPage extends StatefulWidget {
  const AddSubscriptionPage({super.key});

  @override
  State<AddSubscriptionPage> createState() => _AddSubscriptionPageState();
}

class _AddSubscriptionPageState extends State<AddSubscriptionPage> {
  final _nameController = TextEditingController();
  final _identifierController = TextEditingController();
  final _identifierFocus = FocusNode();
  SubscriptionPlatform _platform = SubscriptionPlatform.bilibili;
  String _source = 'dynamic';
  bool _saving = false;
  bool _resolvingName = false;
  int _nameRequestId = 0;
  String? _autoName;
  String? _lastLookupKey;
  String? _error;

  static const _sources = <SubscriptionPlatform, List<(String, String)>>{
    SubscriptionPlatform.zhihu: [
      ('activities', '动态'),
      ('answers', '回答'),
      ('posts', '文章'),
      ('pins', '想法'),
    ],
    SubscriptionPlatform.bilibili: [
      ('dynamic', '动态'),
      ('video', '视频'),
      ('article', '图文'),
    ],
    SubscriptionPlatform.weibo: [('statuses', '微博')],
    SubscriptionPlatform.xiaohongshu: [('notes', '笔记')],
    SubscriptionPlatform.xiaoyuzhou: [('episodes', '单集')],
    SubscriptionPlatform.douban: [('statuses', '广播')],
    SubscriptionPlatform.rss: [('rss', 'RSS')],
  };

  @override
  void initState() {
    super.initState();
    _identifierFocus.addListener(_onIdentifierFocusChanged);
  }

  @override
  void dispose() {
    _identifierFocus.removeListener(_onIdentifierFocusChanged);
    _identifierFocus.dispose();
    _nameController.dispose();
    _identifierController.dispose();
    super.dispose();
  }

  void _onIdentifierFocusChanged() {
    if (_identifierFocus.hasFocus) {
      _lastLookupKey = null;
    } else {
      _lookupNameForCurrent();
    }
  }

  void _invalidateNameLookup() {
    _nameRequestId++;
    _lastLookupKey = null;
    if (_resolvingName && mounted) {
      setState(() => _resolvingName = false);
    }
  }

  void _lookupNameForCurrent() {
    if (_saving || _resolvingName) return;
    final identifier = _identifierController.text.trim();
    if (identifier.isEmpty || _nameController.text.trim().isNotEmpty) {
      return;
    }
    final key = '${_platform.value}:$identifier';
    if (_lastLookupKey == key) return;
    _lastLookupKey = key;
    _lookupName(identifier, ++_nameRequestId);
  }

  String get _hint => switch (_platform) {
    SubscriptionPlatform.zhihu =>
      '粘贴主页 URL 或填 ID，例如 https://www.zhihu.com/people/xiao-peng-61-47',
    SubscriptionPlatform.bilibili =>
      '粘贴主页 URL 或填 UID，例如 https://space.bilibili.com/293191032',
    SubscriptionPlatform.weibo => '可填微博 UID、用户名或主页链接，例如 https://weibo.com/u/2803301701 或 https://weibo.com/n/用户名（需先登录微博）',
    SubscriptionPlatform.xiaohongshu => '粘贴主页 URL 或用户 ID，例如 https://www.xiaohongshu.com/user/profile/<id>（需先登录小红书）',
    SubscriptionPlatform.xiaoyuzhou =>
      '粘贴播客链接或 ID，例如 https://www.xiaoyuzhoufm.com/podcast/<id>',
    SubscriptionPlatform.douban =>
      '粘贴豆瓣主页 URL 或用户名，例如 https://www.douban.com/people/ahbei/',
    SubscriptionPlatform.rss => '完整 feed 地址，例如 https://example.com/feed.xml',
  };

  String get _identifierHint => switch (_platform) {
    SubscriptionPlatform.zhihu => '主页 URL 或知乎 ID',
    SubscriptionPlatform.bilibili => '主页 URL 或 B站 UID',
    SubscriptionPlatform.weibo => '微博 UID / 用户名 / 主页链接',
    SubscriptionPlatform.xiaohongshu => '小红书号 / 主页链接 / 用户 ID',
    SubscriptionPlatform.xiaoyuzhou => '播客链接或小宇宙 ID',
    SubscriptionPlatform.douban => '主页 URL 或豆瓣用户名',
    SubscriptionPlatform.rss => 'RSS URL',
  };

  void _detectFromInput(String value) {
    _invalidateNameLookup();
    if (_autoName != null && _nameController.text.trim() == _autoName) {
      _nameController.clear();
      _autoName = null;
    }
    final match = detectProfileUrl(value);
    if (match != null) {
      final defaultSource = _sources[match.platform]!.first.$1;
      final nextSource =
          match.source ??
          (match.platform == _platform ? _source : defaultSource);
      if (match.platform != _platform || nextSource != _source) {
        setState(() {
          _platform = match.platform;
          _source = nextSource;
          _error = null;
        });
      }
    }
  }

  void _changePlatform(SubscriptionPlatform? platform) {
    if (platform == null) return;
    _invalidateNameLookup();
    setState(() {
      _platform = platform;
      _source = _sources[platform]!.first.$1;
      _error = null;
    });
  }

  Future<void> _lookupName(String identifier, int requestId) async {
    if (mounted) setState(() => _resolvingName = true);
    final name = await AppScope.of(context)
        .resolveSubscriptionName(_platform, identifier);
    if (!mounted || requestId != _nameRequestId) return;
    setState(() {
      _resolvingName = false;
      if (name != null &&
          name.trim().isNotEmpty &&
          _nameController.text.trim().isEmpty) {
        final resolved = name.trim();
        _autoName = resolved;
        _nameController.text = resolved;
      }
    });
  }

  String _fallbackName(String identifier) {
    if (_platform == SubscriptionPlatform.rss) return identifier;
    try {
      return resolveLocalIdentifier(_platform, identifier);
    } catch (_) {
      return identifier;
    }
  }

  Future<void> _submit() async {
    var identifier = _identifierController.text.trim();
    if (identifier.isEmpty) {
      setState(() => _error = '主页 URL 或 ID 不能为空。');
      return;
    }
    _invalidateNameLookup();
    setState(() {
      _saving = true;
      _error = null;
    });
    final state = AppScope.of(context);
    try {
      if (_platform == SubscriptionPlatform.xiaohongshu) {
        identifier = resolveLocalIdentifier(_platform, identifier);
        if (!isXiaohongshuUserId(identifier)) {
          if (!mounted) return;
          final resolved = await Navigator.of(context)
              .push<XiaohongshuUserMatch>(
                MaterialPageRoute<XiaohongshuUserMatch>(
                  builder: (_) => XiaohongshuResolvePage(query: identifier),
                ),
              );
          if (!mounted) return;
          if (resolved == null) {
            setState(() {
              _saving = false;
              _error = '未能解析该小红书号，请确认页面已登录并搜索到用户主页后重试。';
            });
            return;
          }
          identifier = resolved.userId;
          _identifierController.text = identifier;
          if (_nameController.text.trim().isEmpty &&
              resolved.name.trim().isNotEmpty) {
            _nameController.text = resolved.name.trim();
          }
        }
      }
      if (_platform == SubscriptionPlatform.weibo) {
        identifier = resolveLocalIdentifier(_platform, identifier);
        if (!isWeiboUid(identifier)) {
          var resolved = await state.resolveWeiboUsername(identifier);
          if (resolved == null || !isWeiboUid(resolved.uid)) {
            if (!mounted) return;
            resolved = await Navigator.of(context).push<WeiboUserMatch>(
              MaterialPageRoute<WeiboUserMatch>(
                builder: (_) => WeiboResolvePage(query: identifier),
              ),
            );
          }
          if (!mounted) return;
          if (resolved == null) {
            setState(() {
              _saving = false;
              _error = '未能解析该微博用户名，请确认页面已登录并能打开用户主页后重试。';
            });
            return;
          }
          identifier = resolved.uid;
          _identifierController.text = identifier;
          if (_nameController.text.trim().isEmpty &&
              resolved.name != null &&
              resolved.name!.trim().isNotEmpty) {
            _nameController.text = resolved.name!.trim();
          }
        }
      }
      var name = _nameController.text.trim();
      if (name.isEmpty) {
        setState(() => _resolvingName = true);
        final resolved = await state.resolveSubscriptionName(
          _platform,
          identifier,
        );
        name = (resolved ?? '').trim();
        if (name.isEmpty) name = _fallbackName(identifier).trim();
        if (!mounted) return;
        _nameController.text = name;
        setState(() => _resolvingName = false);
      }
      await state.addLocalSubscription(
        platform: _platform,
        name: name,
        identifier: identifier,
        source: _source,
      );
      // Fetch in the background so adding a subscription returns immediately.
      unawaited(state.refreshLocal(platform: _platform));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Invalid argument(s): ', '');
          _saving = false;
          _resolvingName = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final sources = _sources[_platform]!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('添加订阅'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  )
                : const Text('添加'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
              children: [
                DropdownButtonFormField<SubscriptionPlatform>(
                  initialValue: _platform,
                  decoration: const InputDecoration(labelText: '平台'),
                  items: [
                    for (final platform in SubscriptionPlatform.values)
                      DropdownMenuItem(
                        value: platform,
                        child: Text(platform.label),
                      ),
                  ],
                  onChanged: _changePlatform,
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _nameController,
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  onChanged: (value) {
                    if (_autoName != null && value.trim() != _autoName) {
                      _autoName = null;
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '显示名称（可选）',
                    hintText: '留空自动从主页提取',
                    suffixIcon: _resolvingName
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _identifierController,
                  focusNode: _identifierFocus,
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  keyboardType: _platform == SubscriptionPlatform.bilibili
                      ? TextInputType.number
                      : TextInputType.url,
                  decoration: InputDecoration(
                    labelText: _identifierHint,
                    hintText: _hint,
                  ),
                  onChanged: _detectFromInput,
                  onSubmitted: (_) => _lookupNameForCurrent(),
                ),
                if (_platform != SubscriptionPlatform.rss &&
                    sources.length > 1) ...[
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    key: ValueKey(_platform),
                    initialValue: _source,
                    decoration: const InputDecoration(labelText: '来源'),
                    items: [
                      for (final source in sources)
                        DropdownMenuItem(
                          value: source.$1,
                          child: Text(source.$2),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _source = value);
                    },
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  _hint,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 26),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    onPressed: _saving ? null : _submit,
                    child: const Text('添加订阅'),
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
