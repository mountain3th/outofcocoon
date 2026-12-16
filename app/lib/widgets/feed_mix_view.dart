import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/feed_mix.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'item_tile.dart';

/// Shared home feed browser:
/// 1. topic channel chips (primary classification)
/// 2. platform chips (secondary filter)
/// 3. content type chips
/// plus source-round-robin mixed flow and a "换一批" random roam block.
class FeedMixView extends StatefulWidget {
  const FeedMixView({
    super.key,
    required this.items,
    required this.onOpenItem,
    this.readIds = const {},
    this.onDismissItem,
    this.onBlockSource,
    this.now,
  });

  final List<ReadHubItem> items;
  final Future<void> Function(ReadHubItem item) onOpenItem;
  final Set<String> readIds;
  final void Function(ReadHubItem item)? onDismissItem;
  final void Function(ReadHubItem item)? onBlockSource;
  final DateTime? now;

  @override
  State<FeedMixView> createState() => _FeedMixViewState();
}

class _FeedMixViewState extends State<FeedMixView> {
  String? _channel;
  SubscriptionPlatform? _platform;
  ItemType? _type;
  List<ReadHubItem> _roam = const [];
  final _random = Random();

  @override
  void initState() {
    super.initState();
    _refreshRoam();
  }

  @override
  void didUpdateWidget(covariant FeedMixView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final readChanged =
        oldWidget.readIds.length != widget.readIds.length ||
        !oldWidget.readIds.containsAll(widget.readIds);
    if (oldWidget.items != widget.items || readChanged) {
      final channels = _availableChannels;
      if (_channel != null && !channels.contains(_channel)) _channel = null;
      if (!_availableTypes.contains(_type)) _type = null;
      _refreshRoam();
    }
  }

  DateTime get _reference => widget.now ?? DateTime.now();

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

  List<ReadHubItem> get _filteredItems => applyFeedFilters(
    widget.items,
    channel: _channel,
    platform: _platform,
    type: _type,
    readIds: widget.readIds,
    now: _reference,
  );

  List<ItemType> get _availableTypes {
    final types = <ItemType>{};
    for (final item in widget.items) {
      if (_channel != null && item.channel != _channel) continue;
      if (_platform != null && platformForItem(item) != _platform) continue;
      types.add(item.type);
    }
    return ItemType.values.where(types.contains).toList(growable: false);
  }

  void _refreshRoam() {
    final all = applyFeedFilters(
      widget.items,
      channel: _channel,
      platform: null,
      type: _type,
      readIds: widget.readIds,
      now: _reference,
    );
    final count = all.length <= 1 ? 0 : min(3, all.length - 1);
    _roam = count == 0
        ? const []
        : pickRoamItems(
            all,
            count: count,
            random: _random,
            readIds: widget.readIds,
            now: _reference,
          );
  }

  void _selectChannel(String? channel) {
    setState(() {
      _channel = channel;
      if (!_availableTypes.contains(_type)) _type = null;
      _refreshRoam();
    });
  }

  void _selectPlatform(SubscriptionPlatform? platform) {
    setState(() {
      _platform = platform;
      if (!_availableTypes.contains(_type)) _type = null;
      _refreshRoam();
    });
  }

  void _selectType(ItemType? type) {
    setState(() {
      _type = type;
      _refreshRoam();
    });
  }

  void _shuffleRoam() {
    setState(_refreshRoam);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final channels = _availableChannels;
    final types = _availableTypes;
    final base = _filteredItems;
    final mixed = _platform == null;
    final roamKeys = mixed
        ? _roam.map((item) => item.id.isNotEmpty ? item.id : item.url).toSet()
        : const <String>{};
    final mainItems = mixed
        ? base
              .where(
                (item) =>
                    !roamKeys.contains(item.id.isNotEmpty ? item.id : item.url),
              )
              .toList(growable: false)
        : base;

    final titleParts = <String>[
      if (_channel != null) _channel! else '全部频道',
      _platform?.label ?? '混合',
      if (_type != null) _type!.label,
    ];
    final title = _channel == null && _platform == null && _type == null
        ? '今日混合'
        : titleParts.join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _Chip(
                label: '全部频道',
                selected: _channel == null,
                accent: theme.colorScheme.primary,
                onSelected: () => _selectChannel(null),
              ),
              for (final channel in channels) ...[
                const SizedBox(width: 8),
                _Chip(
                  label: channel,
                  selected: _channel == channel,
                  accent: ReadHubTheme.channelColor(channel),
                  onSelected: () => _selectChannel(channel),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _Chip(
                label: '混合',
                selected: _platform == null,
                accent: theme.colorScheme.primary,
                onSelected: () => _selectPlatform(null),
              ),
              for (final platform in SubscriptionPlatform.values) ...[
                const SizedBox(width: 8),
                _Chip(
                  label: platform.label,
                  selected: _platform == platform,
                  accent: ReadHubTheme.platformColor(platform.label),
                  onSelected: () => _selectPlatform(platform),
                ),
              ],
            ],
          ),
        ),
        if (types.isNotEmpty) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _Chip(
                  label: '全部形态',
                  selected: _type == null,
                  accent: theme.colorScheme.secondary,
                  onSelected: () => _selectType(null),
                ),
                for (final type in types) ...[
                  const SizedBox(width: 8),
                  _Chip(
                    label: type.label,
                    selected: _type == type,
                    accent: theme.colorScheme.secondary,
                    onSelected: () => _selectType(type),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (mixed && _roam.isNotEmpty && mainItems.isNotEmpty) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Text('随机漫游', style: theme.textTheme.titleMedium),
              const SizedBox(width: 8),
              Text(
                '换一批很久没看的内容',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _shuffleRoam,
                icon: const Icon(Icons.casino_outlined, size: 16),
                label: const Text('换一批'),
              ),
            ],
          ),
          const SizedBox(height: 2),
          for (var i = 0; i < _roam.length; i++) ...[
            ItemTile(
              item: _roam[i],
              read: widget.readIds.contains(_roam[i].id),
              onTap: () => widget.onOpenItem(_roam[i]),
              onDismiss: widget.onDismissItem == null
                  ? null
                  : () => widget.onDismissItem!(_roam[i]),
              onBlockSource: widget.onBlockSource == null
                  ? null
                  : () => widget.onBlockSource!(_roam[i]),
            ),
            if (i != _roam.length - 1) const Divider(),
          ],
          const SizedBox(height: 18),
          const Divider(),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Flexible(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (mixed && _type == null && mainItems.length > 1)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '来源轮转穿插',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            const Spacer(),
            Text(
              '${mainItems.length}',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (mainItems.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              '该筛选下暂无内容。',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          )
        else
          for (var index = 0; index < mainItems.length; index++) ...[
            ItemTile(
              item: mainItems[index],
              read: widget.readIds.contains(mainItems[index].id),
              onTap: () => widget.onOpenItem(mainItems[index]),
              onDismiss: widget.onDismissItem == null
                  ? null
                  : () => widget.onDismissItem!(mainItems[index]),
              onBlockSource: widget.onBlockSource == null
                  ? null
                  : () => widget.onBlockSource!(mainItems[index]),
            ),
            if (index != mainItems.length - 1) const Divider(),
          ],
      ],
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
