import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'background_refresh_constants.dart';
import 'background_refresh_stub.dart'
    if (dart.library.io) 'background_refresh_io.dart'
    as platform;
import 'settings.dart';

/// Registers OS-level periodic refresh tasks on Android (WorkManager) and
/// iOS (BGTaskScheduler).
class BackgroundRefreshScheduler {
  const BackgroundRefreshScheduler._();

  static bool get isSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  static Future<void> initialize() async {
    if (!isSupported) return;
    await platform.initialize();
  }

  static Future<void> configure(AutoRefreshInterval interval) async {
    if (!isSupported) return;
    await platform.configure(interval, readhubBackgroundRefreshTaskName);
  }
}
