import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/app.dart';
import 'package:out_of_cocoon/data/app_state.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_service.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_store.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('starts in local mode without backend and opens settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    final state = AppState();
    await state.load();

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('茧外'), findsOneWidget);
    expect(find.byKey(const ValueKey('brand-icon')), findsOneWidget);
    expect(find.text('茧外 · OutOfCocoon'), findsNothing);
    expect(find.text('每日新鲜事'), findsNothing);
    expect(find.text('管理订阅'), findsOneWidget);
    expect(find.text('抓取凭证设置'), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    expect(find.text('服务地址'), findsNothing);
    expect(find.text('API Token'), findsNothing);
    expect(find.text('订阅'), findsOneWidget);
  });

  testWidgets('shows back-to-top button after scrolling and returns to top', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final todayNoon = DateTime(now.year, now.month, now.day, 12);
    final items = List.generate(
      30,
      (index) => ReadHubItem(
        id: 'item-$index',
        title: '第 $index 条',
        url: 'https://www.zhihu.com/p/$index',
        type: ItemType.article,
        author: '作者$index',
        source: '作者$index',
        excerpt: '摘要内容 $index',
        publishedAt: todayNoon.subtract(Duration(minutes: index)),
        firstSeenAt: todayNoon.subtract(Duration(minutes: index)),
      ),
    );
    await LocalFeedStore().save(LocalFeedSnapshot(items: items));
    final state = AppState();
    await state.load();

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('每日新鲜事'), findsNothing);
    expect(find.text('数据仅保存在本机'), findsNothing);
    expect(
      find.byKey(const ValueKey('platform-filter-dropdown')),
      findsOneWidget,
    );
    expect(find.textContaining('本地 '), findsNothing);
    expect(find.byTooltip('筛选'), findsOneWidget);
    expect(find.byTooltip('回到顶部'), findsNothing);

    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.byTooltip('回到顶部'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('platform-filter-dropdown')),
      findsNothing,
    );
    expect(find.text('茧外'), findsNothing);
    expect(find.byKey(const ValueKey('brand-icon')), findsNothing);

    // Pull down a little: brand bar and filters return at the top of the
    // viewport even though the first item is still far above.
    await tester.drag(find.byType(ListView), const Offset(0, 160));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('platform-filter-dropdown')),
      findsOneWidget,
    );
    expect(find.byTooltip('筛选'), findsOneWidget);
    expect(find.text('茧外'), findsOneWidget);
    expect(find.byKey(const ValueKey('brand-icon')), findsOneWidget);
    expect(find.text('第 0 条'), findsNothing);

    await tester.tap(find.byTooltip('回到顶部'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('回到顶部'), findsNothing);
    expect(find.byTooltip('筛选'), findsOneWidget);
    expect(find.text('第 0 条'), findsOneWidget);
  });

  testWidgets('empty home links to recommended sources', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    final state = AppState();
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('添加推荐源'), findsOneWidget);
    await tester.tap(find.text('添加推荐源'));
    await tester.pumpAndSettle();
    expect(find.text('推荐合集'), findsOneWidget);
    expect(find.text('中文播客精选'), findsOneWidget);
    expect(find.text('科技与独立写作'), findsOneWidget);
    expect(find.textContaining('忽左忽右'), findsOneWidget);
    expect(find.text('添加合集'), findsNWidgets(4));
  });

  testWidgets('first run shows onboarding and opens recommended sources', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用茧外'), findsOneWidget);
    expect(find.text('去添加推荐合集'), findsOneWidget);
    expect(find.text('去登录抓取凭证'), findsOneWidget);

    await tester.tap(find.text('去添加推荐合集'));
    await tester.pumpAndSettle();
    expect(find.text('推荐合集'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('readhub.onboarding.completed.v1'), isTrue);
  });

  testWidgets('home shows today only until history is requested', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 10);
    final yesterday = today.subtract(const Duration(days: 1));
    final items = [
      ReadHubItem(
        id: 'today-item',
        title: '今天的条目',
        url: 'https://www.zhihu.com/p/today',
        type: ItemType.article,
        author: '作者',
        source: '作者',
        excerpt: '摘要',
        publishedAt: today,
        firstSeenAt: today,
      ),
      ReadHubItem(
        id: 'old-item',
        title: '昨天的历史条目',
        url: 'https://www.zhihu.com/p/old',
        type: ItemType.article,
        author: '作者',
        source: '作者',
        excerpt: '摘要',
        publishedAt: yesterday,
        firstSeenAt: yesterday,
      ),
    ];
    await LocalFeedStore().save(LocalFeedSnapshot(items: items));
    final state = AppState();
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('今天的条目'), findsOneWidget);
    expect(find.text('昨天的历史条目'), findsNothing);
    expect(find.text('回看历史数据（1 条）'), findsOneWidget);

    await tester.tap(find.text('回看历史数据（1 条）'));
    await tester.pumpAndSettle();
    expect(find.text('今天的条目'), findsOneWidget);
    expect(find.text('昨天的历史条目'), findsOneWidget);
    expect(find.text('仅看今天'), findsOneWidget);

    await tester.tap(find.text('仅看今天'));
    await tester.pumpAndSettle();
    expect(find.text('昨天的历史条目'), findsNothing);
  });

  testWidgets('opening home triggers background refresh when subscribed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    await LocalFeedStore().save(
      const LocalFeedSnapshot(
        subscriptions: [
          Subscription(
            id: 'sub-1',
            platform: SubscriptionPlatform.xiaoyuzhou,
            name: '忽左忽右',
            identifier: '5e4ee557418a84a0466737b7',
            sources: ['episodes'],
            includeTypes: [],
            enabled: true,
          ),
        ],
      ),
    );
    final service = _TrackingLocalFeedService();
    final state = AppState(localService: service);
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.refreshCalls, 1);
  });

  testWidgets('opening home refreshes only platforms not refreshed recently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    await LocalFeedStore().save(
      LocalFeedSnapshot(
        subscriptions: const [
          Subscription(
            id: 'sub-recent',
            platform: SubscriptionPlatform.xiaoyuzhou,
            name: '忽左忽右',
            identifier: '5e4ee557418a84a0466737b7',
            sources: ['episodes'],
            includeTypes: [],
            enabled: true,
          ),
          Subscription(
            id: 'sub-old',
            platform: SubscriptionPlatform.douban,
            name: '豆瓣用户',
            identifier: 'mumudancing',
            sources: ['statuses'],
            includeTypes: [],
            enabled: true,
          ),
        ],
        platformSyncAt: {
          SubscriptionPlatform.xiaoyuzhou: DateTime.now().subtract(
            const Duration(minutes: 2),
          ),
        },
      ),
    );
    final service = _TrackingLocalFeedService();
    final state = AppState(localService: service);
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.refreshCalls, 1);
    expect(service.lastPlatforms, {SubscriptionPlatform.douban});
  });

  testWidgets('opening home skips auto refresh when all platforms are recent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    await LocalFeedStore().save(
      LocalFeedSnapshot(
        subscriptions: const [
          Subscription(
            id: 'sub-recent',
            platform: SubscriptionPlatform.xiaoyuzhou,
            name: '忽左忽右',
            identifier: '5e4ee557418a84a0466737b7',
            sources: ['episodes'],
            includeTypes: [],
            enabled: true,
          ),
        ],
        platformSyncAt: {
          SubscriptionPlatform.xiaoyuzhou: DateTime.now().subtract(
            const Duration(minutes: 2),
          ),
        },
      ),
    );
    final service = _TrackingLocalFeedService();
    final state = AppState(localService: service);
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.refreshCalls, 0);
  });

  testWidgets('feed error notice sits at bottom and can be muted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    await LocalFeedStore().save(
      const LocalFeedSnapshot(
        subscriptions: [
          Subscription(
            id: 'sub-err',
            platform: SubscriptionPlatform.xiaohongshu,
            name: '测试小红书',
            identifier: '5ff0e6500000000001008400',
            sources: ['notes'],
            includeTypes: [],
            enabled: true,
          ),
        ],
        feeds: [
          LocalFeedStatus(
            key: 'xiaohongshu:5ff0e6500000000001008400:notes',
            name: '测试小红书 · 笔记',
            lastSuccessAt: null,
            lastError: '未获取到小红书用户数据，请确认用户 ID。',
            itemCount: 0,
          ),
        ],
      ),
    );
    final state = AppState(localService: _TrackingLocalFeedService());
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('error-notice-bar')), findsOneWidget);
    expect(find.textContaining('未获取到小红书用户数据'), findsOneWidget);
    expect(find.text('不再提醒'), findsOneWidget);

    await tester.tap(find.text('不再提醒'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('error-notice-bar')), findsNothing);
    expect(
      state.isErrorMuted('xiaohongshu:5ff0e6500000000001008400:notes'),
      isTrue,
    );

    final reloaded = AppState(localService: _TrackingLocalFeedService());
    await reloaded.load();
    await tester.pumpWidget(
      AppScope(
        state: reloaded,
        child: ReadHubApp(state: reloaded),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('error-notice-bar')), findsNothing);
  });
}

class _TrackingLocalFeedService extends LocalFeedService {
  _TrackingLocalFeedService() : super(cookieReader: (_) async => null);

  int refreshCalls = 0;

  Set<SubscriptionPlatform>? lastPlatforms;

  @override
  Future<LocalFeedSnapshot> refresh({
    required LocalFeedSnapshot current,
    DateTime? now,
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
    void Function(LocalFeedSnapshot snapshot)? onProgress,
  }) async {
    refreshCalls++;
    lastPlatforms = platforms ?? (platform == null ? null : {platform});
    return current;
  }
}
