import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark }

enum AutoRefreshInterval {
  off(null, '关闭'),
  every30Minutes(Duration(minutes: 30), '每 30 分钟'),
  everyHour(Duration(hours: 1), '每 1 小时'),
  every2Hours(Duration(hours: 2), '每 2 小时'),
  every4Hours(Duration(hours: 4), '每 4 小时'),
  every6Hours(Duration(hours: 6), '每 6 小时'),
  every12Hours(Duration(hours: 12), '每 12 小时'),
  everyDay(Duration(hours: 24), '每 24 小时');

  const AutoRefreshInterval(this.duration, this.label);

  /// null means automatic refresh is disabled.
  final Duration? duration;
  final String label;

  static AutoRefreshInterval parse(Object? raw) {
    final value = raw?.toString();
    for (final interval in values) {
      if (interval.name == value) return interval;
    }
    return every2Hours;
  }
}

class ReadHubSettings {
  const ReadHubSettings({
    required this.themeMode,
    this.autoRefreshInterval = AutoRefreshInterval.every2Hours,
  });

  factory ReadHubSettings.defaults() => const ReadHubSettings(
    themeMode: AppThemeMode.system,
    autoRefreshInterval: AutoRefreshInterval.every2Hours,
  );

  final AppThemeMode themeMode;
  final AutoRefreshInterval autoRefreshInterval;

  ReadHubSettings copyWith({
    AppThemeMode? themeMode,
    AutoRefreshInterval? autoRefreshInterval,
  }) {
    return ReadHubSettings(
      themeMode: themeMode ?? this.themeMode,
      autoRefreshInterval: autoRefreshInterval ?? this.autoRefreshInterval,
    );
  }
}

class SettingsStore {
  static const _themeKey = 'readhub.theme_mode';
  static const _autoRefreshIntervalKey = 'readhub.auto_refresh_interval.v1';

  Future<ReadHubSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeName = prefs.getString(_themeKey);
    final theme = AppThemeMode.values.firstWhere(
      (value) => value.name == themeName,
      orElse: () => AppThemeMode.system,
    );
    final autoRefreshInterval = AutoRefreshInterval.parse(
      prefs.getString(_autoRefreshIntervalKey),
    );
    return ReadHubSettings(
      themeMode: theme,
      autoRefreshInterval: autoRefreshInterval,
    );
  }

  Future<void> save(ReadHubSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, settings.themeMode.name);
    await prefs.setString(
      _autoRefreshIntervalKey,
      settings.autoRefreshInterval.name,
    );
  }
}
