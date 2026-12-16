import 'package:material_ui/material_ui.dart';

import '../core/profile_url.dart';
import 'api_client.dart';
import 'content_state_store.dart';
import 'local_fetch/local_feed_service.dart';
import 'local_fetch/local_subscription_name.dart';
import 'local_fetch/local_feed_store.dart';
import 'models.dart';
import 'settings.dart';

class AppState extends ChangeNotifier {
  AppState({
    SettingsStore? store,
    LocalFeedStore? localStore,
    LocalFeedService? localService,
    LocalSubscriptionNameResolver? nameResolver,
    ContentStateStore? contentStore,
  }) : _store = store ?? SettingsStore(),
       _localStore = localStore ?? LocalFeedStore(),
       _localService = localService ?? LocalFeedService(),
       _nameResolver = nameResolver ?? LocalSubscriptionNameResolver(),
       _contentStore = contentStore ?? ContentStateStore();

  final SettingsStore _store;
  final LocalFeedStore _localStore;
  final LocalFeedService _localService;
  final LocalSubscriptionNameResolver _nameResolver;
  final ContentStateStore _contentStore;
  Set<String> _readIds = <String>{};
  Set<String> _dismissedIds = <String>{};
  Set<String> _blockedSources = <String>{};
  ReadHubSettings _settings = ReadHubSettings.defaults();
  LocalFeedSnapshot _local = const LocalFeedSnapshot();
  bool _localRefreshing = false;
  String? _localError;
  int _revision = 0;
  bool _loaded = false;

  ReadHubSettings get settings => _settings;
  LocalFeedSnapshot get local => _local;
  bool get localRefreshing => _localRefreshing;
  String? get localError => _localError;
  Set<String> get readIds => Set.unmodifiable(_readIds);
  Set<String> get blockedSources => Set.unmodifiable(_blockedSources);
  int get dismissedCount => _dismissedIds.length;
  int get revision => _revision;
  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      _settings = await _store.load();
    } catch (_) {
      _settings = ReadHubSettings.defaults();
    }
    try {
      _local = await _localStore.load();
    } catch (_) {
      _local = const LocalFeedSnapshot();
    }
    try {
      final content = await _contentStore.load();
      _readIds = content.readIds.toSet();
      _dismissedIds = content.dismissedIds.toSet();
      _blockedSources = content.blockedSources.toSet();
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  bool isRead(String id) => _readIds.contains(id);

  bool isVisible(ReadHubItem item) {
    if (_dismissedIds.contains(item.id)) return false;
    final source = item.source.trim();
    if (source.isNotEmpty && _blockedSources.contains(source)) return false;
    return true;
  }

  List<ReadHubItem> visibleItems(Iterable<ReadHubItem> items) {
    return items.where(isVisible).toList(growable: false);
  }

  Future<void> _saveContentState() {
    return _contentStore.save(
      ContentState(
        readIds: _readIds,
        dismissedIds: _dismissedIds,
        blockedSources: _blockedSources,
      ),
    );
  }

  Future<void> markItemRead(String id) async {
    if (id.isEmpty || !_readIds.add(id)) return;
    await _saveContentState();
    notifyListeners();
  }

  Future<void> dismissItem(String id) async {
    if (id.isEmpty || !_dismissedIds.add(id)) return;
    await _saveContentState();
    notifyListeners();
  }

  Future<void> blockSource(String source) async {
    final trimmed = source.trim();
    if (trimmed.isEmpty || !_blockedSources.add(trimmed)) return;
    await _saveContentState();
    notifyListeners();
  }

  Future<void> unblockSource(String source) async {
    if (!_blockedSources.remove(source)) return;
    await _saveContentState();
    notifyListeners();
  }

  Future<void> restoreDismissed() async {
    if (_dismissedIds.isEmpty) return;
    _dismissedIds = <String>{};
    await _saveContentState();
    notifyListeners();
  }

  Future<void> clearReadHistory() async {
    if (_readIds.isEmpty) return;
    _readIds = <String>{};
    await _saveContentState();
    notifyListeners();
  }

  ReadHubApi createApi() {
    return ReadHubApi(baseUrl: _settings.baseUrl, token: _settings.token);
  }

  Future<void> saveSettings(ReadHubSettings next) async {
    _settings = next.copyWith(
      baseUrl: next.baseUrl.trim(),
      token: next.token.trim(),
    );
    _revision += 1;
    notifyListeners();
    await _store.save(_settings);
  }

  Future<void> setThemeMode(AppThemeMode mode) {
    return saveSettings(_settings.copyWith(themeMode: mode));
  }

  void subscriptionsChanged() {
    _revision += 1;
    notifyListeners();
  }

  Future<String?> resolveSubscriptionName(
    SubscriptionPlatform platform,
    String identifier,
  ) {
    return _nameResolver.resolve(platform, identifier);
  }

  Future<void> refreshLocal() async {
    if (_localRefreshing) return;
    _localRefreshing = true;
    _localError = null;
    notifyListeners();
    try {
      final next = await _localService.refresh(current: _local);
      _local = next;
      await _localStore.save(next);
      _revision += 1;
    } catch (error) {
      var message = error.toString();
      for (final prefix in const [
        'Bad state: ',
        'Exception: ',
        'StateError: ',
        'Invalid argument(s): ',
      ]) {
        if (message.startsWith(prefix)) {
          message = message.substring(prefix.length);
        }
      }
      _localError = message;
    } finally {
      _localRefreshing = false;
      notifyListeners();
    }
  }

  Future<List<ReadHubItem>> searchLocal(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _local.items
        .where((item) {
          return item.title.toLowerCase().contains(q) ||
              (item.excerpt ?? '').toLowerCase().contains(q) ||
              item.author.toLowerCase().contains(q) ||
              item.source.toLowerCase().contains(q);
        })
        .toList(growable: false);
  }

  Future<Subscription> addLocalSubscription({
    required SubscriptionPlatform platform,
    required String name,
    required String identifier,
    required String source,
    String channel = '未分类',
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('显示名称不能为空。');
    final trimmedChannel = channel.trim();
    final resolved = resolveLocalIdentifier(platform, identifier);
    final subscription = Subscription(
      id: 'local-${platform.value}-${DateTime.now().microsecondsSinceEpoch}',
      platform: platform,
      name: trimmedName,
      identifier: resolved,
      channel: trimmedChannel.isEmpty ? '未分类' : trimmedChannel,
      sources: [source],
      includeTypes: defaultIncludeTypesFor(platform),
      enabled: true,
    );
    _local = _local.copyWith(
      subscriptions: [..._local.subscriptions, subscription],
    );
    await _localStore.save(_local);
    _revision += 1;
    notifyListeners();
    return subscription;
  }

  Future<void> setLocalSubscriptionChannel(String id, String channel) async {
    final trimmed = channel.trim();
    final nextChannel = trimmed.isEmpty ? '未分类' : trimmed;
    Subscription? target;
    for (final subscription in _local.subscriptions) {
      if (subscription.id == id) {
        target = subscription;
        break;
      }
    }
    if (target == null) return;
    _local = _local.copyWith(
      subscriptions: [
        for (final subscription in _local.subscriptions)
          if (subscription.id == id)
            subscription.copyWith(channel: nextChannel)
          else
            subscription,
      ],
      items: [
        for (final item in _local.items)
          if (item.source == target.name &&
              item.resolvedPlatform == target.platform)
            item.copyWith(channel: nextChannel)
          else
            item,
      ],
    );
    await _localStore.save(_local);
    _revision += 1;
    notifyListeners();
  }

  Future<void> setLocalSubscriptionEnabled(String id, bool enabled) async {
    _local = _local.copyWith(
      subscriptions: [
        for (final subscription in _local.subscriptions)
          if (subscription.id == id)
            subscription.copyWith(enabled: enabled)
          else
            subscription,
      ],
    );
    await _localStore.save(_local);
    _revision += 1;
    notifyListeners();
  }

  Future<void> deleteLocalSubscription(String id) async {
    Subscription? removed;
    final remaining = <Subscription>[];
    for (final subscription in _local.subscriptions) {
      if (subscription.id == id) {
        removed = subscription;
      } else {
        remaining.add(subscription);
      }
    }
    if (removed == null) return;
    final sourceName = removed.name;
    _local = _local.copyWith(
      subscriptions: remaining,
      items: _local.items
          .where((item) => item.source != sourceName)
          .toList(growable: false),
      feeds: _local.feeds
          .where(
            (feed) => !feed.key.startsWith(
              '${removed!.platform.value}:${removed.identifier}:',
            ),
          )
          .toList(growable: false),
    );
    await _localStore.save(_local);
    _revision += 1;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }
}
