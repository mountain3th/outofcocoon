import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/data/app_state.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/pages/subscriptions_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('editing channel can cancel without disposing a live controller', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    final added = await state.addLocalSubscription(
      platform: SubscriptionPlatform.zhihu,
      name: '测试作者',
      identifier: 'tester',
      source: 'activities',
      channel: '科技',
    );
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: SubscriptionsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('修改主题频道'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(
      state.local.subscriptions.firstWhere((s) => s.id == added.id).channel,
      '科技',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('修改主题频道'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '财经');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(
      state.local.subscriptions.firstWhere((s) => s.id == added.id).channel,
      '财经',
    );
    expect(tester.takeException(), isNull);
  });
}
