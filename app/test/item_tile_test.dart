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

  testWidgets('item tile hides an excerpt that just repeats the title', (
    tester,
  ) async {
    const title = '这是一条很长的微博内容标题，用来测试重复摘要不会显示两遍。';
    const excerpt = '这是一条很长的微博内容标题，用来测试重复摘要不会显示两遍。后面还有更多内容。';
    final item = ReadHubItem(
      id: 'dup',
      title: title,
      url: 'https://m.weibo.cn/detail/2',
      type: ItemType.dynamic,
      author: '微博作者',
      source: '微博作者',
      excerpt: excerpt,
      content: excerpt,
      publishedAt: DateTime(2026, 12, 16, 10),
      firstSeenAt: DateTime(2026, 12, 16, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: Scaffold(body: ItemTile(item: item)),
      ),
    );
    expect(find.text(title), findsOneWidget);
    expect(find.textContaining('后面还有更多内容'), findsNothing);
  });
}
