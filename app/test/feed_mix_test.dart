import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/core/feed_mix.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/widgets/feed_mix_view.dart';

ReadHubItem item({
  required String id,
  required String title,
  required String url,
  required String source,
  required ItemType type,
  required DateTime publishedAt,
}) {
  return ReadHubItem(
    id: id,
    title: title,
    url: url,
    type: type,
    author: source,
    source: source,
    excerpt: '摘要',
    publishedAt: publishedAt,
    firstSeenAt: publishedAt,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 16, 12);

  test('infers platform from item URL', () {
    expect(
      platformForUrl('https://www.zhihu.com/question/1/answer/2'),
      SubscriptionPlatform.zhihu,
    );
    expect(
      platformForUrl('https://t.bilibili.com/123'),
      SubscriptionPlatform.bilibili,
    );
    expect(
      platformForUrl('https://www.bilibili.com/video/BV1abc'),
      SubscriptionPlatform.bilibili,
    );
    expect(
      platformForUrl('https://example.com/feed/1'),
      SubscriptionPlatform.rss,
    );
  });

  test('mixed flow round-robins by source while keeping recency in group', () {
    final items = [
      item(
        id: 'a1',
        title: 'A1',
        url: 'https://www.zhihu.com/p/1',
        source: '作者A',
        type: ItemType.article,
        publishedAt: now,
      ),
      item(
        id: 'a2',
        title: 'A2',
        url: 'https://www.zhihu.com/p/2',
        source: '作者A',
        type: ItemType.article,
        publishedAt: now.subtract(const Duration(hours: 1)),
      ),
      item(
        id: 'a3',
        title: 'A3',
        url: 'https://www.zhihu.com/p/3',
        source: '作者A',
        type: ItemType.article,
        publishedAt: now.subtract(const Duration(hours: 9)),
      ),
      item(
        id: 'b1',
        title: 'B1',
        url: 'https://t.bilibili.com/1',
        source: 'UP主B',
        type: ItemType.dynamic,
        publishedAt: now.subtract(const Duration(hours: 2)),
      ),
      item(
        id: 'b2',
        title: 'B2',
        url: 'https://t.bilibili.com/2',
        source: 'UP主B',
        type: ItemType.dynamic,
        publishedAt: now.subtract(const Duration(hours: 3)),
      ),
    ];
    final mixed = mixItemsBySource(items);
    expect(mixed.map((e) => e.id).toList(), ['a1', 'b1', 'a2', 'b2', 'a3']);
  });

  test(
    'filters by platform and type and preserves chronology per platform',
    () {
      final items = [
        item(
          id: 'z1',
          title: 'Z1',
          url: 'https://www.zhihu.com/p/1',
          source: 'A',
          type: ItemType.article,
          publishedAt: now.subtract(const Duration(hours: 1)),
        ),
        item(
          id: 'z2',
          title: 'Z2',
          url: 'https://www.zhihu.com/pin/2',
          source: 'B',
          type: ItemType.pin,
          publishedAt: now,
        ),
        item(
          id: 'b1',
          title: 'B1',
          url: 'https://t.bilibili.com/1',
          source: 'C',
          type: ItemType.dynamic,
          publishedAt: now,
        ),
        item(
          id: 'r1',
          title: 'R1',
          url: 'https://example.com/1',
          source: 'D',
          type: ItemType.other,
          publishedAt: now,
        ),
      ];
      expect(
        applyFeedFilters(
          items,
          platform: SubscriptionPlatform.zhihu,
        ).map((e) => e.id).toList(),
        ['z2', 'z1'],
      );
      expect(
        applyFeedFilters(
          items,
          platform: SubscriptionPlatform.zhihu,
          type: ItemType.answer,
        ),
        isEmpty,
      );
      expect(
        applyFeedFilters(
          items,
          platform: SubscriptionPlatform.zhihu,
          type: ItemType.pin,
        ).single.id,
        'z2',
      );
    },
  );

  test('roam picks older items first then fills from recent', () {
    final old1 = item(
      id: 'old1',
      title: '旧1',
      url: 'https://www.zhihu.com/p/11',
      source: 'A',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(days: 10)),
    );
    final old2 = item(
      id: 'old2',
      title: '旧2',
      url: 'https://www.zhihu.com/p/12',
      source: 'B',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(days: 9)),
    );
    final recent = item(
      id: 'new1',
      title: '新1',
      url: 'https://www.zhihu.com/p/13',
      source: 'C',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(hours: 1)),
    );
    final picked = pickRoamItems(
      [old1, old2, recent],
      count: 2,
      now: now,
      random: Random(1),
    );
    expect(picked.map((e) => e.id).toSet(), {'old1', 'old2'});
    final pickedWithFill = pickRoamItems(
      [old1, recent],
      count: 2,
      now: now,
      random: Random(1),
    );
    expect(pickedWithFill.map((e) => e.id).toSet(), {'old1', 'new1'});
    expect(pickRoamItems(const [], now: now), isEmpty);
  });

  testWidgets('feed mix view filters by platform and offers shuffle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = [
      item(
        id: 'z1',
        title: '知乎回答标题',
        url: 'https://www.zhihu.com/question/1/answer/2',
        source: '派大星皮皮',
        type: ItemType.answer,
        publishedAt: now,
      ),
      item(
        id: 'z2',
        title: '知乎想法标题',
        url: 'https://www.zhihu.com/pin/2',
        source: '我在阳台晒腊肉',
        type: ItemType.pin,
        publishedAt: now.subtract(const Duration(hours: 1)),
      ),
      item(
        id: 'b1',
        title: 'B站视频标题',
        url: 'https://www.bilibili.com/video/BV1abc',
        source: '呼吸菌QAQ',
        type: ItemType.video,
        publishedAt: now.subtract(const Duration(hours: 2)),
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedMixView(items: items, onOpenItem: (_) async {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('混合'), findsOneWidget);
    expect(find.text('知乎'), findsOneWidget);
    expect(find.text('B站'), findsOneWidget);
    expect(find.text('RSS'), findsOneWidget);
    expect(find.text('换一批'), findsOneWidget);
    expect(find.text('随机漫游'), findsOneWidget);

    await tester.tap(find.text('知乎'));
    await tester.pumpAndSettle();
    expect(find.text('知乎回答标题'), findsOneWidget);
    expect(find.text('知乎想法标题'), findsOneWidget);
    expect(find.text('B站视频标题'), findsNothing);
    expect(find.text('随机漫游'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, '回答'));
    await tester.pumpAndSettle();
    expect(find.text('知乎回答标题'), findsOneWidget);
    expect(find.text('知乎想法标题'), findsNothing);
  });

  test('filters by topic channel and combines with platform/type', () {
    final items = [
      item(
        id: 'c1',
        title: '科技1',
        url: 'https://www.zhihu.com/p/21',
        source: 'A',
        type: ItemType.article,
        publishedAt: now,
      ).copyWith(channel: '科技'),
      item(
        id: 'c2',
        title: '财经1',
        url: 'https://www.zhihu.com/p/22',
        source: 'B',
        type: ItemType.article,
        publishedAt: now,
      ).copyWith(channel: '财经'),
      item(
        id: 'c3',
        title: '科技B站',
        url: 'https://www.bilibili.com/video/BV1abc',
        source: 'C',
        type: ItemType.video,
        publishedAt: now,
      ).copyWith(channel: '科技'),
    ];
    expect(applyFeedFilters(items, channel: '科技').map((e) => e.id).toList(), [
      'c1',
      'c3',
    ]);
    expect(
      applyFeedFilters(
        items,
        channel: '科技',
        platform: SubscriptionPlatform.zhihu,
      ).single.id,
      'c1',
    );
    expect(applyFeedFilters(items, channel: '不存在'), isEmpty);
  });

  testWidgets('topic channel is the primary filter, platform is secondary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = [
      item(
        id: 'tech-z',
        title: '科技知乎文章',
        url: 'https://www.zhihu.com/p/1',
        source: '作者A',
        type: ItemType.article,
        publishedAt: now,
      ).copyWith(channel: '科技'),
      item(
        id: 'tech-b',
        title: '科技B站视频',
        url: 'https://www.bilibili.com/video/BV1abc',
        source: 'UP主B',
        type: ItemType.video,
        publishedAt: now.subtract(const Duration(hours: 1)),
      ).copyWith(channel: '科技'),
      item(
        id: 'fin-z',
        title: '财经知乎想法',
        url: 'https://www.zhihu.com/pin/2',
        source: '作者C',
        type: ItemType.pin,
        publishedAt: now.subtract(const Duration(hours: 2)),
      ).copyWith(channel: '财经'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedMixView(items: items, onOpenItem: (_) async {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('全部频道'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ChoiceChip), matching: find.text('科技')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(ChoiceChip), matching: find.text('混合')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: find.byType(ChoiceChip), matching: find.text('科技')),
    );
    await tester.pumpAndSettle();
    expect(find.text('科技知乎文章'), findsOneWidget);
    expect(find.text('科技B站视频'), findsOneWidget);
    expect(find.text('财经知乎想法'), findsNothing);

    await tester.tap(
      find.descendant(of: find.byType(ChoiceChip), matching: find.text('B站')),
    );
    await tester.pumpAndSettle();
    expect(find.text('科技B站视频'), findsOneWidget);
    expect(find.text('科技知乎文章'), findsNothing);
    expect(find.text('随机漫游'), findsNothing);
  });

  test('unread items rank before read items and decay with age', () {
    final unreadOld = item(
      id: 'unread-old',
      title: '旧的未读',
      url: 'https://www.zhihu.com/p/31',
      source: 'A',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(days: 5)),
    );
    final unreadNew = item(
      id: 'unread-new',
      title: '新的未读',
      url: 'https://www.zhihu.com/p/32',
      source: 'B',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(hours: 1)),
    );
    final readNew = item(
      id: 'read-new',
      title: '新的已读',
      url: 'https://www.zhihu.com/p/33',
      source: 'C',
      type: ItemType.article,
      publishedAt: now,
    );
    final ranked = rankFeedItems(
      [readNew, unreadOld, unreadNew],
      readIds: {'read-new'},
      now: now,
    );
    expect(ranked.map((e) => e.id).toList(), [
      'unread-new',
      'unread-old',
      'read-new',
    ]);
    expect(
      feedRankScore(unreadNew, now: now),
      greaterThan(feedRankScore(unreadOld, now: now)),
    );
    expect(
      feedRankScore(unreadOld, readIds: {'unread-old'}, now: now),
      lessThan(feedRankScore(unreadNew, now: now)),
    );
  });

  test('roam prefers unread old items over read old items', () {
    final oldUnread = item(
      id: 'u-old',
      title: '旧未读',
      url: 'https://www.zhihu.com/p/41',
      source: 'A',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(days: 10)),
    );
    final oldRead = item(
      id: 'r-old',
      title: '旧已读',
      url: 'https://www.zhihu.com/p/42',
      source: 'B',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(days: 11)),
    );
    final picked = pickRoamItems(
      [oldRead, oldUnread],
      count: 2,
      now: now,
      random: Random(2),
      readIds: {'r-old'},
    );
    expect(picked.first.id, 'u-old');
    expect(picked.map((e) => e.id).toSet(), {'u-old', 'r-old'});
  });

  testWidgets('item menu supports not interested and blocking source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dismissed = <String>[];
    final blocked = <String>[];
    final items = [
      item(
        id: 'm1',
        title: '可操作条目',
        url: 'https://www.zhihu.com/question/1/answer/2',
        source: '派大星皮皮',
        type: ItemType.answer,
        publishedAt: now,
      ),
      item(
        id: 'm2',
        title: '另一个条目',
        url: 'https://t.bilibili.com/2',
        source: '呼吸菌QAQ',
        type: ItemType.dynamic,
        publishedAt: now.subtract(const Duration(hours: 1)),
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedMixView(
              items: items,
              now: now,
              onOpenItem: (_) async {},
              onDismissItem: (item) => dismissed.add(item.id),
              onBlockSource: (item) => blocked.add(item.source),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menus = find.byTooltip('更多');
    expect(menus, findsWidgets);
    await tester.tap(menus.first);
    await tester.pumpAndSettle();
    expect(find.text('不感兴趣'), findsOneWidget);
    expect(find.textContaining('屏蔽来源'), findsWidgets);
    await tester.tap(find.text('不感兴趣'));
    await tester.pumpAndSettle();
    expect(dismissed, isNotEmpty);
  });
}
