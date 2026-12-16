import 'package:flutter_test/flutter_test.dart';
import 'package:out_of_cocoon/core/format.dart';

void main() {
  final now = DateTime(2026, 12, 13, 20, 30);

  test('formats relative Chinese times', () {
    expect(
      relativeTime(now.subtract(const Duration(seconds: 20)), now: now),
      '刚刚',
    );
    expect(
      relativeTime(now.subtract(const Duration(minutes: 9)), now: now),
      '9 分钟前',
    );
    expect(
      relativeTime(now.subtract(const Duration(hours: 3)), now: now),
      '3 小时前',
    );
    expect(
      relativeTime(now.subtract(const Duration(hours: 30)), now: now),
      '昨天',
    );
    expect(relativeTime(DateTime(2026, 12, 1), now: now), '12月1日');
  });

  test('formats date and greeting labels', () {
    expect(chineseDate(now), '12月13日');
    expect(weekdayLabel(now), '周日');
    expect(greeting(DateTime(2026, 12, 13, 8)), '早上好');
    expect(greeting(DateTime(2026, 12, 13, 20)), '晚上好');
  });
}
