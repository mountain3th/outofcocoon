import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/app.dart';
import 'package:out_of_cocoon/data/app_state.dart';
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

    expect(find.text('还没有本地内容'), findsOneWidget);
    expect(find.text('管理订阅'), findsOneWidget);
    expect(find.text('抓取凭证设置'), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    expect(find.text('服务地址'), findsOneWidget);
    expect(find.text('API Token'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });
}
