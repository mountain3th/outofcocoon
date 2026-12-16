import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/data/app_state.dart';
import 'package:out_of_cocoon/data/local_fetch/local_subscription_name.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/pages/subscriptions_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNameResolver extends LocalSubscriptionNameResolver {
  _FakeNameResolver() : super(cookieReader: (_) async => null);

  final calls = <String>[];

  @override
  Future<String?> resolve(
    SubscriptionPlatform platform,
    String rawIdentifier,
  ) async {
    calls.add('${platform.value}:$rawIdentifier');
    return '正确的B站名称';
  }
}

void main() {
  testWidgets('bilibili name lookup waits for complete input/submission', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final resolver = _FakeNameResolver();
    final state = AppState(nameResolver: resolver);
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: AddSubscriptionPage()),
      ),
    );
    await tester.pumpAndSettle();

    final identifierField = find.byType(TextField).at(1);
    await tester.enterText(identifierField, 'https://space.bilibili.com/2931');
    await tester.pump(const Duration(milliseconds: 800));
    expect(resolver.calls, isEmpty);

    await tester.enterText(
      identifierField,
      'https://space.bilibili.com/293191032',
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(resolver.calls, isEmpty);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(resolver.calls, ['bilibili:https://space.bilibili.com/293191032']);
    expect(find.text('正确的B站名称'), findsOneWidget);
  });
}
