import 'package:flutter_test/flutter_test.dart';
import 'package:out_of_cocoon/core/profile_url.dart';
import 'package:out_of_cocoon/data/models.dart';

void main() {
  test('detects Zhihu and Bilibili profile URLs', () {
    final zhihu = detectProfileUrl(
      'https://www.zhihu.com/people/xiao-peng-61-47/posts?utm_source=x',
    );
    expect(zhihu?.platform, SubscriptionPlatform.zhihu);
    expect(zhihu?.source, 'posts');

    final bilibili = detectProfileUrl(
      'https://space.bilibili.com/293191032/dynamic',
    );
    expect(bilibili?.platform, SubscriptionPlatform.bilibili);
    expect(bilibili?.source, isNull);

    expect(
      detectProfileUrl('https://www.bilibili.com/space/2/video')?.source,
      'video',
    );
    expect(detectProfileUrl('https://example.com/feed.xml'), isNull);
    expect(detectProfileUrl('just-an-id'), isNull);
  });
}
