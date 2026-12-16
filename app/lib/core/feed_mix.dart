import 'dart:math';

import '../data/models.dart';

/// Infers the source platform from an item URL.
SubscriptionPlatform platformForItem(ReadHubItem item) {
  return platformForUrl(item.url);
}

SubscriptionPlatform platformForUrl(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host.toLowerCase() ?? '';
  if (host == 'zhihu.com' || host.endsWith('.zhihu.com')) {
    return SubscriptionPlatform.zhihu;
  }
  if (host == 'bilibili.com' ||
      host.endsWith('.bilibili.com') ||
      host == 'b23.tv') {
    return SubscriptionPlatform.bilibili;
  }
  return SubscriptionPlatform.rss;
}

String _sourceKey(ReadHubItem item) {
  if (item.source.trim().isNotEmpty) return item.source.trim();
  if (item.author.trim().isNotEmpty) return item.author.trim();
  return platformForItem(item).value;
}

int _byTimeDesc(ReadHubItem a, ReadHubItem b) {
  final at = a.displayTime;
  final bt = b.displayTime;
  if (at == null && bt == null) return 0;
  if (at == null) return 1;
  if (bt == null) return -1;
  return bt.compareTo(at);
}

/// Round-robin interleaves items by source (author/feed), preserving recency
/// inside each source so one high-frequency author cannot monopolize the feed.
List<ReadHubItem> mixItemsBySource(Iterable<ReadHubItem> items) {
  final groups = <String, List<ReadHubItem>>{};
  for (final item in items) {
    groups.putIfAbsent(_sourceKey(item), () => []).add(item);
  }
  final lists = groups.values.toList();
  for (final list in lists) {
    list.sort(_byTimeDesc);
  }
  lists.sort((a, b) {
    final first = a.isNotEmpty ? a.first.displayTime : null;
    final second = b.isNotEmpty ? b.first.displayTime : null;
    if (first == null && second == null) return 0;
    if (first == null) return 1;
    if (second == null) return -1;
    return second.compareTo(first);
  });
  final result = <ReadHubItem>[];
  var index = 0;
  var added = true;
  while (added) {
    added = false;
    for (final list in lists) {
      if (index < list.length) {
        result.add(list[index]);
        added = true;
      }
    }
    index++;
  }
  return result;
}

/// Filters by platform (null = mixed) and content type (null = all). In mixed
/// mode the result is source-round-robin interleaved; in single-platform mode
/// it stays strictly chronological.
List<ReadHubItem> applyFeedFilters(
  List<ReadHubItem> items, {
  SubscriptionPlatform? platform,
  ItemType? type,
}) {
  final filtered = items.where((item) {
    if (platform != null && platformForItem(item) != platform) return false;
    if (type != null && item.type != type) return false;
    return true;
  }).toList();
  filtered.sort(_byTimeDesc);
  if (platform == null) return mixItemsBySource(filtered);
  return filtered;
}

/// Picks random items for "random roam": prefer older than [olderThanDays]
/// first, then fill from the rest. Deterministic when [random] is seeded.
List<ReadHubItem> pickRoamItems(
  List<ReadHubItem> items, {
  int count = 3,
  int olderThanDays = 7,
  DateTime? now,
  Random? random,
}) {
  if (items.isEmpty || count <= 0) return const [];
  final reference = now ?? DateTime.now();
  final cutoff = reference.subtract(Duration(days: olderThanDays));
  final old = <ReadHubItem>[];
  final recent = <ReadHubItem>[];
  for (final item in items) {
    final time = item.displayTime;
    if (time != null && time.isBefore(cutoff)) {
      old.add(item);
    } else {
      recent.add(item);
    }
  }
  final rng = random ?? Random();
  old.shuffle(rng);
  recent.shuffle(rng);
  final result = <ReadHubItem>[];
  final seen = <String>{};
  for (final item in [...old, ...recent]) {
    final key = item.id.isNotEmpty ? item.id : item.url;
    if (!seen.add(key)) continue;
    result.add(item);
    if (result.length >= count) break;
  }
  return result;
}
