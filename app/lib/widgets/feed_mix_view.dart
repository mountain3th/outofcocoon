import 'package:material_ui/material_ui.dart';

import '../core/feed_mix.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'item_tile.dart';

class FeedFilterState {
  String? channel;
  SubscriptionPlatform? platform;
  ItemType? type;
}

class _FeedFilters {
  const _FeedFilters({this.channel, this.type});

  final String? channel;
  final ItemType? type;
}

/// Shared home feed browser: filters live in a compact right-aligned sheet
/// instead of taking three inline rows. Main list is ordered by publish time
/// (每日新鲜事, newest first).
class FeedMixView extends StatefulWidget {
  const FeedMixView({
    super.key,
    required this.items,
    required this.onOpenItem,
    this.readIds = const {},
    this.onDismissItem,
    this.onBlockSource,
    this.onPlatformFilterChanged,
    this.filterState,
    this.scrollController,
    this.pageSize = 20,
  });

  final List<ReadHubItem> items;
  final Future<void> Function(ReadHubItem item) onOpenItem;
  final Set<String> readIds;
  final void Function(ReadHubItem item)? onDismissItem;
  final void Function(ReadHubItem item)? onBlockSource;
  final ValueChanged<SubscriptionPlatform?>? onPlatformFilterChanged;
  final FeedFilterState? filterState;
  final ScrollController? scrollController;
  final int pageSize;

  @override
  State<FeedMixView> createState() => _FeedMixViewState();
}

class _FeedMixViewState extends State<FeedMixView> {
  String? _channel;
  SubscriptionPlatform? _platform;
  ItemType? _type;
  late int _visibleCount = widget.pageSize;
  bool _loadingMore = false;
  int _loadGeneration = 0;
  bool _headerVisible = true;
  double _lastScrollOffset = 0;
  double _scrollDirectionDelta = 0;

  @override
  void initState() {
    super.initState();
    final state = widget.filterState;
    if (state != null) {
      _channel = state.channel;
      _platform = state.platform;
      _type = state.type;
    }
    widget.scrollController?.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.scrollController?.removeListener(_onScroll);
    super.dispose();
  }

  void _resetPagination() {
    _loadGeneration++;
    _visibleCount = widget.pageSize;
    _loadingMore = false;
  }

  void _onScroll() {
    if (!mounted) return;
    final controller = widget.scrollController;
    if (controller == null || !controller.hasClients) return;
    final position = controller.position;
    final offset = position.pixels;
    var nextHeaderVisible = _headerVisible;
    final delta = offset - _lastScrollOffset;
    _lastScrollOffset = offset;
    if (offset <= 24) {
      _scrollDirectionDelta = 0;
      nextHeaderVisible = true;
    } else if (delta != 0) {
      // Accumulate sub-pixel / slow drag movements so the header still
      // responds consistently to slow pulls in either direction.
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
    if (nextHeaderVisible != _headerVisible) {
      setState(() => _headerVisible = nextHeaderVisible);
    }
    if (_loadingMore) return;
    if (position.maxScrollExtent <= 0) return;
    if (offset >= position.maxScrollExtent - 320) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    final filtered = _filteredItems;
    if (_visibleCount >= filtered.length) return;
    final generation = _loadGeneration;
    setState(() => _loadingMore = true);
    // Yield a frame (and give the footer spinner time to be visible) before
    // appending the next page, keeping scrolling smooth.
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _visibleCount = (_visibleCount + widget.pageSize).clamp(
        0,
        filtered.length,
      );
      _loadingMore = false;
    });
  }

  void _syncFilterState() {
    final state = widget.filterState;
    if (state == null) return;
    state.channel = _channel;
    state.platform = _platform;
    state.type = _type;
  }

  @override
  void didUpdateWidget(covariant FeedMixView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController?.removeListener(_onScroll);
      widget.scrollController?.addListener(_onScroll);
      if (widget.scrollController?.hasClients ?? false) {
        _lastScrollOffset = widget.scrollController!.offset;
      }
    }
    if (oldWidget.items != widget.items) {
      var filtersChanged = false;
      if (_channel != null && !_availableChannels.contains(_channel)) {
        _channel = null;
        filtersChanged = true;
      }
      if (_type != null && !_availableTypes.contains(_type)) {
        _type = null;
        filtersChanged = true;
      }
      if (filtersChanged) _resetPagination();
      _syncFilterState();
    }
  }

  List<String> get _availableChannels {
    final channels = <String>{};
    for (final item in widget.items) {
      final channel = item.channel.trim();
      channels.add(channel.isEmpty ? '未分类' : channel);
    }
    final list = channels.toList();
    list.sort((a, b) {
      if (a == '未分类') return 1;
      if (b == '未分类') return -1;
      return a.compareTo(b);
    });
    return list;
  }

  List<ItemType> _typesFor({String? channel, SubscriptionPlatform? platform}) {
    final types = <ItemType>{};
    for (final item in widget.items) {
      if (channel != null && item.channel != channel) continue;
      if (platform != null && platformForItem(item) != platform) continue;
      types.add(item.type);
    }
    return ItemType.values.where(types.contains).toList(growable: false);
  }

  List<ItemType> get _availableTypes =>
      _typesFor(channel: _channel, platform: _platform);

  List<ReadHubItem> get _filteredItems => applyFeedFilters(
    widget.items,
    channel: _channel,
    platform: _platform,
    type: _type,
  );

  List<String> get _nonPlatformFilterLabels => [
    ?_channel,
    if (_type != null) _type!.label,
  ];

  void _selectPlatformFilter(SubscriptionPlatform? platform) {
    if (_platform == platform) return;
    setState(() {
      _platform = platform;
      if (_type != null &&
          !_typesFor(channel: _channel, platform: platform).contains(_type)) {
        _type = null;
      }
      _resetPagination();
      _syncFilterState();
    });
    widget.onPlatformFilterChanged?.call(_platform);
  }

  Future<void> _openFilterSheet() async {
    final result = await showModalBottomSheet<_FeedFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _FilterSheet(
        items: widget.items,
        activePlatform: _platform,
        initialChannel: _channel,
        initialType: _type,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _channel = result.channel;
      _type = result.type;
      _headerVisible = true;
      _resetPagination();
      _syncFilterState();
    });
  }

  String _dateHeaderLabel(DateTime time) {
    final now = DateTime.now();
    final day = DateTime(time.year, time.month, time.day);
    final today = DateTime(now.year, now.month, now.day);
    final date = time.year == now.year
        ? chineseDate(time)
        : '${time.year}年${time.month}月${time.day}日';
    if (day == today) return '$date · 今天';
    if (day == today.subtract(const Duration(days: 1))) return '$date · 昨天';
    return '$date · ${weekdayLabel(time)}';
  }

  String? _dateKey(DateTime? time) {
    if (time == null) return null;
    return '${time.year}-${time.month}-${time.day}';
  }

  PopupMenuItem<String> _platformMenuItem(
    BuildContext context, {
    required String value,
    required String label,
    required bool selected,
    required Color dotColor,
  }) {
    final theme = Theme.of(context);
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (selected)
            Icon(
              Icons.check_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredItems = _filteredItems;
    final mainItems = filteredItems.take(_visibleCount).toList(growable: false);
    final hasMore = filteredItems.length > mainItems.length;
    final activeLabels = _nonPlatformFilterLabels;
    final feedChildren = <Widget>[];
    String? lastDateKey;
    for (var index = 0; index < mainItems.length; index++) {
      final item = mainItems[index];
      final displayTime = item.displayTime;
      final key = _dateKey(displayTime);
      if (displayTime != null && key != lastDateKey) {
        feedChildren.add(_DateHeader(label: _dateHeaderLabel(displayTime)));
        lastDateKey = key;
      }
      feedChildren.add(
        ItemTile(
          item: item,
          read: widget.readIds.contains(item.id),
          onTap: () => widget.onOpenItem(item),
          onDismiss: widget.onDismissItem == null
              ? null
              : () => widget.onDismissItem!(item),
          onBlockSource: widget.onBlockSource == null
              ? null
              : () => widget.onBlockSource!(item),
        ),
      );
      if (index != mainItems.length - 1 || hasMore) {
        feedChildren.add(const Divider());
      }
    }
    if (filteredItems.isNotEmpty) {
      final muted = theme.colorScheme.onSurfaceVariant;
      feedChildren.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Center(
            child: _loadingMore
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '正在加载更多…',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  )
                : hasMore
                ? Text(
                    '继续下滑加载更多',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  )
                : Text(
                    '已加载全部内容 · 共 ${filteredItems.length} 条',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
          ),
        ),
      );
    }
    final platformItems = <PopupMenuEntry<String>>[
      _platformMenuItem(
        context,
        value: 'all',
        label: '全部平台',
        selected: _platform == null,
        dotColor: theme.colorScheme.primary,
      ),
      for (final platform in SubscriptionPlatform.values)
        _platformMenuItem(
          context,
          value: platform.value,
          label: platform.label,
          selected: _platform == platform,
          dotColor: ReadHubTheme.platformColor(platform.label),
        ),
    ];
    final selectedLabel = _platform?.label ?? '全部平台';
    final selectedColor = _platform == null
        ? theme.colorScheme.primary
        : ReadHubTheme.platformColor(_platform!.label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _headerVisible
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PopupMenuButton<String>(
                          key: const ValueKey('platform-filter-dropdown'),
                          tooltip: '选择平台',
                          initialValue: _platform?.value ?? 'all',
                          position: PopupMenuPosition.under,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          color: theme.colorScheme.surfaceContainerHigh,
                          surfaceTintColor: Colors.transparent,
                          constraints: const BoxConstraints(minWidth: 168),
                          onSelected: (value) {
                            if (value == 'all') {
                              _selectPlatformFilter(null);
                            } else {
                              _selectPlatformFilter(
                                SubscriptionPlatform.values.firstWhere(
                                  (platform) => platform.value == value,
                                ),
                              );
                            }
                          },
                          itemBuilder: (context) => platformItems,
                          child: Container(
                            height: 34,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(17),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: selectedColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  selectedLabel,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.expand_more_rounded,
                                  size: 18,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        Tooltip(
                          message: '筛选',
                          child: TextButton.icon(
                            onPressed: _openFilterSheet,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.tune_rounded, size: 18),
                            label: Text(
                              activeLabels.isEmpty
                                  ? '筛选'
                                  : '筛选 (${activeLabels.length})',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (activeLabels.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          activeLabels.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
        if (filteredItems.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              '该筛选下暂无内容。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ...feedChildren,
      ],
    );
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 2),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 13,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.items,
    required this.activePlatform,
    required this.initialChannel,
    required this.initialType,
  });

  final List<ReadHubItem> items;
  final SubscriptionPlatform? activePlatform;
  final String? initialChannel;
  final ItemType? initialType;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  String? _channel;
  ItemType? _type;

  @override
  void initState() {
    super.initState();
    _channel = widget.initialChannel;
    _type = widget.initialType;
  }

  List<String> get _channels {
    final channels = <String>{};
    for (final item in widget.items) {
      final channel = item.channel.trim();
      channels.add(channel.isEmpty ? '未分类' : channel);
    }
    final list = channels.toList();
    list.sort((a, b) {
      if (a == '未分类') return 1;
      if (b == '未分类') return -1;
      return a.compareTo(b);
    });
    return list;
  }

  List<ItemType> get _types {
    final types = <ItemType>{};
    for (final item in widget.items) {
      if (_channel != null && item.channel != _channel) continue;
      if (widget.activePlatform != null &&
          platformForItem(item) != widget.activePlatform) {
        continue;
      }
      types.add(item.type);
    }
    return ItemType.values.where(types.contains).toList(growable: false);
  }

  void _selectChannel(String? channel) {
    setState(() {
      _channel = channel;
      if (!_types.contains(_type)) _type = null;
    });
  }

  void _selectType(ItemType? type) {
    setState(() => _type = type);
  }

  void _reset() {
    setState(() {
      _channel = null;
      _type = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final channels = _channels;
    final types = _types;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('筛选', style: theme.textTheme.titleMedium),
              const SizedBox(height: 14),
              Text(
                '主题频道',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Chip(
                    label: '全部频道',
                    selected: _channel == null,
                    accent: theme.colorScheme.primary,
                    onSelected: () => _selectChannel(null),
                  ),
                  for (final channel in channels)
                    _Chip(
                      label: channel,
                      selected: _channel == channel,
                      accent: ReadHubTheme.channelColor(channel),
                      onSelected: () => _selectChannel(channel),
                    ),
                ],
              ),
              if (types.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  '内容形态',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(
                      label: '全部形态',
                      selected: _type == null,
                      accent: theme.colorScheme.secondary,
                      onSelected: () => _selectType(null),
                    ),
                    for (final type in types)
                      _Chip(
                        label: type.label,
                        selected: _type == type,
                        accent: theme.colorScheme.secondary,
                        onSelected: () => _selectType(type),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  TextButton(onPressed: _reset, child: const Text('重置')),
                  const Spacer(),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(_FeedFilters(channel: _channel, type: _type)),
                    child: const Text('完成'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final labelColor = selected
        ? Color.lerp(
            accent,
            isDark ? Colors.white : Colors.black,
            isDark ? 0.5 : 0.18,
          )!
        : scheme.onSurfaceVariant;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      backgroundColor: scheme.surfaceContainerLow,
      selectedColor: accent.withValues(alpha: isDark ? 0.30 : 0.16),
      side: BorderSide(
        color: selected
            ? accent.withValues(alpha: isDark ? 0.55 : 0.42)
            : scheme.outlineVariant,
      ),
      labelStyle: theme.textTheme.labelMedium?.copyWith(
        color: labelColor,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      showCheckmark: false,
    );
  }
}
