import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/cookie_utils.dart';
import '../core/format.dart';
import '../core/html_content.dart';
import '../core/theme.dart';
import '../core/text_match.dart';
import '../data/local_fetch/local_bilibili.dart';
import '../data/models.dart';
import '../data/reader_settings_store.dart';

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
  String? _videoUrl;
  bool _loadingContent = false;
  bool _suppressStaleBody = false;
  final _readerStore = ReaderSettingsStore();
  double _fontSize = 15.0;
  double _lineHeight = 1.85;

  @override
  void initState() {
    super.initState();
    _loadReaderSettings();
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
      return;
    }
    _videoUrl = _findVideoUrl();
    final hasLegacyVideoLink =
        (_content?.contains('视频地址') ?? false) ||
        (widget.item.excerpt?.contains('视频地址') ?? false);
    if (_videoUrl != null &&
        (missingContent || missingImages || hasLegacyVideoLink)) {
      _loadingContent = true;
      _suppressStaleBody = hasLegacyVideoLink;
      _loadVideoContent();
    }
  }

  Future<void> _loadReaderSettings() async {
    final saved = await _readerStore.load();
    if (!mounted) return;
    setState(() {
      _fontSize = saved.fontSize;
      _lineHeight = saved.lineHeight;
    });
  }

  Future<void> _openReaderSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final theme = Theme.of(context);
            void update({double? fontSize, double? lineHeight}) {
              final nextSize = (fontSize ?? _fontSize).clamp(13.0, 26.0);
              final nextHeight = (lineHeight ?? _lineHeight).clamp(1.4, 2.4);
              setState(() {
                _fontSize = nextSize;
                _lineHeight = nextHeight;
              });
              setSheetState(() {});
              unawaited(
                _readerStore.save(
                  ReaderSettings(fontSize: nextSize, lineHeight: nextHeight),
                ),
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('阅读设置', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text(
                          '字号',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '减小字号',
                          onPressed: _fontSize <= 13.0
                              ? null
                              : () => update(fontSize: _fontSize - 1),
                          icon: const Icon(Icons.text_decrease_rounded),
                        ),
                        SizedBox(
                          width: 32,
                          child: Center(
                            child: Text(
                              '${_fontSize.round()}',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '增大字号',
                          onPressed: _fontSize >= 26.0
                              ? null
                              : () => update(fontSize: _fontSize + 1),
                          icon: const Icon(Icons.text_increase_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '行距',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final option in const [
                          (1.5, '紧凑'),
                          (1.85, '标准'),
                          (2.2, '宽松'),
                        ])
                          ChoiceChip(
                            label: Text(option.$2),
                            selected: (_lineHeight - option.$1).abs() < 0.08,
                            onSelected: (_) => update(lineHeight: option.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '预览：这是一段正文，用来查看字号与行距效果。',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: _fontSize,
                          height: _lineHeight,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildImage(String image, ThemeData theme, Color muted) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          image,
          width: double.infinity,
          fit: BoxFit.fitWidth,
          headers: _imageHeaders(image),
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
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
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Icon(Icons.broken_image_outlined, size: 18, color: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '图片加载失败',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String? _findVideoUrl() {
    final sources = [
      widget.item.url,
      widget.item.content ?? '',
      widget.item.excerpt ?? '',
    ];
    for (final source in sources) {
      final match = RegExp(
        r'bilibili\.com/video/(BV[0-9A-Za-z]+|av\d+)',
        caseSensitive: false,
      ).firstMatch(source);
      if (match != null) {
        return 'https://www.bilibili.com/video/${match.group(1)}';
      }
    }
    return null;
  }

  Future<void> _loadVideoContent() async {
    final url = _videoUrl;
    if (url == null) return;
    final details = await fetchBilibiliVideoDetails(url);
    if (!mounted) return;
    setState(() {
      _loadingContent = false;
      _suppressStaleBody = false;
      if (details != null) {
        if (details.title != null && details.title!.isNotEmpty) {
          _title = details.title!;
        }
        if (details.content != null && details.content!.isNotEmpty) {
          _content = details.content;
        }
        if (details.cover != null && details.cover!.isNotEmpty) {
          _images = [details.cover!];
        }
      }
    });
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

  Map<String, String> _imageHeaders(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('xhscdn.com') || lower.contains('xiaohongshu.com')) {
      return {
        'Referer': 'https://www.xiaohongshu.com/',
        'User-Agent': cookieScraperUserAgent,
      };
    }
    if (lower.contains('hdslb.com') || lower.contains('bilibili.com')) {
      return {
        'Referer': 'https://www.bilibili.com/',
        'User-Agent': cookieScraperUserAgent,
      };
    }
    if (lower.contains('sinaimg.cn') || lower.contains('weibo.com')) {
      return {
        'Referer': 'https://weibo.com/',
        'User-Agent': cookieScraperUserAgent,
      };
    }
    return {'User-Agent': cookieScraperUserAgent};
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
    final rawContent = (_loadingContent && _suppressStaleBody)
        ? ''
        : ((_content?.trim().isNotEmpty ?? false)
              ? _content!
              : (item.excerpt ?? ''));
    var parsed = parseHtmlContent(rawContent, baseUrl: item.url);
    if (parsed.isEmpty &&
        item.excerpt != null &&
        item.excerpt!.trim().isNotEmpty &&
        rawContent != item.excerpt) {
      parsed = parseHtmlContent(item.excerpt!, baseUrl: item.url);
    }
    final plainBody = parsed.plainText;
    final title = cleanContentText(_title);
    final showTitle =
        title.isNotEmpty && !isDuplicateTitleAndBody(title, plainBody);
    final contentWidgets = <Widget>[];
    final textBuffer = <String>[];
    void flushText() {
      if (textBuffer.isEmpty) return;
      final formatted = formatDetailBody(textBuffer.join('\n\n'));
      textBuffer.clear();
      if (formatted.isEmpty) return;
      contentWidgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            formatted,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: _fontSize,
              height: _lineHeight,
            ),
          ),
        ),
      );
    }

    for (final block in parsed.blocks) {
      if (block.isImage) {
        flushText();
        contentWidgets.add(_buildImage(block.imageUrl!, theme, muted));
      } else if (block.text != null && block.text!.trim().isNotEmpty) {
        textBuffer.add(block.text!);
      }
    }
    flushText();
    final parsedImages = parsed.images.toSet();
    for (final image in _images) {
      if (parsedImages.contains(image)) continue;
      contentWidgets.add(_buildImage(image, theme, muted));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('条目详情'),
        actions: [
          IconButton(
            tooltip: '阅读设置',
            onPressed: _openReaderSettings,
            icon: const Icon(Icons.format_size_rounded),
          ),
        ],
      ),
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
                            _videoUrl != null ? '正在加载视频内容…' : '正在加载完整图文…',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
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
                            _videoUrl != null ? '正在加载视频内容…' : '正在加载完整图文…',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (contentWidgets.isEmpty && !_loadingContent)
                    Text(
                      '暂无正文内容，可点下方按钮回官网查看。',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    )
                  else
                    ...contentWidgets,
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
