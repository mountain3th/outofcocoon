import 'package:flutter_test/flutter_test.dart';
import 'package:out_of_cocoon/data/models.dart';

void main() {
  test('parses the overview payload used by the Flutter client', () {
    final overview = Overview.fromJson({
      'generated_at': '2026-12-13T12:00:00.000Z',
      'status': {
        'lastIngestAt': '2026-12-13T12:00:00.000Z',
        'feeds': [
          {
            'key': 'di-da-chui:activities',
            'name': '我在阳台晒腊肉',
            'lastError': null,
            'lastSuccessAt': '2026-12-13T12:00:00.000Z',
            'itemCount': 7,
          },
        ],
      },
      'items': [
        {
          'id': 'item-1',
          'title': '如何看待今天的行情？',
          'url': 'https://www.zhihu.com/question/1/answer/2',
          'type': 'answer',
          'author': '我在阳台晒腊肉',
          'source': '我在阳台晒腊肉',
          'excerpt': '在周四大跳水后，周五不出意外地回调。',
          'published_at': '2026-12-13T03:00:00.000Z',
          'first_seen_at': '2026-12-13T04:00:00.000Z',
        },
        {
          'id': 'item-2',
          'title': '12月10日盘后',
          'url': 'https://www.zhihu.com/pin/2',
          'type': 'pin',
          'author': '我在阳台晒腊肉',
          'source': '我在阳台晒腊肉',
          'excerpt': null,
          'published_at': '2026-12-10T07:00:00.000Z',
          'first_seen_at': '2026-12-10T08:00:00.000Z',
        },
      ],
    });

    expect(overview.status.feeds, hasLength(1));
    expect(overview.status.feeds.first.name, '我在阳台晒腊肉');
    expect(overview.items, hasLength(2));
    expect(overview.items.first.type, ItemType.answer);
    expect(overview.countType(ItemType.pin), 1);
  });

  test('tolerates missing optional fields', () {
    final overview = Overview.fromJson({
      'status': {'feeds': []},
      'items': [
        {'title': '只有标题'},
      ],
    });

    expect(overview.status.lastIngestAt, isNull);
    expect(overview.items.single.type, ItemType.other);
  });

  test('parses Bilibili item types and subscriptions', () {
    expect(ItemType.parse('video'), ItemType.video);
    expect(ItemType.parse('dynamic'), ItemType.dynamic);

    final subscription = Subscription.fromJson({
      'id': 's1',
      'platform': 'bilibili',
      'name': '碧诗',
      'identifier': '2',
      'sources': ['dynamic'],
      'includeTypes': ['video', 'dynamic', 'article'],
      'enabled': true,
    });

    expect(subscription.platform, SubscriptionPlatform.bilibili);
    expect(subscription.sourcesLabel, '动态');
    expect(subscription.includeTypes, contains(ItemType.video));
    expect(subscription.enabled, isTrue);
    expect(subscription.channel, '未分类');

    final channelSub = Subscription.fromJson({
      'id': 's2',
      'platform': 'zhihu',
      'name': '作者',
      'identifier': 'abc',
      'channel': '科技',
      'sources': ['activities'],
      'includeTypes': ['answer'],
      'enabled': true,
    });
    expect(channelSub.channel, '科技');
  });

  test('infers item platform and channel fallback', () {
    final item = ReadHubItem.fromJson({
      'id': 'i1',
      'title': '标题',
      'url': 'https://www.bilibili.com/video/BV1abc',
      'type': 'video',
      'source': 'UP主',
    });
    expect(item.platform, SubscriptionPlatform.bilibili);
    expect(item.channel, '未分类');
    expect(item.resolvedPlatform, SubscriptionPlatform.bilibili);

    final rss = ReadHubItem.fromJson({
      'id': 'i2',
      'title': '标题',
      'url': 'https://example.com/post',
      'type': 'other',
      'source': '博客',
      'platform': 'rss',
      'channel': '科技',
    });
    expect(rss.platform, SubscriptionPlatform.rss);
    expect(rss.channel, '科技');
  });
}
