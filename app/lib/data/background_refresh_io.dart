import 'package:flutter/foundation.dart' show debugPrint;
import 'package:workmanager/workmanager.dart';

import 'background_refresh_task.dart';
import 'settings.dart';

Future<void> initialize() async {
  try {
    await Workmanager().initialize(readhubBackgroundCallbackDispatcher);
  } catch (error) {
    debugPrint('ReadHub: background scheduler init failed: $error');
  }
}

Future<void> configure(AutoRefreshInterval interval, String taskName) async {
  try {
    final duration = interval.duration;
    if (duration == null) {
      await Workmanager().cancelByUniqueName(taskName);
      return;
    }
    await Workmanager().registerPeriodicTask(
      taskName,
      taskName,
      frequency: duration,
      initialDelay: duration,
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  } catch (error) {
    debugPrint('ReadHub: background scheduler configure failed: $error');
  }
}
