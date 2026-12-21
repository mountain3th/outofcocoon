import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:out_of_cocoon/app.dart';
import 'package:out_of_cocoon/data/app_state.dart';
import 'package:out_of_cocoon/data/background_refresh_task.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_service.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_store.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/data/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _subscription = Subscription(
  id: 'local-zhihu-a',
  platform: SubscriptionPlatform.zhihu,
  name: '作者A',
  identifier: 'xiao-peng-61-47',
  sources: ['activities'],
  includeTypes: [],
  enabled: true,
);

void main() {
  test('auto refresh interval defaults to 2 hours and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore();
    final defaults = await store.load();
    expect(defaults.autoRefreshInterval, AutoRefreshInterval.every2Hours);

    await store.save(
      defaults.copyWith(autoRefreshInterval: AutoRefreshInterval.every4Hours),
    );
    expect(
      (await store.load()).autoRefreshInterval,
      AutoRefreshInterval.every4Hours,
    );

    await store.save(
      defaults.copyWith(autoRefreshInterval: AutoRefreshInterval.off),
    );
    expect((await store.load()).autoRefreshInterval, AutoRefreshInterval.off);

    SharedPreferences.setMockInitialValues({
      'readhub.auto_refresh_interval.v1': 'unknown',
    });
    expect(
      (await SettingsStore().load()).autoRefreshInterval,
      AutoRefreshInterval.every2Hours,
    );
  });

  test(
    'auto refresh respects the configured interval and off switch',
    () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 20, 12);
      await LocalFeedStore().save(
        LocalFeedSnapshot(
          subscriptions: const [_subscription],
          platformSyncAt: {
            SubscriptionPlatform.zhihu: now.subtract(const Duration(hours: 1)),
          },
        ),
      );
      final state = AppState(clock: () => now);
      await state.load();

      expect(state.platformsNeedingAutoRefresh(now: now), isEmpty);
      expect(state.nextAutoRefreshDelay(now: now), const Duration(hours: 1));
      expect(
        state.platformsNeedingAutoRefresh(
          within: const Duration(minutes: 30),
          now: now,
        ),
        {SubscriptionPlatform.zhihu},
      );

      await state.setAutoRefreshInterval(AutoRefreshInterval.every4Hours);
      expect(state.nextAutoRefreshDelay(now: now), const Duration(hours: 3));

      await state.setAutoRefreshInterval(AutoRefreshInterval.off);
      expect(state.nextAutoRefreshDelay(now: now), isNull);
      expect(
        state.platformsNeedingAutoRefresh(within: Duration.zero, now: now),
        isEmpty,
      );
    },
  );

  testWidgets('settings lets the user change auto refresh interval', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'readhub.onboarding.completed.v1': true,
    });
    final state = AppState();
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: ReadHubApp(state: state),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('后台自动更新'), findsOneWidget);
    expect(find.text('每 2 小时'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('auto-refresh-interval-dropdown')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('每 4 小时').last);
    await tester.pumpAndSettle();

    expect(state.settings.autoRefreshInterval, AutoRefreshInterval.every4Hours);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('readhub.auto_refresh_interval.v1'), 'every4Hours');
  });

  test('scheduler refreshes due platforms and reschedules', () async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime(2026, 12, 20, 8);
    await LocalFeedStore().save(
      const LocalFeedSnapshot(subscriptions: [_subscription]),
    );
    final service = _ControlledLocalFeedService();
    final timers = <_FakeTimer>[];
    final scheduleChanges = <AutoRefreshInterval>[];
    final state = AppState(
      localService: service,
      clock: () => now,
      onAutoRefreshIntervalChanged: (interval) async {
        scheduleChanges.add(interval);
      },
      timerFactory: (duration, callback) {
        final timer = _FakeTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
    );
    await state.load();
    state.startAutoRefresh();
    expect(timers, hasLength(1));
    expect(timers.last.duration, Duration.zero);

    timers.last.fire();
    await Future<void>.delayed(Duration.zero);
    expect(service.calls, [
      {SubscriptionPlatform.zhihu},
    ]);

    service.completers.single.complete(
      LocalFeedSnapshot(
        subscriptions: const [_subscription],
        platformSyncAt: {SubscriptionPlatform.zhihu: now},
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(timers, hasLength(2));
    expect(timers.last.duration, const Duration(hours: 2));

    await state.setAutoRefreshInterval(AutoRefreshInterval.every4Hours);
    expect(timers.last.duration, const Duration(hours: 4));
    expect(scheduleChanges, [AutoRefreshInterval.every4Hours]);

    await state.setAutoRefreshInterval(AutoRefreshInterval.off);
    expect(timers.last.isActive, isFalse);
    expect(scheduleChanges, [
      AutoRefreshInterval.every4Hours,
      AutoRefreshInterval.off,
    ]);
    final countBeforeResume = timers.length;
    await state.onAppResumed();
    expect(timers, hasLength(countBeforeResume));
    state.stopAutoRefresh();
  });

  test('background refresh is skipped when auto refresh is off', () async {
    SharedPreferences.setMockInitialValues({
      'readhub.auto_refresh_interval.v1': 'off',
    });
    var created = 0;
    await runReadHubBackgroundRefresh(
      stateFactory: () {
        created += 1;
        return AppState();
      },
    );
    expect(created, 0);
  });

  test(
    'background refresh runs due platforms and saves the snapshot',
    () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 20, 8);
      await LocalFeedStore().save(
        LocalFeedSnapshot(
          subscriptions: const [_subscription],
          platformSyncAt: {
            SubscriptionPlatform.zhihu: now.subtract(const Duration(hours: 3)),
          },
        ),
      );
      final service = _ImmediateLocalFeedService(now);
      await runReadHubBackgroundRefresh(
        stateFactory: () => AppState(localService: service, clock: () => now),
      );
      expect(service.calls, [
        {SubscriptionPlatform.zhihu},
      ]);
      final saved = await LocalFeedStore().load();
      expect(saved.platformSyncAt[SubscriptionPlatform.zhihu], now);
    },
  );
}

class _ControlledLocalFeedService extends LocalFeedService {
  _ControlledLocalFeedService() : super(cookieReader: (_) async => null);

  final completers = <Completer<LocalFeedSnapshot>>[];
  final calls = <Set<SubscriptionPlatform>?>[];

  @override
  Future<LocalFeedSnapshot> refresh({
    required LocalFeedSnapshot current,
    DateTime? now,
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
    void Function(LocalFeedSnapshot snapshot)? onProgress,
  }) {
    calls.add(platforms);
    final completer = Completer<LocalFeedSnapshot>();
    completers.add(completer);
    return completer.future;
  }
}

class _ImmediateLocalFeedService extends LocalFeedService {
  _ImmediateLocalFeedService(this.now) : super(cookieReader: (_) async => null);

  final DateTime now;
  final calls = <Set<SubscriptionPlatform>?>[];

  @override
  Future<LocalFeedSnapshot> refresh({
    required LocalFeedSnapshot current,
    DateTime? now,
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
    void Function(LocalFeedSnapshot snapshot)? onProgress,
  }) async {
    calls.add(platforms);
    return current.copyWith(
      platformSyncAt: {
        ...current.platformSyncAt,
        for (final target in platforms ?? const <SubscriptionPlatform>{})
          target: this.now,
      },
    );
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool _active = true;

  @override
  void cancel() {
    _active = false;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  void fire() {
    if (!_active) return;
    _active = false;
    callback();
  }
}
