import 'package:flutter_test/flutter_test.dart';
import 'package:readhub/data/models.dart';

void main() {
  test('parses the overview payload used by the Flutter client', () {
    final overview = Overview.fromJson({
      'generated_at': '2026-12-13T12:00:00.000Z',
      'status': {
        'lastIngestAt': '2026-12-13T12:00:00.000Z',
        'lastDigestAt': '2026-12-13T11:00:00.000Z',
        'pending': 2,
        'digestRunning': false,
        'mailConfigured': true,
        'llmConfigured': true,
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
      'digest': {
        'id': 'd1',
        'sent_at': '2026-12-13T11:00:00.000Z',
        'subject': 'ReadHub · 12月13日 · 1 条新动态',
        'summary': '今天值得读的一条。',
        'item_count': 1,
        'items': [
          {
            'id': 'item-1',
            'title': '如何看待今天的行情？',
            'url': 'https://www.zhihu.com/question/1/answer/2',
            'type': 'answer',
            'author': '我在阳台晒腊肉',
            'publishedAt': '2026-12-13T03:00:00.000Z',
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
          'sent_at': null,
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
          'sent_at': 'baseline',
        },
      ],
    });

    expect(overview.status.feeds, hasLength(1));
    expect(overview.status.feeds.first.name, '我在阳台晒腊肉');
    expect(overview.status.pending, 2);
    expect(overview.digest?.summary, '今天值得读的一条。');
    expect(overview.digest?.items, hasLength(1));
    expect(overview.items, hasLength(2));
    expect(overview.items.first.type, ItemType.answer);
    expect(overview.items.first.pending, isTrue);
    expect(overview.items[1].statusLabel, '历史');
    expect(overview.countType(ItemType.pin), 1);
  });

  test('tolerates missing optional fields', () {
    final overview = Overview.fromJson({
      'status': {'pending': 0, 'feeds': []},
      'digest': null,
      'items': [
        {'title': '只有标题'},
      ],
    });

    expect(overview.status.pending, 0);
    expect(overview.digest, isNull);
    expect(overview.items.single.type, ItemType.other);
    expect(overview.items.single.statusLabel, '待推送');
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
  });
}
