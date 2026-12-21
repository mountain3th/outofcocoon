import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'data/app_state.dart';
import 'data/settings.dart';
import 'pages/home_page.dart';

class ReadHubApp extends StatefulWidget {
  const ReadHubApp({super.key, required this.state});

  final AppState state;

  @override
  State<ReadHubApp> createState() => _ReadHubAppState();
}

class _ReadHubAppState extends State<ReadHubApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.state.onAppResumed());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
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
