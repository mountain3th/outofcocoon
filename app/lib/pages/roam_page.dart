import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/feed_mix.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../widgets/item_tile.dart';

/// Separate "random roam" page: surfaces a random mix of older / unread items
/// across all channels and platforms, with a shuffle button.
class RoamPage extends StatefulWidget {
  const RoamPage({super.key, required this.items});

  final List<ReadHubItem> items;

  @override
  State<RoamPage> createState() => _RoamPageState();
}

class _RoamPageState extends State<RoamPage> {
  final _random = Random();
  List<ReadHubItem> _picks = const [];
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final state = AppScope.of(context);
      _picks = pickRoamItems(
        state.visibleItems(widget.items),
        count: 5,
        random: _random,
        readIds: state.readIds,
      );
    }
  }

  void _shuffle() {
    final state = AppScope.of(context);
    setState(() {
      _picks = pickRoamItems(
        state.visibleItems(widget.items),
        count: 5,
        random: _random,
        readIds: state.readIds,
      );
    });
  }

  Future<void> _openItem(ReadHubItem item) async {
    await AppScope.of(context).markItemRead(item.id);
    final uri = Uri.tryParse(item.url);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _dismissItem(ReadHubItem item) {
    AppScope.of(context).dismissItem(item.id);
  }

  void _blockSource(ReadHubItem item) {
    AppScope.of(context).blockSource(item.source);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final visible = state.visibleItems(widget.items);
    final visibleIds = visible.map((item) => item.id).toSet();
    final shown = _picks
        .where((item) => visibleIds.contains(item.id))
        .toList(growable: false);
    return Scaffold(
      appBar: AppBar(
        title: const Text('随机漫游'),
        actions: [
          TextButton.icon(
            onPressed: _shuffle,
            icon: const Icon(Icons.casino_outlined, size: 16),
            label: const Text('换一批'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
              children: [
                Text(
                  '随机挑一些很久没看或未读的内容，每次换一批。',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 16),
                const Divider(),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Text(
                      '暂无可漫游内容。',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  )
                else if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Text(
                      '这批内容已被隐藏，点右上角「换一批」重新抽取。',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  )
                else
                  for (var index = 0; index < shown.length; index++) ...[
                    ItemTile(
                      item: shown[index],
                      read: state.readIds.contains(shown[index].id),
                      onTap: () => _openItem(shown[index]),
                      onDismiss: () => _dismissItem(shown[index]),
                      onBlockSource: () => _blockSource(shown[index]),
                    ),
                    if (index != shown.length - 1) const Divider(),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
