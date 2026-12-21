import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:workmanager/workmanager.dart';

import 'app_state.dart';
import 'background_refresh_constants.dart';
import 'local_fetch/local_feed_service.dart';
import 'settings.dart';

@pragma('vm:entry-point')
void readhubBackgroundCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName != readhubBackgroundRefreshTaskName &&
        taskName != Workmanager.iOSBackgroundTask) {
      return true;
    }
    try {
      DartPluginRegistrant.ensureInitialized();
      await runReadHubBackgroundRefresh();
    } catch (error, stackTrace) {
      debugPrint('ReadHub: background refresh failed: $error\n$stackTrace');
    }
    return true;
  });
}

Future<void> runReadHubBackgroundRefresh({
  AppState Function()? stateFactory,
}) async {
  final settings = await SettingsStore().load();
  if (settings.autoRefreshInterval.duration == null) return;
  final state =
      stateFactory?.call() ??
      AppState(localService: LocalFeedService(preferWebView: false));
  try {
    await state.load();
    final neededPlatforms = state.platformsNeedingAutoRefresh();
    if (neededPlatforms.isEmpty) return;
    await state.refreshLocal(platforms: neededPlatforms);
  } finally {
    state.dispose();
  }
}
