import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/text_match.dart';
import '../core/theme.dart';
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
    final platformLabel = item.resolvedPlatform.label;
    final platformBase = ReadHubTheme.platformColor(platformLabel);
    final platformColor = theme.brightness == Brightness.dark
        ? Color.lerp(platformBase, Colors.white, 0.35)!
        : platformBase;
    final hasMenu =
        onDismiss != null ||
        (onBlockSource != null && item.source.trim().isNotEmpty);
    final name = item.author.trim().isNotEmpty
        ? item.author.trim()
        : item.source.trim();
    final displayTitle = cleanContentText(item.title);
    final excerpt = item.excerpt == null
        ? null
        : cleanContentText(item.excerpt!);
    final showExcerpt =
        excerpt != null &&
        excerpt.trim().isNotEmpty &&
        !isDuplicateTitleAndBody(displayTitle, excerpt);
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
                    platformLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: platformColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (name.isNotEmpty) ...[
                    Text(
                      ' · ',
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                    ),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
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
              Text(displayTitle, style: theme.textTheme.titleMedium),
              if (showExcerpt) ...[
                const SizedBox(height: 4),
                Text(
                  excerpt,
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
