import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'data/app_state.dart';
import 'data/settings.dart';
import 'pages/home_page.dart';

class ReadHubApp extends StatelessWidget {
  const ReadHubApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        return MaterialApp(
          title: 'OutOfCocoon · 茧外',
          debugShowCheckedModeBanner: false,
          theme: ReadHubTheme.light(),
          darkTheme: ReadHubTheme.dark(),
          themeMode: switch (state.settings.themeMode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          home: const HomePage(),
        );
      },
    );
  }
}
