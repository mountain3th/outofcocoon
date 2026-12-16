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

class LocalFeedSnapshot {
  const LocalFeedSnapshot({
    this.subscriptions = const [],
    this.items = const [],
    this.feeds = const [],
    this.lastSyncAt,
  });

  final List<Subscription> subscriptions;
  final List<ReadHubItem> items;
  final List<LocalFeedStatus> feeds;
  final DateTime? lastSyncAt;

  List<String> get errors => [
    for (final feed in feeds)
      if (feed.lastError != null && feed.lastError!.isNotEmpty)
        '${feed.name}：${feed.lastError}',
  ];

  LocalFeedSnapshot copyWith({
    List<Subscription>? subscriptions,
    List<ReadHubItem>? items,
    List<LocalFeedStatus>? feeds,
    DateTime? lastSyncAt,
  }) {
    return LocalFeedSnapshot(
      subscriptions: subscriptions ?? this.subscriptions,
      items: items ?? this.items,
      feeds: feeds ?? this.feeds,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    );
  }
}

class LocalFeedStore {
  static const _subscriptionsKey = 'readhub.local.subscriptions.v1';
  static const _itemsKey = 'readhub.local.items.v1';
  static const _metaKey = 'readhub.local.meta.v1';

  static List<Subscription> defaultSubscriptions() => const [
    Subscription(
      id: 'local-zhihu-xiao-peng-61-47',
      platform: SubscriptionPlatform.zhihu,
      name: '派大星皮皮',
      identifier: 'xiao-peng-61-47',
      sources: ['activities'],
      includeTypes: [ItemType.answer, ItemType.article, ItemType.pin],
      enabled: true,
    ),
    Subscription(
      id: 'local-zhihu-di-da-chui',
      platform: SubscriptionPlatform.zhihu,
      name: '我在阳台晒腊肉',
      identifier: 'di-da-chui',
      sources: ['activities'],
      includeTypes: [ItemType.answer, ItemType.article, ItemType.pin],
      enabled: true,
    ),
    Subscription(
      id: 'local-bilibili-293191032',
      platform: SubscriptionPlatform.bilibili,
      name: '呼吸菌QAQ',
      identifier: '293191032',
      sources: ['dynamic'],
      includeTypes: [ItemType.video, ItemType.dynamic, ItemType.article],
      enabled: true,
    ),
  ];

  Future<LocalFeedSnapshot> load() async {
    final prefs = await SharedPreferences.getInstance();
    List<Subscription> subscriptions;
    final subsRaw = prefs.getString(_subscriptionsKey);
    if (subsRaw == null) {
      subscriptions = defaultSubscriptions();
      await prefs.setString(
        _subscriptionsKey,
        jsonEncode(subscriptions.map((e) => e.toJson()).toList()),
      );
    } else {
      subscriptions = _decodeList(subsRaw)
          .map((raw) => Subscription.fromJson(_asMap(raw)))
          .where((subscription) => subscription.id.isNotEmpty)
          .toList(growable: false);
    }

    final items = _decodeList(prefs.getString(_itemsKey))
        .map((raw) => ReadHubItem.fromJson(_asMap(raw)))
        .where((item) => item.id.isNotEmpty || item.title.isNotEmpty)
        .toList(growable: false);

    final meta = _asMap(_decodeJson(prefs.getString(_metaKey)));
    final feeds = (meta['feeds'] is List ? meta['feeds'] as List : const [])
        .map((raw) => LocalFeedStatus.fromJson(_asMap(raw)))
        .where((feed) => feed.key.isNotEmpty)
        .toList(growable: false);
    final lastSyncAt = DateTime.tryParse(meta['lastSyncAt']?.toString() ?? '')
        ?.toLocal();

    return LocalFeedSnapshot(
      subscriptions: subscriptions,
      items: items,
      feeds: feeds,
      lastSyncAt: lastSyncAt,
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
