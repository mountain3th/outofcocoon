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

Future<void> pickPlatform(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const ValueKey('platform-filter-dropdown')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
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

  test('filters by channel, platform and type in fresh-news order', () {
    final items = [
      item(
        id: 'a1',
        title: 'A1',
        url: 'https://www.zhihu.com/p/1',
        source: 'A',
        type: ItemType.article,
        publishedAt: now,
      ).copyWith(channel: '科技'),
      item(
        id: 'b1',
        title: 'B1',
        url: 'https://t.bilibili.com/1',
        source: 'B',
        type: ItemType.video,
        publishedAt: now.subtract(const Duration(hours: 1)),
      ).copyWith(channel: '科技'),
      item(
        id: 'a2',
        title: 'A2',
        url: 'https://www.zhihu.com/p/2',
        source: 'A',
        type: ItemType.article,
        publishedAt: now.subtract(const Duration(hours: 2)),
      ).copyWith(channel: '财经'),
    ];
    // Mixed feed is chronological (newest first), not round-robin / read-based.
    expect(applyFeedFilters(items).map((e) => e.id).toList(), [
      'a1',
      'b1',
      'a2',
    ]);
    expect(applyFeedFilters(items, channel: '科技').map((e) => e.id).toList(), [
      'a1',
      'b1',
    ]);
    expect(
      applyFeedFilters(
        items,
        channel: '科技',
        platform: SubscriptionPlatform.bilibili,
      ).single.id,
      'b1',
    );
    expect(
      applyFeedFilters(
        items,
        platform: SubscriptionPlatform.zhihu,
        type: ItemType.article,
      ).map((e) => e.id).toList(),
      ['a1', 'a2'],
    );
    expect(applyFeedFilters(items, channel: '不存在'), isEmpty);
  });

  test('roam picks older unread items first then fills from recent', () {
    final oldUnread = item(
      id: 'old-unread',
      title: '旧未读',
      url: 'https://www.zhihu.com/p/11',
      source: 'A',
      type: ItemType.article,
      publishedAt: now.subtract(const Duration(days: 10)),
    );
    final oldRead = item(
      id: 'old-read',
      title: '旧已读',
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
      [oldRead, recent, oldUnread],
      count: 3,
      now: now,
      random: Random(1),
      readIds: {'old-read'},
    );
    expect(picked.map((e) => e.id).toList(), [
      'old-unread',
      'old-read',
      'new1',
    ]);
    expect(
      pickRoamItems(
        [oldRead, oldUnread],
        count: 2,
        now: now,
        random: Random(1),
      ).map((e) => e.id).toSet(),
      {'old-read', 'old-unread'},
    );
    expect(pickRoamItems(const [], now: now), isEmpty);
  });

  test('priority ids put later-fetched items ahead of chronology', () {
    final items = [
      item(
        id: 'new',
        title: '较新条目',
        url: 'https://example.com/1',
        source: '源',
        type: ItemType.article,
        publishedAt: now,
      ),
      item(
        id: 'old',
        title: '较旧条目',
        url: 'https://example.com/2',
        source: '源',
        type: ItemType.article,
        publishedAt: now.subtract(const Duration(hours: 2)),
      ),
    ];
    expect(
      applyFeedFilters(items, priorityIds: ['old']).map((e) => e.id).toList(),
      ['old', 'new'],
    );
    expect(
      applyFeedFilters(items, priorityIds: ['old']).map((e) => e.id).toList(),
      isNot(['new', 'old']),
    );
  });

  testWidgets('home feed filters through right-aligned filter sheet', (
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
    // Filters are collapsed behind a single button instead of taking 3 rows.
    expect(find.byTooltip('筛选'), findsOneWidget);
    expect(find.text('随机漫游'), findsNothing);
    expect(find.text('换一批'), findsNothing);
    expect(find.text('混合'), findsNothing);
    // Platform selector is a compact dropdown on the header's left side.
    expect(
      find.byKey(const ValueKey('platform-filter-dropdown')),
      findsOneWidget,
    );
    expect(find.text('全部平台'), findsOneWidget);

    await pickPlatform(tester, '知乎');
    expect(find.text('知乎回答标题'), findsOneWidget);
    expect(find.text('知乎想法标题'), findsOneWidget);
    expect(find.text('B站视频标题'), findsNothing);

    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    expect(find.text('主题频道'), findsOneWidget);
    expect(find.text('平台'), findsNothing);
    expect(find.text('内容形态'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '回答'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('知乎回答标题'), findsOneWidget);
    expect(find.text('知乎想法标题'), findsNothing);
  });

  testWidgets('topic channel is the primary filter, platform is secondary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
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
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, '全部频道'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '科技'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '财经'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, '科技'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('科技知乎文章'), findsOneWidget);
    expect(find.text('科技B站视频'), findsOneWidget);
    expect(find.text('财经知乎想法'), findsNothing);

    await pickPlatform(tester, 'B站');
    expect(find.text('科技B站视频'), findsOneWidget);
    expect(find.text('科技知乎文章'), findsNothing);
  });

  testWidgets('item menu supports not interested and blocking source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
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

  testWidgets('home feed shows one date header when each day appears', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final nowLocal = DateTime.now();
    final items = [
      item(
        id: 'today-1',
        title: '今天第一条',
        url: 'https://www.zhihu.com/p/101',
        source: '作者A',
        type: ItemType.article,
        publishedAt: nowLocal,
      ),
      item(
        id: 'today-2',
        title: '今天第二条',
        url: 'https://www.zhihu.com/p/102',
        source: '作者B',
        type: ItemType.article,
        publishedAt: nowLocal.subtract(const Duration(minutes: 5)),
      ),
      item(
        id: 'yesterday-1',
        title: '昨天第一条',
        url: 'https://www.zhihu.com/p/103',
        source: '作者C',
        type: ItemType.article,
        publishedAt: nowLocal.subtract(const Duration(days: 1)),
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
    expect(find.textContaining('· 今天'), findsOneWidget);
    expect(find.textContaining('· 昨天'), findsOneWidget);
    expect(find.text('今天第一条'), findsOneWidget);
    expect(find.text('今天第二条'), findsOneWidget);
    expect(find.text('昨天第一条'), findsOneWidget);
  });

  testWidgets('changing platform filter notifies parent refresh scope', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final changes = <SubscriptionPlatform?>[];
    final items = [
      item(
        id: 'p1',
        title: '知乎条目',
        url: 'https://www.zhihu.com/p/1',
        source: '作者A',
        type: ItemType.article,
        publishedAt: now,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedMixView(
              items: items,
              onOpenItem: (_) async {},
              onPlatformFilterChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await pickPlatform(tester, 'B站');
    expect(changes, [SubscriptionPlatform.bilibili]);
  });

  testWidgets('filter selection persists via FeedFilterState when rebuilt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final filterState = FeedFilterState();
    final items = [
      item(
        id: 'p1',
        title: '知乎条目',
        url: 'https://www.zhihu.com/p/1',
        source: '作者A',
        type: ItemType.article,
        publishedAt: now,
      ),
    ];
    Widget build() => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FeedMixView(
            items: items,
            filterState: filterState,
            onOpenItem: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    await pickPlatform(tester, 'B站');
    expect(filterState.platform, SubscriptionPlatform.bilibili);
    expect(find.text('B站'), findsOneWidget);

    // Simulate parent rebuild / element recreation after refresh.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    expect(find.text('B站'), findsOneWidget);
    expect(find.text('知乎条目'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('platform-filter-dropdown')),
        matching: find.text('B站'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('auto loads the next page near the bottom with a loader', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final items = [
      for (var index = 0; index < 45; index++)
        item(
          id: 'page-$index',
          title: '分页条目 $index',
          url: 'https://example.com/feed/$index',
          source: '测试源',
          type: ItemType.article,
          publishedAt: now.subtract(Duration(minutes: index)),
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: controller,
            child: FeedMixView(
              items: items,
              scrollController: controller,
              onOpenItem: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('分页条目 0'), findsOneWidget);
    expect(find.text('分页条目 20'), findsNothing);
    expect(find.text('继续下滑加载更多'), findsOneWidget);

    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('正在加载更多…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(find.text('分页条目 20'), findsOneWidget);
    expect(find.text('正在加载更多…'), findsNothing);

    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('正在加载更多…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(find.text('分页条目 44'), findsOneWidget);
    expect(find.text('已加载全部内容 · 共 45 条'), findsOneWidget);
  });

  testWidgets(
    'filter header slides away on scroll down and returns on pull down',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = [
        for (var index = 0; index < 30; index++)
          item(
            id: 'header-$index',
            title: '头部条目 $index',
            url: 'https://example.com/feed/$index',
            source: '测试源',
            type: ItemType.article,
            publishedAt: now.subtract(Duration(minutes: index)),
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: FeedMixView(
                items: items,
                scrollController: controller,
                onOpenItem: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      const dropdownKey = ValueKey('platform-filter-dropdown');
      expect(find.byKey(dropdownKey), findsOneWidget);

      controller.jumpTo(300);
      await tester.pumpAndSettle();
      expect(find.byKey(dropdownKey), findsNothing);
      expect(find.byTooltip('筛选'), findsNothing);

      // Slow pull-down in small steps should still bring the header back.
      for (var i = 0; i < 6; i++) {
        controller.jumpTo(controller.offset - 4);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byKey(dropdownKey), findsOneWidget);
      expect(find.byTooltip('筛选'), findsOneWidget);

      // Slow scroll down in small steps should hide it again.
      for (var i = 0; i < 6; i++) {
        controller.jumpTo(controller.offset + 4);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byKey(dropdownKey), findsNothing);
    },
  );
}
