import 'dart:math';

import '../data/models.dart';

/// Infers the source platform from an item.
SubscriptionPlatform platformForItem(ReadHubItem item) => item.resolvedPlatform;

SubscriptionPlatform platformForUrl(String url) => inferPlatformFromUrl(url);

int _byTimeDesc(ReadHubItem a, ReadHubItem b) {
  final at = a.displayTime;
  final bt = b.displayTime;
  if (at == null && bt == null) return 0;
  if (at == null) return 1;
  if (bt == null) return -1;
  return bt.compareTo(at);
}

/// Sorts items as fresh news: newest published time first.
List<ReadHubItem> sortByFreshness(Iterable<ReadHubItem> items) {
  return items.toList()..sort(_byTimeDesc);
}

/// Filters by topic channel, platform (null = mixed) and content type
/// (null = all), then sorts by publish time descending (fresh first).
List<ReadHubItem> applyFeedFilters(
  List<ReadHubItem> items, {
  String? channel,
  SubscriptionPlatform? platform,
  ItemType? type,
  List<String> priorityIds = const [],
}) {
  final filtered = items.where((item) {
    if (channel != null && item.channel != channel) return false;
    if (platform != null && platformForItem(item) != platform) return false;
    if (type != null && item.type != type) return false;
    return true;
  }).toList();
  if (priorityIds.isEmpty) {
    filtered.sort(_byTimeDesc);
    return filtered;
  }
  final rank = <String, int>{
    for (var index = 0; index < priorityIds.length; index++)
      priorityIds[index]: index,
  };
  final prioritized =
      filtered.where((item) => rank.containsKey(item.id)).toList()
        ..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
  final rest = filtered.where((item) => !rank.containsKey(item.id)).toList()
    ..sort(_byTimeDesc);
  return [...prioritized, ...rest];
}

/// Picks random items for the dedicated "random roam" page. Prefers unread
/// items older than [olderThanDays], then read old items, then recent unread,
/// then other recent items.
List<ReadHubItem> pickRoamItems(
  List<ReadHubItem> items, {
  int count = 5,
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
