import 'models.dart';

/// Curated common sources for a quick first-run experience. Public sources
/// work without cookies; sources marked [requiresLogin] are still listed so
/// they can be added with one tap after logging in from credentials settings.
class RecommendedSource {
  const RecommendedSource({
    required this.platform,
    required this.name,
    required this.identifier,
    required this.source,
    required this.description,
    this.requiresLogin = false,
  });

  final SubscriptionPlatform platform;
  final String name;
  final String identifier;
  final String source;
  final String description;
  final bool requiresLogin;
}

const List<RecommendedSource> kRecommendedSources = [
  RecommendedSource(
    platform: SubscriptionPlatform.bilibili,
    name: '呼吸菌QAQ',
    identifier: '293191032',
    source: 'dynamic',
    description: 'B站动态与视频更新',
  ),
  RecommendedSource(
    platform: SubscriptionPlatform.xiaoyuzhou,
    name: '忽左忽右',
    identifier: '5e4ee557418a84a0466737b7',
    source: 'episodes',
    description: '文化沙龙播客，每期长谈',
  ),
  RecommendedSource(
    platform: SubscriptionPlatform.douban,
    name: 'mumudancing',
    identifier: 'mumudancing',
    source: 'statuses',
    description: '豆瓣广播与书影音短评',
  ),
  RecommendedSource(
    platform: SubscriptionPlatform.zhihu,
    name: '派大星皮皮',
    identifier: 'xiao-peng-61-47',
    source: 'activities',
    description: 'A股行情与市场讨论',
    requiresLogin: true,
  ),
  RecommendedSource(
    platform: SubscriptionPlatform.zhihu,
    name: '我在阳台晒腊肉',
    identifier: 'di-da-chui',
    source: 'activities',
    description: '行情与投资笔记',
    requiresLogin: true,
  ),
  RecommendedSource(
    platform: SubscriptionPlatform.weibo,
    name: '人民日报',
    identifier: '2803301701',
    source: 'statuses',
    description: '微博官方账号',
    requiresLogin: true,
  ),
];
