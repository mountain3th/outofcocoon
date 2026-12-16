import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/models.dart';

class ItemDetailPage extends StatelessWidget {
  const ItemDetailPage({super.key, required this.item});

  final ReadHubItem item;

  Future<void> _openOriginal(BuildContext context) async {
    final uri = Uri.tryParse(item.url);
    if (uri == null || !uri.hasScheme) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('链接无效')));
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开链接')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final platformLabel = item.resolvedPlatform.label;
    final platformBase = ReadHubTheme.platformColor(platformLabel);
    final platformColor = theme.brightness == Brightness.dark
        ? Color.lerp(platformBase, Colors.white, 0.35)!
        : platformBase;
    final name = item.author.trim().isNotEmpty
        ? item.author.trim()
        : item.source.trim();
    final content = item.content?.trim() ?? '';
    final excerpt = item.excerpt?.trim() ?? '';
    final body = content.isNotEmpty ? content : excerpt;
    return Scaffold(
      appBar: AppBar(title: const Text('条目详情')),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        platformLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: platformColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (name.isNotEmpty) ...[
                        Text(
                          ' · ',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      Text(
                        relativeTime(item.displayTime),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(item.title, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 18),
                  const Divider(),
                  const SizedBox(height: 18),
                  if (body.isEmpty)
                    Text(
                      '暂无正文内容，可点下方按钮回官网查看。',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    )
                  else
                    Text(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.85),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
          child: FilledButton.icon(
            onPressed: () => _openOriginal(context),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('回官网查看'),
          ),
        ),
      ),
    );
  }
}
