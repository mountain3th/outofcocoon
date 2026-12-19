import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:out_of_cocoon/core/profile_url.dart';
import 'package:out_of_cocoon/data/app_state.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_service.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_store.dart';
import 'package:out_of_cocoon/data/local_fetch/local_http.dart';
import 'package:out_of_cocoon/data/local_fetch/local_item_mapper.dart';
import 'package:out_of_cocoon/data/local_fetch/local_models.dart';
import 'package:out_of_cocoon/data/local_fetch/local_subscription_name.dart';
import 'package:out_of_cocoon/data/local_fetch/local_zhihu.dart';
import 'package:out_of_cocoon/data/models.dart';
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
    expect(mapped.platform, SubscriptionPlatform.zhihu);
    expect(mapped.channel, '财经');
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

  test('LocalFeedStore starts empty and round-trips saved data', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalFeedStore();
    final initial = await store.load();
    expect(initial.subscriptions, isEmpty);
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
            ),
          ],
        ),
      );
      final state = AppState();
      await state.load();
      expect(state.local.subscriptions, isEmpty);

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
      expect(state.local.subscriptions, hasLength(1));

      await state.setLocalSubscriptionEnabled(added.id, false);
      expect(
        state.local.subscriptions.firstWhere((s) => s.id == added.id).enabled,
        isFalse,
      );

      await state.deleteLocalSubscription(added.id);
      expect(state.local.subscriptions, isEmpty);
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

  test('resolves Bilibili and RSS subscription names', () async {
    final biliClient = MockClient((request) async {
      expect(request.url.path, '/x/web-interface/card');
      expect(request.url.queryParameters['mid'], '293191032');
      return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            'card': {'name': '呼吸菌QAQ'},
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final biliResolver = LocalSubscriptionNameResolver(
      http: DirectHttp(client: biliClient),
      cookieReader: (_) async => '',
    );
    expect(
      await biliResolver.resolve(
        SubscriptionPlatform.bilibili,
        'https://space.bilibili.com/293191032/video',
      ),
      '呼吸菌QAQ',
    );

    final rssClient = MockClient((request) async {
      return http.Response(
        '<?xml version="1.0"?><rss version="2.0"><channel>'
        '<title>示例博客</title>'
        '<item><title>文章</title><link>https://example.com/1</link></item>'
        '</channel></rss>',
        200,
        headers: {'content-type': 'application/xml; charset=utf-8'},
      );
    });
    final rssResolver = LocalSubscriptionNameResolver(
      http: DirectHttp(client: rssClient),
      cookieReader: (_) async => '',
    );
    expect(
      await rssResolver.resolve(
        SubscriptionPlatform.rss,
        'https://example.com/feed.xml',
      ),
      '示例博客',
    );
  });

  test('resolves Zhihu name via signed API then pins fallback', () async {
    final signedRequests = <String>[];
    final signedClient = MockClient((request) async {
      expect(request.url.path, '/api/v4/members/xiao-peng-61-47');
      expect(request.headers['x-zse-96'], startsWith('2.0_'));
      signedRequests.add(request.url.path);
      return http.Response(
        jsonEncode({'name': '派大星皮皮'}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final signedResolver = LocalSubscriptionNameResolver(
      http: DirectHttp(client: signedClient),
      cookieReader: (_) async => 'd_c0=abc; __zse_ck=xyz; z_c0=session',
    );
    expect(
      await signedResolver.resolve(
        SubscriptionPlatform.zhihu,
        'https://www.zhihu.com/people/xiao-peng-61-47',
      ),
      '派大星皮皮',
    );
    expect(signedRequests, hasLength(1));

    final fallbackClient = MockClient((request) async {
      expect(request.url.path, '/pins/di-da-chui/moments');
      return http.Response(
        jsonEncode({
          'data': [
            {
              'target': {
                'author': {'name': '我在阳台晒腊肉'},
              },
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final fallbackResolver = LocalSubscriptionNameResolver(
      http: DirectHttp(client: fallbackClient),
      cookieReader: (_) async => '',
    );
    expect(
      await fallbackResolver.resolve(SubscriptionPlatform.zhihu, 'di-da-chui'),
      '我在阳台晒腊肉',
    );
  });

  test('name resolver returns null for invalid identifiers', () async {
    final resolver = LocalSubscriptionNameResolver(
      http: DirectHttp(client: MockClient((_) async => http.Response('', 404))),
      cookieReader: (_) async => '',
    );
    expect(
      await resolver.resolve(SubscriptionPlatform.bilibili, 'not-a-uid'),
      isNull,
    );
    expect(
      await resolver.resolve(SubscriptionPlatform.zhihu, 'bad id!'),
      isNull,
    );
    expect(await resolver.resolve(SubscriptionPlatform.bilibili, ''), isNull);
  });

  test('mapScrapedItem auto-classifies content channel at fetch time', () {
    final now = DateTime.utc(2026, 12, 16, 2);
    final item = FeedItem(
      title: 'A股缩量行情复盘',
      link: 'https://www.zhihu.com/question/2/answer/3',
      author: '作者',
      content: '<p>今天讨论仓位和指数。</p>',
    );
    final auto = mapScrapedItem(item, sourceName: '作者', now: now);
    expect(auto!.channel, '财经');
  });

  test('AppState stores read/dismissed/blocked state locally', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    final a = ReadHubItem(
      id: 'a',
      title: 'A',
      url: 'https://www.zhihu.com/p/1',
      type: ItemType.article,
      author: '作者A',
      source: '作者A',
      excerpt: null,
      publishedAt: DateTime.utc(2026, 12, 15),
      firstSeenAt: DateTime.utc(2026, 12, 15),
    );
    final b = ReadHubItem(
      id: 'b',
      title: 'B',
      url: 'https://t.bilibili.com/2',
      type: ItemType.dynamic,
      author: '作者B',
      source: '作者B',
      excerpt: null,
      publishedAt: DateTime.utc(2026, 12, 15),
      firstSeenAt: DateTime.utc(2026, 12, 15),
    );
    expect(state.visibleItems([a, b]), hasLength(2));
    await state.markItemRead('a');
    expect(state.isRead('a'), isTrue);
    await state.dismissItem('b');
    expect(state.visibleItems([a, b]).map((e) => e.id).toList(), ['a']);
    await state.blockSource('作者A');
    expect(state.visibleItems([a, b]), isEmpty);
    expect(state.blockedSources, contains('作者A'));

    final restored = AppState();
    await restored.load();
    expect(restored.isRead('a'), isTrue);
    expect(restored.blockedSources, contains('作者A'));
    expect(restored.dismissedCount, 1);

    await restored.unblockSource('作者A');
    expect(restored.visibleItems([a]).single.id, 'a');
    await restored.restoreDismissed();
    expect(restored.dismissedCount, 0);
    await restored.clearReadHistory();
    expect(restored.readIds, isEmpty);
  });

  test('adding the same local subscription twice is deduplicated', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    final first = await state.addLocalSubscription(
      platform: SubscriptionPlatform.xiaohongshu,
      name: '测试',
      identifier: '5ff0e6500000000001008400',
      source: 'notes',
    );
    final second = await state.addLocalSubscription(
      platform: SubscriptionPlatform.xiaohongshu,
      name: '测试2',
      identifier:
          'https://www.xiaohongshu.com/user/profile/5ff0e6500000000001008400',
      source: 'notes',
    );
    expect(second.id, first.id);
    expect(state.local.subscriptions, hasLength(1));
  });

  test('disabling a subscription hides its items until re-enabled', () async {
    SharedPreferences.setMockInitialValues({});
    const subscription = Subscription(
      id: 'local-zhihu-a',
      platform: SubscriptionPlatform.zhihu,
      name: '作者A',
      identifier: 'xiao-peng-61-47',
      sources: ['activities'],
      includeTypes: [],
      enabled: true,
    );
    final now = DateTime.utc(2026, 12, 16, 2);
    final localItem = ReadHubItem(
      id: 'item-a',
      title: '作者A的条目',
      url: 'https://www.zhihu.com/p/1',
      type: ItemType.article,
      author: '作者A',
      source: '作者A',
      excerpt: '摘要',
      platform: SubscriptionPlatform.zhihu,
      channel: '未分类',
      publishedAt: now,
      firstSeenAt: now,
    );
    await LocalFeedStore().save(
      LocalFeedSnapshot(
        subscriptions: const [subscription],
        items: [localItem],
        feeds: const [
          LocalFeedStatus(
            key: 'zhihu:xiao-peng-61-47:activities',
            name: '作者A · 动态',
            lastSuccessAt: null,
            lastError: '测试错误',
            itemCount: 0,
          ),
        ],
      ),
    );
    final state = AppState();
    await state.load();
    expect(state.visibleItems(state.local.items), hasLength(1));
    expect(await state.searchLocal('作者A'), hasLength(1));
    expect(state.local.errors, hasLength(1));

    await state.setLocalSubscriptionEnabled(subscription.id, false);
    expect(state.visibleItems(state.local.items), isEmpty);
    expect(await state.searchLocal('作者A'), isEmpty);
    expect(state.local.errors, isEmpty);

    await state.setLocalSubscriptionEnabled(subscription.id, true);
    expect(state.visibleItems(state.local.items), hasLength(1));
  });

  test('concurrent refresh calls share the same in-flight future', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _ControlledLocalFeedService();
    final state = AppState(localService: service);
    await state.load();
    var firstDone = false;
    var secondDone = false;
    final first = state.refreshLocal().then((_) => firstDone = true);
    final second = state.refreshLocal().then((_) => secondDone = true);
    await Future<void>.delayed(Duration.zero);
    expect(service.calls, 1);
    expect(state.localRefreshing, isTrue);
    expect(firstDone, isFalse);
    expect(secondDone, isFalse);
    service.completer.complete(state.local);
    await Future.wait([first, second]);
    expect(firstDone, isTrue);
    expect(secondDone, isTrue);
    expect(state.localRefreshing, isFalse);
    expect(service.calls, 1);
  });

  test('refresh streams partial snapshots and fronts later batches', () async {
    SharedPreferences.setMockInitialValues({});
    String? firstTitle;
    String? secondTitle;
    final directHttp = DirectHttp(
      client: MockClient((request) async {
        final path = request.url.path;
        final title = path.contains('aaaaaaaa') ? '第一批内容' : '第二批内容';
        return http.Response(
          '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({
            'props': {
              'pageProps': {
                'podcast': {
                  'title': title,
                  'author': '主播',
                  'episodes': [
                    {'eid': path.contains('aaaaaaaa') ? 'epa' : 'epb', 'title': title, 'description': '简介', 'pubDate': '2026-12-15T09:03:44.985Z'},
                  ],
                },
              },
            },
          })}</script></html>',
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }),
    );
    final service = LocalFeedService(
      http: directHttp,
      cookieReader: (_) async => null,
    );
    final current = const LocalFeedSnapshot(
      subscriptions: [
        Subscription(
          id: 'a',
          platform: SubscriptionPlatform.xiaoyuzhou,
          name: '播客A',
          identifier: 'aaaaaaaaaaaaaaaaaaaaaaaa',
          sources: ['episodes'],
          includeTypes: [],
          enabled: true,
        ),
        Subscription(
          id: 'b',
          platform: SubscriptionPlatform.xiaoyuzhou,
          name: '播客B',
          identifier: 'bbbbbbbbbbbbbbbbbbbbbbbb',
          sources: ['episodes'],
          includeTypes: [],
          enabled: true,
        ),
      ],
    );
    final progress = <LocalFeedSnapshot>[];
    final result = await service.refresh(
      current: current,
      now: DateTime.utc(2026, 12, 16, 12),
      onProgress: progress.add,
    );
    expect(progress, hasLength(2));
    expect(progress[0].items, hasLength(1));
    expect(progress[0].items.first.title, '第一批内容');
    expect(progress[0].frontItemIds, hasLength(1));
    expect(progress[1].items, hasLength(2));
    expect(progress[1].frontItemIds, hasLength(2));
    expect(result.items, hasLength(2));
    expect(result.frontItemIds, hasLength(2));
    // Second batch wins the front position over the first batch.
    final firstId = progress[0].frontItemIds.first;
    final secondId = result.frontItemIds.first;
    expect(secondId, isNot(firstId));
    expect(result.frontItemIds, [secondId, firstId]);
    firstTitle = result.items.first.title;
    secondTitle = result.items.last.title;
    expect({firstTitle, secondTitle}, {'第一批内容', '第二批内容'});
  });

  test('AppState exposes partial refresh results before completion', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _ControlledLocalFeedService();
    final state = AppState(localService: service);
    await state.load();
    final future = state.refreshLocal();
    await Future<void>.delayed(Duration.zero);
    final now = DateTime.utc(2026, 12, 16, 12);
    final partialItem = ReadHubItem(
      id: 'partial-item',
      title: '先行显示的内容',
      url: 'https://example.com/partial',
      type: ItemType.article,
      author: '作者',
      source: '作者',
      excerpt: '摘要',
      publishedAt: now,
      firstSeenAt: now,
    );
    final partial = LocalFeedSnapshot(
      items: [partialItem],
      frontItemIds: const ['partial-item'],
    );
    service.onProgress!(partial);
    expect(state.local.items.single.title, '先行显示的内容');
    expect(state.localRefreshing, isTrue);
    service.completer.complete(partial);
    await future;
    expect(state.localRefreshing, isFalse);
    expect(state.local.frontItemIds, ['partial-item']);
  });
}

class _ControlledLocalFeedService extends LocalFeedService {
  _ControlledLocalFeedService() : super(cookieReader: (_) async => null);

  final completer = Completer<LocalFeedSnapshot>();
  int calls = 0;
  void Function(LocalFeedSnapshot snapshot)? onProgress;

  @override
  Future<LocalFeedSnapshot> refresh({
    required LocalFeedSnapshot current,
    DateTime? now,
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
    void Function(LocalFeedSnapshot snapshot)? onProgress,
  }) {
    calls++;
    this.onProgress = onProgress;
    return completer.future;
  }
}
