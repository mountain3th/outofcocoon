import 'models.dart';

/// One subscription inside a curated collection. All built-in collections are
/// login-free so they can be added and fetched immediately on a fresh install.
class RecommendedSource {
  const RecommendedSource({
    required this.platform,
    required this.name,
    required this.identifier,
    required this.source,
    this.requiresLogin = false,
  });

  final SubscriptionPlatform platform;
  final String name;
  final String identifier;
  final String source;
  final bool requiresLogin;

  String get sourceLabel => switch (source) {
    'episodes' => '单集',
    'dynamic' => '动态',
    'video' => '视频',
    'article' => '图文',
    'answers' => '回答',
    'posts' => '文章',
    'pins' => '想法',
    'activities' => '动态',
    'notes' => '笔记',
    'rss' => 'RSS',
    'statuses' => platform == SubscriptionPlatform.douban ? '广播' : '动态',
    _ => source,
  };
}

/// A multi-platform subscription bundle: one tap adds every source inside it.
class RecommendedCollection {
  const RecommendedCollection({
    required this.id,
    required this.title,
    required this.description,
    required this.items,
  });

  final String id;
  final String title;
  final String description;
  final List<RecommendedSource> items;

  bool get loginFree => items.every((item) => !item.requiresLogin);
}

const List<RecommendedCollection> kRecommendedCollections = [
  RecommendedCollection(
    id: 'podcasts',
    title: '中文播客精选',
    description: '忽左忽右 · 声东击西 · 三五环 · 商业就是这样',
    items: [
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '忽左忽右',
        identifier: '5e4ee557418a84a0466737b7',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '声东击西',
        identifier: '5e2831ed418a84a046231c00',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '三五环',
        identifier: '5e280fab418a84a0461faa3c',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '商业就是这样',
        identifier: '6022a180ef5fdaddc30bb101',
        source: 'episodes',
      ),
    ],
  ),
  RecommendedCollection(
    id: 'tech-writing',
    title: '科技与独立写作',
    description: '阮一峰的网络日志 · 少数派 · 爱范儿 · 何同学 · 影视飓风',
    items: [
      RecommendedSource(
        platform: SubscriptionPlatform.rss,
        name: '阮一峰的网络日志',
        identifier: 'https://www.ruanyifeng.com/blog/atom.xml',
        source: 'rss',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.rss,
        name: '少数派',
        identifier: 'https://sspai.com/feed',
        source: 'rss',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.rss,
        name: '爱范儿',
        identifier: 'https://www.ifanr.com/feed',
        source: 'rss',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.bilibili,
        name: '老师好我叫何同学',
        identifier: '163637592',
        source: 'video',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.bilibili,
        name: '影视飓风',
        identifier: '946974',
        source: 'video',
      ),
    ],
  ),
  RecommendedCollection(
    id: 'humanities',
    title: '人文读书与影音',
    description: '豆瓣 mumudancing · 豆瓣 danyboy · 随机波动 · 导筒directube · 罗翔说刑法',
    items: [
      RecommendedSource(
        platform: SubscriptionPlatform.douban,
        name: 'mumudancing',
        identifier: 'mumudancing',
        source: 'statuses',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.douban,
        name: 'danyboy',
        identifier: 'danyboy',
        source: 'statuses',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '随机波动',
        identifier: '5e7cc741418a84a046b0c2bd',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '导筒directube',
        identifier: '62a57b1a365081ebab5c9a2d',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.bilibili,
        name: '罗翔说刑法',
        identifier: '517327498',
        source: 'video',
      ),
    ],
  ),
  RecommendedCollection(
    id: 'finance',
    title: '财经与市场观察',
    description: '知行小酒馆 · 起朱楼宴宾客 · 小Lin说 · 硬核的半佛仙人',
    items: [
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '知行小酒馆',
        identifier: '6013f9f58e2f7ee375cf4216',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.xiaoyuzhou,
        name: '起朱楼宴宾客',
        identifier: '61dd99a47b29652ff572257b',
        source: 'episodes',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.bilibili,
        name: '小Lin说',
        identifier: '520819684',
        source: 'video',
      ),
      RecommendedSource(
        platform: SubscriptionPlatform.bilibili,
        name: '硬核的半佛仙人',
        identifier: '37663924',
        source: 'video',
      ),
    ],
  ),
];
