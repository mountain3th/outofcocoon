import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';

class ItemTile extends StatelessWidget {
  const ItemTile({
    super.key,
    required this.item,
    this.onTap,
    this.read = false,
    this.onDismiss,
    this.onBlockSource,
  });

  final ReadHubItem item;
  final VoidCallback? onTap;
  final bool read;
  final VoidCallback? onDismiss;
  final VoidCallback? onBlockSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final hasMenu =
        onDismiss != null ||
        (onBlockSource != null && item.source.trim().isNotEmpty);
    return InkWell(
      onTap: onTap,
      child: Opacity(
        opacity: read ? 0.55 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    item.channel.trim().isEmpty || item.channel == '未分类'
                        ? item.type.label
                        : '${item.type.label} · ${item.channel}',
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                  if (item.author.isNotEmpty) ...[
                    Text(
                      ' · ',
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                    ),
                    Expanded(
                      child: Text(
                        item.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  Text(
                    relativeTime(item.displayTime),
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                  if (hasMenu)
                    PopupMenuButton<String>(
                      tooltip: '更多',
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      icon: Icon(Icons.more_horiz, size: 18, color: muted),
                      onSelected: (value) {
                        if (value == 'dismiss') onDismiss?.call();
                        if (value == 'block') onBlockSource?.call();
                      },
                      itemBuilder: (context) => [
                        if (onDismiss != null)
                          const PopupMenuItem(
                            value: 'dismiss',
                            child: Text('不感兴趣'),
                          ),
                        if (onBlockSource != null &&
                            item.source.trim().isNotEmpty)
                          PopupMenuItem(
                            value: 'block',
                            child: Text('屏蔽来源：${item.source}'),
                          ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(item.title, style: theme.textTheme.titleMedium),
              if (item.excerpt != null) ...[
                const SizedBox(height: 4),
                Text(
                  item.excerpt!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
