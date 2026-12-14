import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'data/app_state.dart';
import 'data/settings.dart';
import 'pages/home_page.dart';
import 'pages/settings_page.dart';
import 'widgets/brand.dart';

class ReadHubApp extends StatelessWidget {
  const ReadHubApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        return MaterialApp(
          title: 'ReadHub',
          debugShowCheckedModeBanner: false,
          theme: ReadHubTheme.light(),
          darkTheme: ReadHubTheme.dark(),
          themeMode: switch (state.settings.themeMode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          home: const AppShell(),
        );
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  void _openSettings() => setState(() => _index = 1);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 900;
    final extendedRail = width >= 1180;
    final pages = <Widget>[
      HomePage(onOpenSettings: _openSettings),
      const SettingsPage(),
    ];

    return Scaffold(
      body: Row(
        children: [
          if (useRail)
            NavigationRail(
              selectedIndex: _index,
              extended: extendedRail,
              minWidth: 76,
              leading: Padding(
                padding: EdgeInsets.fromLTRB(12, 8, extendedRail ? 20 : 12, 18),
                child: BrandMark(size: extendedRail ? 40 : 36),
              ),
              onDestinationSelected: (value) => setState(() => _index = value),
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.auto_awesome_mosaic_outlined),
                  selectedIcon: Icon(Icons.auto_awesome_mosaic_rounded),
                  label: Text('阅读'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune_rounded),
                  label: Text('设置'),
                ),
              ],
            ),
          Expanded(
            child: IndexedStack(index: _index, children: pages),
          ),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (value) => setState(() => _index = value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.auto_awesome_mosaic_outlined),
                  selectedIcon: Icon(Icons.auto_awesome_mosaic_rounded),
                  label: '阅读',
                ),
                NavigationDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune_rounded),
                  label: '设置',
                ),
              ],
            ),
    );
  }
}
