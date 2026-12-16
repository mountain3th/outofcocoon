import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark }

class ReadHubSettings {
  const ReadHubSettings({required this.themeMode});

  factory ReadHubSettings.defaults() =>
      const ReadHubSettings(themeMode: AppThemeMode.system);

  final AppThemeMode themeMode;

  ReadHubSettings copyWith({AppThemeMode? themeMode}) {
    return ReadHubSettings(themeMode: themeMode ?? this.themeMode);
  }
}

class SettingsStore {
  static const _themeKey = 'readhub.theme_mode';

  Future<ReadHubSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeName = prefs.getString(_themeKey);
    final theme = AppThemeMode.values.firstWhere(
      (value) => value.name == themeName,
      orElse: () => AppThemeMode.system,
    );
    return ReadHubSettings(themeMode: theme);
  }

  Future<void> save(ReadHubSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, settings.themeMode.name);
  }
}
