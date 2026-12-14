import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readhub/app.dart';
import 'package:readhub/data/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('starts with the minimal connect view and opens settings', (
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

    expect(find.text('连接你的阅读流'), findsOneWidget);
    expect(find.text('设置连接'), findsOneWidget);

    await tester.tap(find.text('设置连接'));
    await tester.pumpAndSettle();

    expect(find.text('服务地址'), findsOneWidget);
    expect(find.text('API Token'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });
}
