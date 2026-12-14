import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';

class ItemTile extends StatelessWidget {
  const ItemTile({super.key, required this.item, this.onTap});

  final ReadHubItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  item.type.label,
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
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (item.pending)
                  Text(
                    '待推送 · ',
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                Text(
                  relativeTime(item.displayTime),
                  style: theme.textTheme.labelSmall?.copyWith(color: muted),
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
    );
  }
}
