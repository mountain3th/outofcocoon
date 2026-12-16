import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:readhub/core/profile_url.dart';
import 'package:readhub/data/app_state.dart';
import 'package:readhub/data/local_fetch/local_feed_store.dart';
import 'package:readhub/data/local_fetch/local_http.dart';
import 'package:readhub/data/local_fetch/local_item_mapper.dart';
import 'package:readhub/data/local_fetch/local_models.dart';
import 'package:readhub/data/local_fetch/local_zhihu.dart';
import 'package:readhub/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('canonicalizes local URLs and detects item types', () {
    expect(
      canonicalLocalUrl(
        'https://www.zhihu.com/question/1/answer/2?utm_source=x#frag',
      ),
      'https://www.zhihu.com/question/1/answer/2',
    );
    expect(
      canonicalLocalUrl('https://zhuanlan.zhihu.com/p/123'),
      'https://www.zhihu.com/p/123',
    );
    expect(
      canonicalLocalUrl('https://www.bilibili.com/video/BV1abc?spm_id=1'),
      'https://www.bilibili.com/video/BV1abc',
    );
    expect(
      canonicalLocalUrl('https://t.bilibili.com/987654'),
      'https://t.bilibili.com/987654',
    );
    expect(canonicalLocalUrl('not a url'), isNull);
    expect(
      detectLocalType('https://www.zhihu.com/question/1/answer/2'),
      ItemType.answer,
    );
    expect(detectLocalType('https://www.zhihu.com/p/123'), ItemType.article);
    expect(detectLocalType('https://t.bilibili.com/987654'), ItemType.dynamic);
    expect(
      detectLocalType('https://www.bilibili.com/video/BV1abc'),
      ItemType.video,
    );
  });

  test('cleanLocalTitle removes author/action prefix', () {
    expect(cleanLocalTitle('派大星皮皮回答了问题: 如何看待今天的行情？', '派大星皮皮'), '如何看待今天的行情？');
    expect(cleanLocalTitle('普通标题', '某作者'), '普通标题');
  });

  test('mapScrapedItem creates stable local ReadHubItem', () {
    final now = DateTime.utc(2026, 12, 16, 2);
    final item = FeedItem(
      title: '我在阳台晒腊肉回答了问题: 如何看待行情？',
      link: 'https://www.zhihu.com/question/1/answer/2',
      author: '我在阳台晒腊肉',
      content: '<p>正文摘要 &amp; 更多</p>',
      publishedAt: DateTime.utc(2026, 12, 15, 3),
    );
    final mapped = mapScrapedItem(item, sourceName: '我在阳台晒腊肉', now: now);
    expect(mapped, isNotNull);
    expect(mapped!.title, '如何看待行情？');
    expect(mapped.type, ItemType.answer);
    expect(mapped.excerpt, '正文摘要 & 更多');
    expect(mapped.author, '我在阳台晒腊肉');
    expect(mapped.source, '我在阳台晒腊肉');
    expect(mapped.sentAt, 'local');
    expect(mapped.firstSeenAt, now);
    final again = mapScrapedItem(item, sourceName: '我在阳台晒腊肉', now: now);
    expect(again!.id, mapped.id);
  });

  test('resolves pasted profile URLs for local subscriptions', () {
    expect(
      resolveLocalIdentifier(
        SubscriptionPlatform.zhihu,
        'https://www.zhihu.com/people/xiao-peng-61-47/answers',
      ),
      'xiao-peng-61-47',
    );
    expect(
      resolveLocalIdentifier(
        SubscriptionPlatform.bilibili,
        'https://space.bilibili.com/293191032/video',
      ),
      '293191032',
    );
    expect(
      resolveLocalIdentifier(
        SubscriptionPlatform.rss,
        'https://example.com/feed.xml',
      ),
      'https://example.com/feed.xml',
    );
    expect(
      () => resolveLocalIdentifier(SubscriptionPlatform.bilibili, 'abc'),
      throwsArgumentError,
    );
  });

  test('LocalFeedStore seeds defaults and round-trips saved data', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalFeedStore();
    final initial = await store.load();
    expect(initial.subscriptions, hasLength(3));
    expect(initial.items, isEmpty);

    final item = ReadHubItem(
      id: 'item-1',
      title: '本地一条',
      url: 'https://www.zhihu.com/pin/1',
      type: ItemType.pin,
      author: '作者',
      source: '我在阳台晒腊肉',
      excerpt: '摘要',
      publishedAt: DateTime.utc(2026, 12, 15, 1),
      firstSeenAt: DateTime.utc(2026, 12, 15, 2),
      sentAt: 'local',
    );
    await store.save(
      initial.copyWith(
        items: [item],
        lastSyncAt: DateTime.utc(2026, 12, 15, 3),
        feeds: [
          LocalFeedStatus(
            key: 'zhihu:di-da-chui:activities',
            name: '我在阳台晒腊肉 · 动态',
            lastSuccessAt: DateTime.utc(2026, 12, 15, 3),
            lastError: null,
            itemCount: 1,
          ),
        ],
      ),
    );
    final loaded = await store.load();
    expect(loaded.items.single.title, '本地一条');
    expect(loaded.items.single.type, ItemType.pin);
    expect(loaded.lastSyncAt!.toUtc(), DateTime.utc(2026, 12, 15, 3));
    expect(loaded.feeds.single.itemCount, 1);
    expect(loaded.errors, isEmpty);
  });

  test(
    'AppState manages local subscriptions and search without backend',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalFeedStore();
      final initial = await store.load();
      await store.save(
        initial.copyWith(
          items: [
            ReadHubItem(
              id: 'i1',
              title: '本地行情速评',
              url: 'https://www.zhihu.com/p/1',
              type: ItemType.article,
              author: '派大星皮皮',
              source: '派大星皮皮',
              excerpt: '今天缩量',
              publishedAt: DateTime.utc(2026, 12, 15),
              firstSeenAt: DateTime.utc(2026, 12, 15),
              sentAt: 'local',
            ),
          ],
        ),
      );
      final state = AppState();
      await state.load();
      expect(state.settings.isConfigured, isFalse);
      expect(state.local.subscriptions, hasLength(3));

      final found = await state.searchLocal('行情');
      expect(found, hasLength(1));
      expect((await state.searchLocal('派大星')), hasLength(1));
      expect(await state.searchLocal('不存在'), isEmpty);

      final added = await state.addLocalSubscription(
        platform: SubscriptionPlatform.bilibili,
        name: '新作者',
        identifier: 'https://space.bilibili.com/42/video',
        source: 'video',
      );
      expect(added.identifier, '42');
      expect(added.sources, ['video']);
      expect(state.local.subscriptions, hasLength(4));

      await state.setLocalSubscriptionEnabled(added.id, false);
      expect(
        state.local.subscriptions.firstWhere((s) => s.id == added.id).enabled,
        isFalse,
      );

      await state.deleteLocalSubscription(added.id);
      expect(state.local.subscriptions, hasLength(3));
    },
  );

  test('LocalZhihuClient pins works with public endpoint', () async {
    selfTestZhihuSignature();
    final client = MockClient((request) async {
      expect(request.url.path, '/pins/xiao-peng-61-47/moments');
      return http.Response(
        jsonEncode({
          'paging': {'is_end': true},
          'data': [
            {
              'type': 'moment',
              'target': {
                'type': 'pin',
                'id': 123,
                'created': 1797314325,
                'excerpt_title': '一条想法',
                'author': {'name': '派大星皮皮'},
                'content': [
                  {'type': 'text', 'content': '想法正文'},
                ],
              },
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final zhihu = ZhihuClient(
      http: DirectHttp(client: client),
      cookiesRaw: '',
    );
    final outcome = await zhihu.fetchPins('xiao-peng-61-47');
    expect(outcome.result.ok, isTrue);
    expect(outcome.result.items, hasLength(1));
    expect(outcome.result.items.first.title, '一条想法');
    expect(outcome.result.items.first.link, 'https://www.zhihu.com/pin/123');
    expect(outcome.result.items.first.content, contains('想法正文'));
  });
}
