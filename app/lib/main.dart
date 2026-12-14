import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.load();
  runApp(
    AppScope(
      state: state,
      child: ReadHubApp(state: state),
    ),
  );
}
