import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/app_state.dart';
import 'data/background_refresh.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BackgroundRefreshScheduler.initialize();
  final state = AppState(
    onAutoRefreshIntervalChanged: BackgroundRefreshScheduler.configure,
  );
  await state.load();
  state.startAutoRefresh();
  unawaited(
    BackgroundRefreshScheduler.configure(state.settings.autoRefreshInterval),
  );
  runApp(
    AppScope(
      state: state,
      child: ReadHubApp(state: state),
    ),
  );
}
