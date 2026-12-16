import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/core/theme.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/widgets/item_tile.dart';

void main() {
  testWidgets('item tile renders the minimal metadata, title and excerpt', (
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
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: Scaffold(body: ItemTile(item: item)),
      ),
    );

    expect(find.text('回答'), findsNothing);
    expect(find.text('未分类'), findsNothing);
    expect(find.text('知乎'), findsOneWidget);
    expect(find.text('我在阳台晒腊肉'), findsOneWidget);
    expect(find.text('如何看待 2026 年 12 月 14 日 A 股行情？'), findsOneWidget);
    expect(find.textContaining('周四大跳水'), findsOneWidget);
  });
}
