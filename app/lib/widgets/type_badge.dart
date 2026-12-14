import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

Color itemTypeColor(ItemType type) {
  return switch (type) {
    ItemType.answer => const Color(0xFF3F6FAE),
    ItemType.article => const Color(0xFFB8742A),
    ItemType.pin => const Color(0xFFB4526A),
    ItemType.question => const Color(0xFF3B7D73),
    ItemType.other => const Color(0xFF6F7671),
  };
}

class TypeBadge extends StatelessWidget {
  const TypeBadge({super.key, required this.type, this.compact = false});

  final ItemType type;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = itemTypeColor(type);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Text(
        type.label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
