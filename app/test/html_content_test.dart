import 'package:flutter_test/flutter_test.dart';
import 'package:out_of_cocoon/core/html_content.dart';

void main() {
  test('parses HTML into clean text blocks and keeps images in order', () {
    final parsed = parseHtmlContent(
      '<div>第一段 &amp; 内容<script>alert(1)</script></div>'
      '<p>第二段<br>换行</p>'
      '<img data-src="//cdn.example.com/a.jpg" src="data:image/gif;base64,xx">'
      '<p>第三段</p><!-- 隐藏注释 -->',
      baseUrl: 'https://example.com/post/1',
    );
    expect(parsed.blocks.map((b) => b.isImage).toList(), [false, true, false]);
    expect(parsed.blocks[0].text, contains('第一段 & 内容'));
    expect(parsed.blocks[0].text, isNot(contains('alert')));
    expect(parsed.blocks[0].text, contains('第二段\n换行'));
    expect(parsed.blocks[1].imageUrl, 'https://cdn.example.com/a.jpg');
    expect(parsed.blocks[2].text, '第三段');
    expect(parsed.plainText, isNot(contains('<p>')));
  });

  test('resolves relative image URLs and preserves plain text', () {
    final parsed = parseHtmlContent(
      '<p>正文</p><img src="/images/a.png">',
      baseUrl: 'https://example.com/blog/post',
    );
    expect(parsed.images, ['https://example.com/images/a.png']);
    final plain = parseHtmlContent('第一段\n\n第二段');
    expect(plain.blocks, hasLength(1));
    expect(plain.blocks.single.text, '第一段\n\n第二段');
  });
}
