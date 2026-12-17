import 'package:shared_preferences/shared_preferences.dart';

class OnboardingStore {
  static const _completedKey = 'readhub.onboarding.completed.v1';

  Future<bool> loadCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_completedKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_completedKey, true);
    } catch (_) {}
  }
}
