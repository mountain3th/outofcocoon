import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/feed_mix.dart';
import '../data/api_client.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../widgets/item_tile.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<ReadHubItem> _items = const [];
  bool _loading = false;
  String? _error;
  String _query = '';
  int _requestId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _requestId++;
      setState(() {
        _query = '';
        _items = const [];
        _error = null;
        _loading = false;
      });
      return;
    }
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _search(query);
    });
  }

  Future<void> _search(String query) async {
    final requestId = ++_requestId;
    setState(() {
      _query = query;
      _loading = true;
      _error = null;
    });
    try {
      final state = AppScope.of(context);
      final items = state.settings.isConfigured
          ? await state.createApi().searchItems(query)
          : await state.searchLocal(query);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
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
    final visibleItems = sortByFreshness(state.visibleItems(_items));
    return Scaffold(
      appBar: AppBar(title: const Text('搜索')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                  child: TextField(
                    controller: _controller,
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _onChanged,
                    onSubmitted: (value) {
                      _debounce?.cancel();
                      final query = value.trim();
                      if (query.isNotEmpty) _search(query);
                    },
                    decoration: InputDecoration(
                      hintText: '搜索标题、摘要、作者',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _controller.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空',
                              onPressed: () {
                                _controller.clear();
                                _onChanged('');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                    ),
                  ),
                ),
                if (_loading) const LinearProgressIndicator(minHeight: 1),
                Expanded(
                  child: _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                        )
                      : _query.isEmpty
                      ? Center(
                          child: Text(
                            '输入关键词搜索已采集内容',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        )
                      : visibleItems.isEmpty
                      ? Center(
                          child: Text(
                            _items.isEmpty
                                ? '没有找到相关内容'
                                : '搜索结果已被「不感兴趣」或「屏蔽来源」隐藏，可在 设置 → 内容偏好 恢复。',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                          itemCount: visibleItems.length,
                          itemBuilder: (context, index) {
                            final item = visibleItems[index];
                            return Column(
                              children: [
                                ItemTile(
                                  item: item,
                                  read: state.readIds.contains(item.id),
                                  onTap: () => _openItem(item),
                                  onDismiss: () => _dismissItem(item),
                                  onBlockSource: () => _blockSource(item),
                                ),
                                if (index != visibleItems.length - 1)
                                  const Divider(),
                              ],
                            );
                          },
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
