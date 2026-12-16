import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/feed_mix.dart';
import '../data/models.dart';
import 'item_tile.dart';

/// Shared home feed browser: platform chips + type chips, source-round-robin
/// mixed flow and a "换一批" random roam block.
class FeedMixView extends StatefulWidget {
  const FeedMixView({super.key, required this.items, required this.onOpenUrl});

  final List<ReadHubItem> items;
  final Future<void> Function(String url) onOpenUrl;

  @override
  State<FeedMixView> createState() => _FeedMixViewState();
}

class _FeedMixViewState extends State<FeedMixView> {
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
    if (oldWidget.items != widget.items) {
      _refreshRoam();
    }
  }

  List<ReadHubItem> get _platformFiltered =>
      applyFeedFilters(widget.items, platform: _platform, type: _type);

  List<ItemType> get _availableTypes {
    final types = <ItemType>{};
    for (final item in widget.items) {
      if (_platform == null || platformForItem(item) == _platform) {
        types.add(item.type);
      }
    }
    return ItemType.values.where(types.contains).toList(growable: false);
  }

  void _refreshRoam() {
    final all = applyFeedFilters(widget.items, platform: null, type: _type);
    final count = all.length <= 1 ? 0 : min(3, all.length - 1);
    _roam = count == 0
        ? const []
        : pickRoamItems(all, count: count, random: _random);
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
    final types = _availableTypes;
    final base = _platformFiltered;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _PlatformChip(
                label: '混合',
                selected: _platform == null,
                onSelected: () => _selectPlatform(null),
              ),
              for (final platform in SubscriptionPlatform.values) ...[
                const SizedBox(width: 8),
                _PlatformChip(
                  label: platform.label,
                  selected: _platform == platform,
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
                _TypeChip(
                  label: '全部形态',
                  selected: _type == null,
                  onSelected: () => _selectType(null),
                ),
                for (final type in types) ...[
                  const SizedBox(width: 8),
                  _TypeChip(
                    label: type.label,
                    selected: _type == type,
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
              onTap: () => widget.onOpenUrl(_roam[i].url),
            ),
            if (i != _roam.length - 1) const Divider(),
          ],
          const SizedBox(height: 18),
          const Divider(),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              mixed
                  ? (_type == null && base.length > 1
                        ? '今日混合'
                        : (_type?.label ?? '今日混合'))
                  : '${_platform!.label} · ${_type?.label ?? '全部'}',
              style: theme.textTheme.titleMedium,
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
              onTap: () => widget.onOpenUrl(mainItems[index].url),
            ),
            if (index != mainItems.length - 1) const Divider(),
          ],
      ],
    );
  }
}

class _PlatformChip extends StatelessWidget {
  const _PlatformChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}
