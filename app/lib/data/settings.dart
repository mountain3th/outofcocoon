import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark }

String defaultBaseUrl() {
  if (kIsWeb) return 'http://127.0.0.1:8787';
  if (defaultTargetPlatform == TargetPlatform.android) {
    // 10.0.2.2 is the Android emulator's alias for the host loopback interface.
    return 'http://10.0.2.2:8787';
  }
  return 'http://127.0.0.1:8787';
}

class ReadHubSettings {
  const ReadHubSettings({
    required this.baseUrl,
    required this.token,
    required this.themeMode,
  });

  factory ReadHubSettings.defaults() => ReadHubSettings(
    baseUrl: defaultBaseUrl(),
    token: '',
    themeMode: AppThemeMode.system,
  );

  final String baseUrl;
  final String token;
  final AppThemeMode themeMode;

  bool get isConfigured => baseUrl.trim().isNotEmpty && token.trim().isNotEmpty;

  ReadHubSettings copyWith({
    String? baseUrl,
    String? token,
    AppThemeMode? themeMode,
  }) {
    return ReadHubSettings(
      baseUrl: baseUrl ?? this.baseUrl,
      token: token ?? this.token,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

class SettingsStore {
  static const _baseUrlKey = 'readhub.base_url';
  static const _tokenKey = 'readhub.api_token';
  static const _themeKey = 'readhub.theme_mode';

  Future<ReadHubSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeName = prefs.getString(_themeKey);
    final theme = AppThemeMode.values.firstWhere(
      (value) => value.name == themeName,
      orElse: () => AppThemeMode.system,
    );
    return ReadHubSettings(
      baseUrl: prefs.getString(_baseUrlKey) ?? defaultBaseUrl(),
      token: prefs.getString(_tokenKey) ?? '',
      themeMode: theme,
    );
  }

  Future<void> save(ReadHubSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseUrlKey, settings.baseUrl.trim());
    await prefs.setString(_tokenKey, settings.token.trim());
    await prefs.setString(_themeKey, settings.themeMode.name);
  }
}
