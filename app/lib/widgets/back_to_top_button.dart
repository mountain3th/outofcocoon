import 'package:material_ui/material_ui.dart';

/// Small floating button shown when a long feed has been scrolled down.
class BackToTopButton extends StatelessWidget {
  const BackToTopButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FloatingActionButton.small(
      tooltip: '回到顶部',
      onPressed: onPressed,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      child: const Icon(Icons.vertical_align_top_rounded, size: 20),
    );
  }
}
