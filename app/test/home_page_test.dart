import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/app.dart';
import 'package:out_of_cocoon/data/app_state.dart';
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
        publishedAt: now.subtract(Duration(minutes: index)),
        firstSeenAt: now.subtract(Duration(minutes: index)),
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
    expect(find.text('添加推荐源'), findsOneWidget);
    await tester.tap(find.text('添加推荐源'));
    await tester.pumpAndSettle();
    expect(find.text('推荐合集'), findsOneWidget);
    expect(find.text('中文播客精选'), findsOneWidget);
    expect(find.text('科技与独立写作'), findsOneWidget);
    expect(find.textContaining('忽左忽右'), findsOneWidget);
    expect(find.text('添加合集'), findsNWidgets(4));
  });
}
