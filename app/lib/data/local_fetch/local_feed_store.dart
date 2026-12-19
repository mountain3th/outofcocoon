import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

class LocalFeedStatus {
  const LocalFeedStatus({
    required this.key,
    required this.name,
    required this.lastSuccessAt,
    required this.lastError,
    required this.itemCount,
  });

  final String key;
  final String name;
  final DateTime? lastSuccessAt;
  final String? lastError;
  final int itemCount;

  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    'lastSuccessAt': lastSuccessAt?.toUtc().toIso8601String(),
    'lastError': lastError,
    'itemCount': itemCount,
  };

  factory LocalFeedStatus.fromJson(Map<String, dynamic> json) {
    return LocalFeedStatus(
      key: json['key']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      lastSuccessAt: DateTime.tryParse(json['lastSuccessAt']?.toString() ?? '')
          ?.toLocal(),
      lastError: json['lastError']?.toString(),
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class LocalFeedError {
  const LocalFeedError({
    required this.key,
    required this.name,
    required this.message,
  });

  final String key;
  final String name;
  final String message;

  String get display => '$name：$message';
}

class LocalFeedSnapshot {
  const LocalFeedSnapshot({
    this.subscriptions = const [],
    this.items = const [],
    this.feeds = const [],
    this.lastSyncAt,
    this.platformSyncAt = const {},
    this.frontItemIds = const [],
  });

  final List<Subscription> subscriptions;
  final List<ReadHubItem> items;
  final List<LocalFeedStatus> feeds;
  final DateTime? lastSyncAt;
  final Map<SubscriptionPlatform, DateTime> platformSyncAt;

  /// Transient ids fetched in the current refresh, ordered so items from
  /// later-completed fetches appear first in the home list.
  final List<String> frontItemIds;

  List<LocalFeedError> get feedErrors {
    final disabledKeys = <String>{};
    for (final subscription in subscriptions) {
      if (subscription.enabled) continue;
      for (final source in subscription.sources) {
        disabledKeys.add(
          '${subscription.platform.value}:${subscription.identifier}:$source',
        );
      }
    }
    return [
      for (final feed in feeds)
        if (!disabledKeys.contains(feed.key) &&
            feed.lastError != null &&
            feed.lastError!.isNotEmpty)
          LocalFeedError(
            key: feed.key,
            name: feed.name,
            message: feed.lastError!,
          ),
    ];
  }

  List<String> get errors => [for (final error in feedErrors) error.display];

  LocalFeedSnapshot copyWith({
    List<Subscription>? subscriptions,
    List<ReadHubItem>? items,
    List<LocalFeedStatus>? feeds,
    DateTime? lastSyncAt,
    Map<SubscriptionPlatform, DateTime>? platformSyncAt,
    List<String>? frontItemIds,
  }) {
    return LocalFeedSnapshot(
      subscriptions: subscriptions ?? this.subscriptions,
      items: items ?? this.items,
      feeds: feeds ?? this.feeds,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      platformSyncAt: platformSyncAt ?? this.platformSyncAt,
      frontItemIds: frontItemIds ?? this.frontItemIds,
    );
  }
}

class LocalFeedStore {
  static const _subscriptionsKey = 'readhub.local.subscriptions.v1';
  static const _itemsKey = 'readhub.local.items.v1';
  static const _metaKey = 'readhub.local.meta.v1';

  static const _legacyDefaultIds = {
    'local-zhihu-xiao-peng-61-47',
    'local-zhihu-di-da-chui',
    'local-bilibili-293191032',
  };

  Future<LocalFeedSnapshot> load() async {
    final prefs = await SharedPreferences.getInstance();
    final parsedSubscriptions = _decodeList(prefs.getString(_subscriptionsKey))
        .map((raw) => Subscription.fromJson(_asMap(raw)))
        .where((subscription) => subscription.id.isNotEmpty)
        .toList(growable: false);
    final legacyRemoved = parsedSubscriptions
        .where((subscription) => _legacyDefaultIds.contains(subscription.id))
        .toList(growable: false);
    final legacyNames = legacyRemoved.map((e) => e.name).toSet();
    final filteredSubscriptions = parsedSubscriptions
        .where((subscription) => !_legacyDefaultIds.contains(subscription.id))
        .toList(growable: false);
    final seenSubscriptionKeys = <String>{};
    final subscriptions = <Subscription>[];
    for (final subscription in filteredSubscriptions) {
      final key = '${subscription.platform.value}:${subscription.identifier}';
      if (seenSubscriptionKeys.add(key)) subscriptions.add(subscription);
    }

    var items = _decodeList(prefs.getString(_itemsKey))
        .map((raw) => ReadHubItem.fromJson(_asMap(raw)))
        .where((item) => item.id.isNotEmpty || item.title.isNotEmpty)
        .where((item) => !legacyNames.contains(item.source))
        .toList(growable: false);
    if (legacyRemoved.isNotEmpty) {
      await prefs.setString(
        _subscriptionsKey,
        jsonEncode(subscriptions.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _itemsKey,
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    }

    final meta = _asMap(_decodeJson(prefs.getString(_metaKey)));
    final feeds = (meta['feeds'] is List ? meta['feeds'] as List : const [])
        .map((raw) => LocalFeedStatus.fromJson(_asMap(raw)))
        .where((feed) => feed.key.isNotEmpty)
        .toList(growable: false);
    final lastSyncAt = DateTime.tryParse(meta['lastSyncAt']?.toString() ?? '')
        ?.toLocal();
    final platformSyncAt = <SubscriptionPlatform, DateTime>{};
    final rawPlatformSync = meta['platformSyncAt'];
    if (rawPlatformSync is Map) {
      for (final entry in rawPlatformSync.entries) {
        final platform = SubscriptionPlatform.values
            .where((value) => value.value == entry.key.toString())
            .firstOrNull;
        final parsed = DateTime.tryParse(entry.value?.toString() ?? '')
            ?.toLocal();
        if (platform != null && parsed != null) {
          platformSyncAt[platform] = parsed;
        }
      }
    }

    return LocalFeedSnapshot(
      subscriptions: subscriptions,
      items: items,
      feeds: feeds,
      lastSyncAt: lastSyncAt,
      platformSyncAt: platformSyncAt,
    );
  }

  Future<void> save(LocalFeedSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _subscriptionsKey,
      jsonEncode(snapshot.subscriptions.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _itemsKey,
      jsonEncode(snapshot.items.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _metaKey,
      jsonEncode({
        'lastSyncAt': snapshot.lastSyncAt?.toUtc().toIso8601String(),
        'platformSyncAt': {
          for (final entry in snapshot.platformSyncAt.entries)
            entry.key.value: entry.value.toUtc().toIso8601String(),
        },
        'feeds': snapshot.feeds.map((e) => e.toJson()).toList(),
      }),
    );
  }

  static dynamic _decodeJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static List<dynamic> _decodeList(String? raw) {
    final decoded = _decodeJson(raw);
    return decoded is List ? decoded : const [];
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.cast<String, dynamic>();
    return const {};
  }
}
