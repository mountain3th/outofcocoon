import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/profile_url.dart';
import '../core/weibo_search.dart';
import 'content_state_store.dart';
import 'error_mute_store.dart';
import 'local_fetch/local_feed_service.dart';
import 'local_fetch/local_subscription_name.dart';
import 'local_fetch/local_feed_store.dart';
import 'onboarding_store.dart';
import 'models.dart';
import 'settings.dart';

class AppState extends ChangeNotifier {
  AppState({
    SettingsStore? store,
    LocalFeedStore? localStore,
    LocalFeedService? localService,
    LocalSubscriptionNameResolver? nameResolver,
    ContentStateStore? contentStore,
    OnboardingStore? onboardingStore,
    ErrorMuteStore? errorMuteStore,
    DateTime Function()? clock,
    Timer Function(Duration duration, void Function() callback)? timerFactory,
    this.onAutoRefreshIntervalChanged,
  }) : _store = store ?? SettingsStore(),
       _localStore = localStore ?? LocalFeedStore(),
       _localService = localService ?? LocalFeedService(),
       _nameResolver = nameResolver ?? LocalSubscriptionNameResolver(),
       _contentStore = contentStore ?? ContentStateStore(),
       _onboardingStore = onboardingStore ?? OnboardingStore(),
       _errorMuteStore = errorMuteStore ?? ErrorMuteStore(),
       _clock = clock ?? DateTime.now,
       _timerFactory =
           timerFactory ?? ((duration, callback) => Timer(duration, callback));

  final SettingsStore _store;
  final LocalFeedStore _localStore;
  final LocalFeedService _localService;
  final LocalSubscriptionNameResolver _nameResolver;
  final ContentStateStore _contentStore;
  final OnboardingStore _onboardingStore;
  final ErrorMuteStore _errorMuteStore;
  final DateTime Function() _clock;
  final Timer Function(Duration duration, void Function() callback)
  _timerFactory;
  final Future<void> Function(AutoRefreshInterval interval)?
  onAutoRefreshIntervalChanged;
  Set<String> _readIds = <String>{};
  Set<String> _mutedErrorKeys = <String>{};
  Set<String> _dismissedIds = <String>{};
  Set<String> _blockedSources = <String>{};
  ReadHubSettings _settings = ReadHubSettings.defaults();
  LocalFeedSnapshot _local = const LocalFeedSnapshot();
  bool _localRefreshing = false;
  Future<void>? _localRefreshFuture;
  final Map<SubscriptionPlatform, DateTime> _lastRefreshAttemptAt = {};
  Timer? _autoRefreshTimer;
  bool _autoRefreshRunning = false;
  String? _localError;
  int _revision = 0;
  bool _loaded = false;
  bool _onboardingCompleted = false;

  ReadHubSettings get settings => _settings;
  LocalFeedSnapshot get local => _local;
  bool get localRefreshing => _localRefreshing;
  String? get localError => _localError;
  Set<String> get readIds => Set.unmodifiable(_readIds);
  Set<String> get blockedSources => Set.unmodifiable(_blockedSources);
  Set<String> get mutedErrorKeys => Set.unmodifiable(_mutedErrorKeys);
  int get dismissedCount => _dismissedIds.length;
  int get revision => _revision;
  bool get loaded => _loaded;
  bool get shouldShowOnboarding =>
      !_onboardingCompleted &&
      _local.subscriptions.isEmpty &&
      _local.items.isEmpty &&
      _local.lastSyncAt == null;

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
    try {
      _mutedErrorKeys = await _errorMuteStore.load();
    } catch (_) {}
    try {
      _onboardingCompleted = await _onboardingStore.loadCompleted();
      if (!_onboardingCompleted &&
          (_local.subscriptions.isNotEmpty ||
              _local.items.isNotEmpty ||
              _local.lastSyncAt != null)) {
        // Existing users upgrading should not see first-run onboarding.
        _onboardingCompleted = true;
        await _onboardingStore.saveCompleted();
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    if (_onboardingCompleted) return;
    _onboardingCompleted = true;
    notifyListeners();
    try {
      await _onboardingStore.saveCompleted();
    } catch (_) {}
  }

  bool platformRefreshedWithin(
    SubscriptionPlatform platform,
    Duration duration, {
    DateTime? now,
  }) {
    final last = _local.platformSyncAt[platform];
    if (last == null) return false;
    final current = now ?? _clock();
    return current.difference(last) < duration;
  }

  Set<SubscriptionPlatform> platformsNeedingAutoRefresh({
    Duration? within,
    DateTime? now,
  }) {
    final configured = _settings.autoRefreshInterval.duration;
    if (configured == null) return <SubscriptionPlatform>{};
    final interval = within ?? configured;
    final enabledPlatforms = {
      for (final subscription in _local.subscriptions)
        if (subscription.enabled) subscription.platform,
    };
    return {
      for (final platform in enabledPlatforms)
        if (!platformRefreshedWithin(platform, interval, now: now)) platform,
    };
  }

  /// Time until the next automatic refresh should run, or null when auto
  /// refresh is disabled or there are no enabled subscriptions.
  Duration? nextAutoRefreshDelay({DateTime? now}) {
    final interval = _settings.autoRefreshInterval.duration;
    if (interval == null) return null;
    final current = now ?? _clock();
    final enabledPlatforms = {
      for (final subscription in _local.subscriptions)
        if (subscription.enabled) subscription.platform,
    };
    if (enabledPlatforms.isEmpty) return null;
    DateTime? earliest;
    for (final platform in enabledPlatforms) {
      final lastSync = _local.platformSyncAt[platform];
      final lastAttempt = _lastRefreshAttemptAt[platform];
      DateTime due;
      if (lastSync == null && lastAttempt == null) {
        due = current;
      } else {
        var base = lastSync;
        if (lastAttempt != null &&
            (base == null || lastAttempt.isAfter(base))) {
          base = lastAttempt;
        }
        due = base!.add(interval);
      }
      if (earliest == null || due.isBefore(earliest)) {
        earliest = due;
      }
    }
    if (earliest == null || !earliest.isAfter(current)) {
      return Duration.zero;
    }
    return earliest.difference(current);
  }

  /// Starts the in-app automatic refresh loop. Called once after startup.
  void startAutoRefresh() {
    _autoRefreshRunning = true;
    _scheduleAutoRefresh();
  }

  void stopAutoRefresh() {
    _autoRefreshRunning = false;
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
  }

  /// Reloads data written by background tasks and re-checks the schedule when
  /// the app returns to the foreground.
  Future<void> onAppResumed() async {
    if (!_autoRefreshRunning) return;
    if (!_localRefreshing) {
      try {
        final stored = await _localStore.load();
        if (!_localRefreshing) {
          _local = stored;
          _revision += 1;
          notifyListeners();
        }
      } catch (_) {}
    }
    _scheduleAutoRefresh();
  }

  void _scheduleAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    if (!_autoRefreshRunning) return;
    final delay = nextAutoRefreshDelay();
    if (delay == null) return;
    _autoRefreshTimer = _timerFactory(delay, () {
      _autoRefreshTimer = null;
      unawaited(_runAutoRefresh());
    });
  }

  Future<void> _runAutoRefresh() async {
    if (!_autoRefreshRunning) return;
    final neededPlatforms = platformsNeedingAutoRefresh();
    if (neededPlatforms.isEmpty) {
      _scheduleAutoRefresh();
      return;
    }
    await refreshLocal(platforms: neededPlatforms);
  }

  bool isErrorMuted(String key) => _mutedErrorKeys.contains(key);

  Future<void> muteError(String key) async {
    if (key.isEmpty || !_mutedErrorKeys.add(key)) return;
    notifyListeners();
    try {
      await _errorMuteStore.save(_mutedErrorKeys);
    } catch (_) {}
  }

  Future<void> clearMutedErrors() async {
    if (_mutedErrorKeys.isEmpty) return;
    _mutedErrorKeys = <String>{};
    notifyListeners();
    try {
      await _errorMuteStore.save(_mutedErrorKeys);
    } catch (_) {}
  }

  bool isRead(String id) => _readIds.contains(id);

  bool _isFromDisabledSubscription(ReadHubItem item) {
    final source = item.source.trim();
    if (source.isEmpty) return false;
    final platform = item.resolvedPlatform;
    for (final subscription in _local.subscriptions) {
      if (subscription.enabled) continue;
      if (subscription.platform == platform &&
          subscription.name.trim() == source) {
        return true;
      }
    }
    return false;
  }

  bool isVisible(ReadHubItem item) {
    if (_dismissedIds.contains(item.id)) return false;
    final source = item.source.trim();
    if (source.isNotEmpty && _blockedSources.contains(source)) return false;
    if (_isFromDisabledSubscription(item)) return false;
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

  Future<void> saveSettings(ReadHubSettings next) async {
    final intervalChanged =
        next.autoRefreshInterval != _settings.autoRefreshInterval;
    _settings = next;
    _revision += 1;
    notifyListeners();
    _scheduleAutoRefresh();
    if (intervalChanged) {
      final callback = onAutoRefreshIntervalChanged;
      if (callback != null) unawaited(callback(next.autoRefreshInterval));
    }
    await _store.save(_settings);
  }

  Future<void> setThemeMode(AppThemeMode mode) {
    return saveSettings(_settings.copyWith(themeMode: mode));
  }

  Future<void> setAutoRefreshInterval(AutoRefreshInterval interval) {
    return saveSettings(_settings.copyWith(autoRefreshInterval: interval));
  }

  void subscriptionsChanged() {
    _revision += 1;
    notifyListeners();
    _scheduleAutoRefresh();
  }

  Future<String?> resolveSubscriptionName(
    SubscriptionPlatform platform,
    String identifier,
  ) {
    return _nameResolver.resolve(platform, identifier);
  }

  Future<WeiboUserMatch?> resolveWeiboUsername(String query) {
    return _nameResolver.resolveWeiboUsername(query);
  }

  Future<void> refreshLocal({
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
  }) {
    final ongoing = _localRefreshFuture;
    if (ongoing != null) return ongoing;
    late final Future<void> future;
    future = _runLocalRefresh(platform: platform, platforms: platforms)
        .whenComplete(() {
          if (identical(_localRefreshFuture, future)) {
            _localRefreshFuture = null;
          }
        });
    _localRefreshFuture = future;
    return future;
  }

  Future<void> _runLocalRefresh({
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
  }) async {
    final targetPlatforms =
        platforms ??
        (platform != null
            ? {platform}
            : {
                for (final subscription in _local.subscriptions)
                  if (subscription.enabled) subscription.platform,
              });
    final attemptAt = _clock();
    for (final target in targetPlatforms) {
      _lastRefreshAttemptAt[target] = attemptAt;
    }
    _localRefreshing = true;
    _localError = null;
    notifyListeners();
    try {
      final next = await _localService.refresh(
        current: _local,
        platform: platform,
        platforms: platforms,
        onProgress: (partial) {
          if (!_localRefreshing) return;
          _local = partial;
          notifyListeners();
        },
      );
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
      _scheduleAutoRefresh();
    }
  }

  Future<List<ReadHubItem>> searchLocal(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _local.items
        .where((item) {
          if (!isVisible(item)) return false;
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
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('显示名称不能为空。');
    final resolved = resolveLocalIdentifier(platform, identifier);
    for (final existing in _local.subscriptions) {
      if (existing.platform == platform && existing.identifier == resolved) {
        return existing;
      }
    }
    final subscription = Subscription(
      id: 'local-${platform.value}-${DateTime.now().microsecondsSinceEpoch}',
      platform: platform,
      name: trimmedName,
      identifier: resolved,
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
    _scheduleAutoRefresh();
    return subscription;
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
    _scheduleAutoRefresh();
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
    _scheduleAutoRefresh();
  }

  @override
  void dispose() {
    stopAutoRefresh();
    super.dispose();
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
