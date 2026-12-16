import '../core/auto_channel.dart';

enum ItemType {
  answer('answer', '回答'),
  article('article', '文章'),
  pin('pin', '想法'),
  question('question', '提问'),
  video('video', '视频'),
  dynamic('dynamic', '动态'),
  note('note', '笔记'),
  podcast('podcast', '播客'),
  other('other', '其他');

  const ItemType(this.value, this.label);

  final String value;
  final String label;

  static ItemType parse(Object? raw) {
    final value = raw?.toString();
    for (final type in values) {
      if (type.value == value) return type;
    }
    return ItemType.other;
  }
}

DateTime? _date(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

String _string(Object? value) => value is String ? value : '';

String? _nullableString(Object? value) {
  final text = _string(value).trim();
  return text.isEmpty ? null : text;
}

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return const {};
}

SubscriptionPlatform inferPlatformFromUrl(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host.toLowerCase() ?? '';
  if (host == 'zhihu.com' || host.endsWith('.zhihu.com')) {
    return SubscriptionPlatform.zhihu;
  }
  if (host == 'bilibili.com' ||
      host.endsWith('.bilibili.com') ||
      host == 'b23.tv') {
    return SubscriptionPlatform.bilibili;
  }
  if (host == 'weibo.com' ||
      host.endsWith('.weibo.com') ||
      host == 'weibo.cn' ||
      host.endsWith('.weibo.cn')) {
    return SubscriptionPlatform.weibo;
  }
  if (host == 'xiaohongshu.com' ||
      host.endsWith('.xiaohongshu.com') ||
      host == 'xhslink.com') {
    return SubscriptionPlatform.xiaohongshu;
  }
  if (host == 'xiaoyuzhoufm.com' || host.endsWith('.xiaoyuzhoufm.com')) {
    return SubscriptionPlatform.xiaoyuzhou;
  }
  if (host == 'douban.com' || host.endsWith('.douban.com')) {
    return SubscriptionPlatform.douban;
  }
  return SubscriptionPlatform.rss;
}

SubscriptionPlatform? _parsePlatform(Object? raw) {
  final value = raw?.toString().trim();
  if (value == null || value.isEmpty) return null;
  for (final platform in SubscriptionPlatform.values) {
    if (platform.value == value) return platform;
  }
  return null;
}

String _channelValue(Object? raw) {
  final value = raw?.toString().trim() ?? '';
  return value.isEmpty ? '未分类' : value;
}

class FeedStatus {
  const FeedStatus({
    required this.key,
    required this.name,
    required this.lastSuccessAt,
    required this.lastError,
    required this.itemCount,
  });

  final String key;
  final String name;
  final DateTime? lastSuccessAt;
  final String? lastError;
  final int itemCount;

  bool get healthy => lastError == null;

  factory FeedStatus.fromJson(Map<String, dynamic> json) {
    return FeedStatus(
      key: _string(json['key']),
      name: _string(json['name']).isEmpty
          ? _string(json['key'])
          : _string(json['name']),
      lastSuccessAt: _date(json['lastSuccessAt']),
      lastError: _nullableString(json['lastError']),
      itemCount: _int(json['itemCount']),
    );
  }
}

class ReadHubStatus {
  const ReadHubStatus({required this.lastIngestAt, required this.feeds});

  final DateTime? lastIngestAt;
  final List<FeedStatus> feeds;

  factory ReadHubStatus.fromJson(Map<String, dynamic> json) {
    final feeds = (json['feeds'] as List? ?? const [])
        .map((item) => FeedStatus.fromJson(_map(item)))
        .where((feed) => feed.key.isNotEmpty)
        .toList(growable: false);
    return ReadHubStatus(
      lastIngestAt: _date(json['lastIngestAt']),
      feeds: feeds,
    );
  }
}

class ReadHubItem {
  const ReadHubItem({
    required this.id,
    required this.title,
    required this.url,
    required this.type,
    required this.author,
    required this.source,
    required this.excerpt,
    required this.publishedAt,
    required this.firstSeenAt,
    this.content,
    this.images = const [],
    this.platform,
    this.channel = '未分类',
  });

  final String id;
  final String title;
  final String url;
  final ItemType type;
  final String author;
  final String source;
  final String? excerpt;
  final String? content;
  final List<String> images;
  final DateTime? publishedAt;
  final DateTime? firstSeenAt;
  final SubscriptionPlatform? platform;
  final String channel;

  SubscriptionPlatform get resolvedPlatform =>
      platform ?? inferPlatformFromUrl(url);

  DateTime? get displayTime => publishedAt ?? firstSeenAt;

  ReadHubItem copyWith({
    String? id,
    String? title,
    String? url,
    ItemType? type,
    String? author,
    String? source,
    String? excerpt,
    String? content,
    List<String>? images,
    DateTime? publishedAt,
    DateTime? firstSeenAt,
    SubscriptionPlatform? platform,
    String? channel,
  }) {
    return ReadHubItem(
      id: id ?? this.id,
      title: title ?? this.title,
      url: url ?? this.url,
      type: type ?? this.type,
      author: author ?? this.author,
      source: source ?? this.source,
      excerpt: excerpt ?? this.excerpt,
      content: content ?? this.content,
      images: images ?? this.images,
      publishedAt: publishedAt ?? this.publishedAt,
      firstSeenAt: firstSeenAt ?? this.firstSeenAt,
      platform: platform ?? this.platform,
      channel: channel ?? this.channel,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'type': type.value,
    'author': author,
    'source': source,
    'platform': resolvedPlatform.value,
    'channel': channel,
    'excerpt': excerpt,
    'content': content,
    'images': images,
    'published_at': publishedAt?.toUtc().toIso8601String(),
    'first_seen_at': firstSeenAt?.toUtc().toIso8601String(),
  };

  factory ReadHubItem.fromJson(Map<String, dynamic> json) {
    final url = _string(json['url']);
    final title = _string(json['title']).trim().isEmpty
        ? '无标题'
        : _string(json['title']).trim();
    final source = _string(
      json['source'] ?? json['sourceName'] ?? json['source_name'],
    );
    final excerpt = _nullableString(json['excerpt']);
    final content = _nullableString(
      json['content'] ?? json['content_text'] ?? json['contentText'],
    );
    final rawImages = json['images'];
    final images = rawImages is List
        ? rawImages
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    final rawChannel = _channelValue(json['channel']);
    return ReadHubItem(
      id: _string(json['id']),
      title: title,
      url: url,
      type: ItemType.parse(json['type']),
      author: _string(json['author']),
      source: source,
      excerpt: excerpt,
      content: content,
      images: images,
      publishedAt: _date(json['published_at'] ?? json['publishedAt']),
      firstSeenAt: _date(json['first_seen_at'] ?? json['firstSeenAt']),
      platform: _parsePlatform(json['platform']) ?? inferPlatformFromUrl(url),
      channel: rawChannel == '未分类'
          ? classifyChannelForText(
              title: title,
              excerpt: excerpt ?? '',
              source: source,
            )
          : rawChannel,
    );
  }
}

class Overview {
  const Overview({
    required this.generatedAt,
    required this.status,
    required this.items,
  });

  final DateTime generatedAt;
  final ReadHubStatus status;
  final List<ReadHubItem> items;

  factory Overview.fromJson(Map<String, dynamic> json) {
    return Overview(
      generatedAt: _date(json['generated_at']) ?? DateTime.now(),
      status: ReadHubStatus.fromJson(_map(json['status'])),
      items: (json['items'] as List? ?? const [])
          .map((item) => ReadHubItem.fromJson(_map(item)))
          .where((item) => item.id.isNotEmpty || item.title.isNotEmpty)
          .toList(growable: false),
    );
  }

  int countType(ItemType type) =>
      items.where((item) => item.type == type).length;
}

enum SubscriptionPlatform {
  zhihu('zhihu', '知乎'),
  bilibili('bilibili', 'B站'),
  weibo('weibo', '微博'),
  xiaohongshu('xiaohongshu', '小红书'),
  xiaoyuzhou('xiaoyuzhou', '小宇宙'),
  douban('douban', '豆瓣'),
  rss('rss', 'RSS');

  const SubscriptionPlatform(this.value, this.label);

  final String value;
  final String label;

  static SubscriptionPlatform parse(Object? raw) {
    final value = raw?.toString();
    for (final platform in values) {
      if (platform.value == value) return platform;
    }
    return SubscriptionPlatform.zhihu;
  }
}

String subscriptionSourceLabel(String source) {
  return switch (source) {
    'activities' => '动态',
    'answers' => '回答',
    'posts' => '文章',
    'pins' => '想法',
    'dynamic' => '动态',
    'video' => '视频',
    'article' => '图文',
    'statuses' => '动态',
    'notes' => '笔记',
    'episodes' => '单集',
    'rss' => 'RSS',
    _ => source,
  };
}

class Subscription {
  const Subscription({
    required this.id,
    required this.platform,
    required this.name,
    required this.identifier,
    required this.sources,
    required this.includeTypes,
    required this.enabled,
  });

  final String id;
  final SubscriptionPlatform platform;
  final String name;
  final String identifier;
  final List<String> sources;
  final List<ItemType> includeTypes;
  final bool enabled;

  String get sourcesLabel => sources.map(subscriptionSourceLabel).join(' / ');

  Subscription copyWith({
    String? id,
    SubscriptionPlatform? platform,
    String? name,
    String? identifier,
    List<String>? sources,
    List<ItemType>? includeTypes,
    bool? enabled,
  }) {
    return Subscription(
      id: id ?? this.id,
      platform: platform ?? this.platform,
      name: name ?? this.name,
      identifier: identifier ?? this.identifier,
      sources: sources ?? this.sources,
      includeTypes: includeTypes ?? this.includeTypes,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'platform': platform.value,
    'name': name,
    'identifier': identifier,
    'sources': sources,
    'includeTypes': includeTypes.map((type) => type.value).toList(),
    'enabled': enabled,
  };

  factory Subscription.fromJson(Map<String, dynamic> json) {
    return Subscription(
      id: _string(json['id']),
      platform: SubscriptionPlatform.parse(json['platform']),
      name: _string(json['name']),
      identifier: _string(json['identifier']),
      sources: (json['sources'] as List? ?? const [])
          .map((item) => item.toString())
          .toList(growable: false),
      includeTypes: (json['includeTypes'] as List? ?? const [])
          .map(ItemType.parse)
          .toList(growable: false),
      enabled: json['enabled'] != false,
    );
  }
}

List<ItemType> defaultIncludeTypesFor(SubscriptionPlatform platform) {
  return switch (platform) {
    SubscriptionPlatform.zhihu => const [
      ItemType.answer,
      ItemType.article,
      ItemType.pin,
    ],
    SubscriptionPlatform.bilibili => const [
      ItemType.video,
      ItemType.dynamic,
      ItemType.article,
    ],
    SubscriptionPlatform.weibo => const [],
    SubscriptionPlatform.xiaohongshu => const [],
    SubscriptionPlatform.xiaoyuzhou => const [],
    SubscriptionPlatform.douban => const [],
    SubscriptionPlatform.rss => const [],
  };
}
