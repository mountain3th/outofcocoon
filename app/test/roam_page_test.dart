import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/data/app_state.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/pages/roam_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('random roam is a separate page with its own shuffle', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    final now = DateTime.now();
    final items = [
      ReadHubItem(
        id: 'r1',
        title: '旧内容一',
        url: 'https://www.zhihu.com/p/1',
        type: ItemType.article,
        author: '作者A',
        source: '作者A',
        excerpt: '摘要',
        publishedAt: now.subtract(const Duration(days: 10)),
        firstSeenAt: now.subtract(const Duration(days: 10)),
      ),
      ReadHubItem(
        id: 'r2',
        title: '新内容二',
        url: 'https://t.bilibili.com/2',
        type: ItemType.dynamic,
        author: 'UP主B',
        source: 'UP主B',
        excerpt: '摘要',
        publishedAt: now.subtract(const Duration(hours: 1)),
        firstSeenAt: now.subtract(const Duration(hours: 1)),
      ),
    ];
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(home: RoamPage(items: items)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('随机漫游'), findsOneWidget);
    expect(find.text('换一批'), findsOneWidget);
    expect(find.text('旧内容一'), findsOneWidget);
    expect(find.text('新内容二'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    expect(find.text('旧内容一'), findsOneWidget);
    expect(find.text('新内容二'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('旧内容一'));
    await tester.pumpAndSettle();
    expect(find.text('条目详情'), findsOneWidget);
    expect(find.text('回官网查看'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
