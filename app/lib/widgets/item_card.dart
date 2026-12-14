import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';
import 'surface.dart';
import 'type_badge.dart';

class ReadHubItemCard extends StatelessWidget {
  const ReadHubItemCard({super.key, required this.item, this.onTap});

  final ReadHubItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = itemTypeColor(item.type);
    final statusColor = item.pending ? scheme.primary : scheme.onSurfaceVariant;

    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 17, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TypeBadge(type: item.type),
              const Spacer(),
              StatusDot(
                color: statusColor.withValues(alpha: item.pending ? 1 : 0.55),
                size: 6,
              ),
              const SizedBox(width: 6),
              Text(
                item.statusLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          if (item.excerpt != null) ...[
            const SizedBox(height: 7),
            Text(
              item.excerpt!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 13),
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  item.author.isEmpty ? '·' : item.author.substring(0, 1),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 9,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  item.author.isEmpty ? item.source : item.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Container(
                width: 3,
                height: 3,
                decoration: BoxDecoration(
                  color: scheme.outline,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                relativeTime(item.displayTime),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Icon(
                Icons.north_east_rounded,
                size: 15,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
