import 'dart:math';

import '../data/models.dart';

/// Infers the source platform from an item.
SubscriptionPlatform platformForItem(ReadHubItem item) => item.resolvedPlatform;

SubscriptionPlatform platformForUrl(String url) => inferPlatformFromUrl(url);

String _sourceKey(ReadHubItem item) {
  if (item.source.trim().isNotEmpty) return item.source.trim();
  if (item.author.trim().isNotEmpty) return item.author.trim();
  return platformForItem(item).value;
}

/// Unread-first + time decay score:
/// - unread items always rank above read items (unread bonus 1.0)
/// - within the same read state, newer items rank higher (decay part <= 0.5)
double feedRankScore(
  ReadHubItem item, {
  Set<String> readIds = const {},
  DateTime? now,
}) {
  final reference = now ?? DateTime.now();
  final time = item.displayTime;
  final ageHours = time == null
      ? 24.0 * 365
      : max(0.0, reference.difference(time).inMinutes / 60.0);
  final decay = 1.0 / (1.0 + ageHours / 72.0);
  final unread = readIds.contains(item.id) ? 0.0 : 1.0;
  return unread + decay * 0.5;
}

int _byTimeDesc(ReadHubItem a, ReadHubItem b) {
  final at = a.displayTime;
  final bt = b.displayTime;
  if (at == null && bt == null) return 0;
  if (at == null) return 1;
  if (bt == null) return -1;
  return bt.compareTo(at);
}

int _byRankDesc(
  ReadHubItem a,
  ReadHubItem b,
  Set<String> readIds,
  DateTime now,
) {
  final as = feedRankScore(a, readIds: readIds, now: now);
  final bs = feedRankScore(b, readIds: readIds, now: now);
  final diff = bs.compareTo(as);
  if (diff != 0) return diff;
  final timeDiff = _byTimeDesc(a, b);
  if (timeDiff != 0) return timeDiff;
  return a.id.compareTo(b.id);
}

/// Sorts items by unread priority + time decay without filtering.
List<ReadHubItem> rankFeedItems(
  Iterable<ReadHubItem> items, {
  Set<String> readIds = const {},
  DateTime? now,
}) {
  final reference = now ?? DateTime.now();
  return items.toList()..sort(
    (a, b) => _byRankDesc(a, b, readIds, reference),
  );
}

/// Round-robin interleaves items by source (author/feed), preserving
/// unread-priority + time-decay order inside each source so one high-frequency
/// author cannot monopolize the feed.
List<ReadHubItem> mixItemsBySource(
  Iterable<ReadHubItem> items, {
  Set<String> readIds = const {},
  DateTime? now,
}) {
  final reference = now ?? DateTime.now();
  final groups = <String, List<ReadHubItem>>{};
  for (final item in items) {
    groups.putIfAbsent(_sourceKey(item), () => []).add(item);
  }
  final lists = groups.values.toList();
  for (final list in lists) {
    list.sort((a, b) => _byRankDesc(a, b, readIds, reference));
  }
  lists.sort((a, b) {
    if (a.isEmpty || b.isEmpty) return 0;
    return _byRankDesc(a.first, b.first, readIds, reference);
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

/// Filters by topic channel, platform (null = mixed) and content type
/// (null = all). In mixed mode the result is source-round-robin interleaved;
/// in single-platform mode it stays in unread/time-decay order.
List<ReadHubItem> applyFeedFilters(
  List<ReadHubItem> items, {
  String? channel,
  SubscriptionPlatform? platform,
  ItemType? type,
  Set<String> readIds = const {},
  DateTime? now,
}) {
  final reference = now ?? DateTime.now();
  final filtered = items.where((item) {
    if (channel != null && item.channel != channel) return false;
    if (platform != null && platformForItem(item) != platform) return false;
    if (type != null && item.type != type) return false;
    return true;
  }).toList();
  filtered.sort((a, b) => _byRankDesc(a, b, readIds, reference));
  if (platform == null) {
    return mixItemsBySource(filtered, readIds: readIds, now: reference);
  }
  return filtered;
}

/// Picks random items for "random roam": prefers unread items older than
/// [olderThanDays], then read old items, then recent unread, then other recent.
List<ReadHubItem> pickRoamItems(
  List<ReadHubItem> items, {
  int count = 3,
  int olderThanDays = 7,
  DateTime? now,
  Random? random,
  Set<String> readIds = const {},
}) {
  if (items.isEmpty || count <= 0) return const [];
  final reference = now ?? DateTime.now();
  final cutoff = reference.subtract(Duration(days: olderThanDays));
  final oldUnread = <ReadHubItem>[];
  final oldRead = <ReadHubItem>[];
  final recentUnread = <ReadHubItem>[];
  final recentRead = <ReadHubItem>[];
  for (final item in items) {
    final time = item.displayTime;
    final isOld = time != null && time.isBefore(cutoff);
    final isRead = readIds.contains(item.id);
    if (isOld && !isRead) {
      oldUnread.add(item);
    } else if (isOld) {
      oldRead.add(item);
    } else if (!isRead) {
      recentUnread.add(item);
    } else {
      recentRead.add(item);
    }
  }
  final rng = random ?? Random();
  oldUnread.shuffle(rng);
  oldRead.shuffle(rng);
  recentUnread.shuffle(rng);
  recentRead.shuffle(rng);
  final result = <ReadHubItem>[];
  final seen = <String>{};
  for (final item in [
    ...oldUnread,
    ...oldRead,
    ...recentUnread,
    ...recentRead,
  ]) {
    final key = item.id.isNotEmpty ? item.id : item.url;
    if (!seen.add(key)) continue;
    result.add(item);
    if (result.length >= count) break;
  }
  return result;
}
