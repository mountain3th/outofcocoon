const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

String greeting(DateTime time) {
  final hour = time.hour;
  if (hour < 5) return '夜深了';
  if (hour < 11) return '早上好';
  if (hour < 14) return '中午好';
  if (hour < 18) return '下午好';
  return '晚上好';
}

String chineseDate(DateTime time) => '${time.month}月${time.day}日';

String weekdayLabel(DateTime time) => '周${_weekdays[time.weekday - 1]}';

String dateTimeLabel(DateTime time) {
  final minute = time.minute.toString().padLeft(2, '0');
  return '${time.month}月${time.day}日 ${time.hour}:$minute';
}

String relativeTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '时间未知';
  final reference = now ?? DateTime.now();
  final diff = reference.difference(time);
  if (diff.isNegative || diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays == 1) return '昨天';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  if (time.year == reference.year) return '${time.month}月${time.day}日';
  return '${time.year}年${time.month}月${time.day}日';
}

String shortRelativeTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '未知';
  final reference = now ?? DateTime.now();
  final diff = reference.difference(time);
  if (diff.isNegative || diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  return '${diff.inDays}d';
}
