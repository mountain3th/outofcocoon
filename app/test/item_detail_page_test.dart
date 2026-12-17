import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/core/theme.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/pages/item_detail_page.dart';

void main() {
  testWidgets('detail page shows full content and original link button', (
    tester,
  ) async {
    final longContent = List.generate(
      8,
      (index) => '这是第 ${index + 1} 段正文内容，用来验证详情页尽量展示完整内容。',
    ).join('\n\n');
    final item = ReadHubItem(
      id: 'detail-1',
      title: '一个很长的标题',
      url: 'https://www.zhihu.com/question/1/answer/2',
      type: ItemType.answer,
      author: '测试作者',
      source: '测试作者',
      excerpt: '只有摘要',
      content: longContent,
      publishedAt: DateTime(2026, 12, 16, 10),
      firstSeenAt: DateTime(2026, 12, 16, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: ItemDetailPage(item: item),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('条目详情'), findsOneWidget);
    expect(find.text('知乎'), findsOneWidget);
    expect(find.text('测试作者'), findsOneWidget);
    expect(find.text('一个很长的标题'), findsOneWidget);
    expect(find.text(longContent), findsOneWidget);
    expect(find.text('回官网查看'), findsOneWidget);
    expect(find.textContaining('只有摘要'), findsNothing);
  });

  testWidgets('detail page falls back to excerpt when content is absent', (
    tester,
  ) async {
    final item = ReadHubItem(
      id: 'detail-2',
      title: '无正文条目',
      url: 'https://t.bilibili.com/123',
      type: ItemType.dynamic,
      author: 'UP主',
      source: 'UP主',
      excerpt: '这里只有摘要内容',
      publishedAt: DateTime(2026, 12, 16, 10),
      firstSeenAt: DateTime(2026, 12, 16, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: ItemDetailPage(item: item),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('B站'), findsOneWidget);
    expect(find.text('这里只有摘要内容'), findsOneWidget);
    expect(find.text('回官网查看'), findsOneWidget);
  });

  testWidgets('detail page does not repeat a title that equals the body', (
    tester,
  ) async {
    const text = '这是一条没有单独标题的微博正文内容，详情页只应该显示一次。';
    final item = ReadHubItem(
      id: 'detail-3',
      title: text,
      url: 'https://m.weibo.cn/detail/1',
      type: ItemType.dynamic,
      author: '微博作者',
      source: '微博作者',
      excerpt: text,
      content: text,
      publishedAt: DateTime(2026, 12, 16, 10),
      firstSeenAt: DateTime(2026, 12, 16, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: ItemDetailPage(item: item),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    expect(find.text('回官网查看'), findsOneWidget);
  });

  testWidgets('detail page strips HTML junk and keeps inline images', (
    tester,
  ) async {
    final item = ReadHubItem(
      id: 'detail-html',
      title: 'HTML 条目',
      url: 'https://example.com/post/1',
      type: ItemType.article,
      author: '作者',
      source: '作者',
      excerpt: '摘要',
      content:
          '<div>第一段正文<script>alert("bad")</script></div>'
          '<p>第二段<br>换行</p>'
          '<img src="https://example.com/a.jpg">'
          '<style>.x{color:red}</style>',
      publishedAt: DateTime(2026, 12, 16, 10),
      firstSeenAt: DateTime(2026, 12, 16, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: ItemDetailPage(item: item),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('第一段正文'), findsOneWidget);
    expect(find.textContaining('第二段'), findsOneWidget);
    expect(find.textContaining('alert'), findsNothing);
    expect(find.textContaining('color:red'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('detail page adjusts font size and line height', (tester) async {
    final item = ReadHubItem(
      id: 'detail-reader',
      title: '阅读设置条目',
      url: 'https://example.com/post/2',
      type: ItemType.article,
      author: '作者',
      source: '作者',
      excerpt: '摘要',
      content: '正文内容',
      publishedAt: DateTime(2026, 12, 16, 10),
      firstSeenAt: DateTime(2026, 12, 16, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ReadHubTheme.light(),
        home: ItemDetailPage(item: item),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('阅读设置'));
    await tester.pumpAndSettle();
    expect(find.text('字号'), findsOneWidget);
    expect(find.text('行距'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    await tester.tap(find.byTooltip('增大字号'));
    await tester.pump();
    expect(find.text('16'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '宽松'));
    await tester.pump();
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '宽松'),
    );
    expect(chip.selected, isTrue);
  });
}
