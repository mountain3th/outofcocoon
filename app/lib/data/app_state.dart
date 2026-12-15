import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'settings.dart';

class AppState extends ChangeNotifier {
  AppState({SettingsStore? store}) : _store = store ?? SettingsStore();

  final SettingsStore _store;
  ReadHubSettings _settings = ReadHubSettings.defaults();
  int _revision = 0;
  bool _loaded = false;

  ReadHubSettings get settings => _settings;
  int get revision => _revision;
  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      _settings = await _store.load();
    } catch (_) {
      _settings = ReadHubSettings.defaults();
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  ReadHubApi createApi() {
    return ReadHubApi(baseUrl: _settings.baseUrl, token: _settings.token);
  }

  Future<void> saveSettings(ReadHubSettings next) async {
    _settings = next.copyWith(
      baseUrl: next.baseUrl.trim(),
      token: next.token.trim(),
    );
    _revision += 1;
    notifyListeners();
    await _store.save(_settings);
  }

  Future<void> setThemeMode(AppThemeMode mode) {
    return saveSettings(_settings.copyWith(themeMode: mode));
  }

  void subscriptionsChanged() {
    _revision += 1;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }
}
