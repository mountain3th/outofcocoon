import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readhub/core/theme.dart';
import 'package:readhub/data/models.dart';
import 'package:readhub/widgets/item_card.dart';

void main() {
  testWidgets('item card renders type, title, excerpt and status', (
    tester,
  ) async {
    const item = ReadHubItem(
      id: '1',
      title: '如何看待 2026 年 12 月 14 日 A 股行情？',
      url: 'https://www.zhihu.com/question/1/answer/2',
      type: ItemType.answer,
      author: '我在阳台晒腊肉',
      source: '我在阳台晒腊肉',
      excerpt: '在周四大跳水后，周五不出意外地回调。',
      publishedAt: null,
      firstSeenAt: null,
      sentAt: null,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(child: ReadHubItemCard(item: item)),
        ),
      ),
    );

    expect(find.text('回答'), findsOneWidget);
    expect(find.text('如何看待 2026 年 12 月 14 日 A 股行情？'), findsOneWidget);
    expect(find.text('待推送'), findsOneWidget);
    expect(find.textContaining('周四大跳水'), findsOneWidget);
  });
}
