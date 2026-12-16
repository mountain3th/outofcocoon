import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../core/text_match.dart';
import '../data/local_fetch/local_bilibili.dart';
import '../data/models.dart';

class ItemDetailPage extends StatefulWidget {
  const ItemDetailPage({super.key, required this.item});

  final ReadHubItem item;

  @override
  State<ItemDetailPage> createState() => _ItemDetailPageState();
}

class _ItemDetailPageState extends State<ItemDetailPage> {
  String? _content;
  late String _title;
  late List<String> _images;
  String? _opusUrl;
  bool _loadingContent = false;
  bool _suppressStaleBody = false;

  @override
  void initState() {
    super.initState();
    _content = widget.item.content;
    _title = widget.item.title;
    _images = List<String>.from(widget.item.images);
    _opusUrl = _findOpusUrl();
    final missingContent = _content == null || _content!.trim().isEmpty;
    final missingImages = _images.isEmpty;
    final hasLegacyLinkText =
        (_content?.contains('图文地址') ?? false) ||
        (_content?.contains('专栏地址') ?? false) ||
        (widget.item.excerpt?.contains('图文地址') ?? false) ||
        (widget.item.excerpt?.contains('专栏地址') ?? false);
    final needsBackfill = missingContent || missingImages || hasLegacyLinkText;
    if (_opusUrl != null && needsBackfill) {
      _loadingContent = true;
      _suppressStaleBody = hasLegacyLinkText;
      _loadBilibiliContent();
    }
  }

  String? _findOpusUrl() {
    final sources = [
      widget.item.url,
      widget.item.content ?? '',
      widget.item.excerpt ?? '',
    ];
    for (final source in sources) {
      final match = RegExp(
        r'bilibili\.com/opus/(\d+)',
        caseSensitive: false,
      ).firstMatch(source);
      if (match != null) {
        return 'https://www.bilibili.com/opus/${match.group(1)}';
      }
    }
    return null;
  }

  Future<void> _loadBilibiliContent() async {
    final url = _opusUrl;
    if (url == null) return;
    final details = await fetchBilibiliOpusDetails(url);
    if (!mounted) return;
    setState(() {
      _loadingContent = false;
      _suppressStaleBody = false;
      if (details != null) {
        if (details.content != null && details.content!.isNotEmpty) {
          _content = details.content;
        }
        if (details.title != null && details.title!.isNotEmpty) {
          _title = details.title!;
        }
        if (details.images.isNotEmpty) {
          _images = details.images;
        }
      }
    });
  }

  Future<void> _openOriginal() async {
    final uri = Uri.tryParse(widget.item.url);
    if (uri == null || !uri.hasScheme) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('链接无效')));
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开链接')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final item = widget.item;
    final platformLabel = item.resolvedPlatform.label;
    final platformBase = ReadHubTheme.platformColor(platformLabel);
    final platformColor = theme.brightness == Brightness.dark
        ? Color.lerp(platformBase, Colors.white, 0.35)!
        : platformBase;
    final name = item.author.trim().isNotEmpty
        ? item.author.trim()
        : item.source.trim();
    final content = _content?.trim() ?? '';
    final excerpt = item.excerpt?.trim() ?? '';
    final body = (_loadingContent && _suppressStaleBody)
        ? ''
        : (content.isNotEmpty ? content : excerpt);
    final title = _title.trim();
    final showTitle = title.isNotEmpty && !isDuplicateTitleAndBody(title, body);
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
                  if (showTitle) ...[
                    Text(title, style: theme.textTheme.headlineSmall),
                    const SizedBox(height: 18),
                  ],
                  const Divider(),
                  const SizedBox(height: 18),
                  if (_loadingContent)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.5),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '正在加载完整图文…',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (body.isEmpty && !_loadingContent)
                    Text(
                      '暂无正文内容，可点下方按钮回官网查看。',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    )
                  else if (body.isNotEmpty)
                    Text(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.85),
                    ),
                  if (_images.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    for (final image in _images)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            image,
                            width: double.infinity,
                            fit: BoxFit.fitWidth,
                            headers: const {
                              'Referer': 'https://www.bilibili.com/',
                            },
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.5,
                                    value: progress.expectedTotalBytes == null
                                        ? null
                                        : progress.cumulativeBytesLoaded /
                                              progress.expectedTotalBytes!,
                                  ),
                                ),
                              );
                            },
                            errorBuilder: (context, error, stackTrace) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.broken_image_outlined,
                                      size: 18,
                                      color: muted,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '图片加载失败',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(color: muted),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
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
            onPressed: _openOriginal,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('回官网查看'),
          ),
        ),
      ),
    );
  }
}
