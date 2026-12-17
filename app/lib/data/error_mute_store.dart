import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ErrorMuteStore {
  static const _key = 'readhub.error_mutes.v1';

  Future<Set<String>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty)
            .toSet();
      }
    } catch (_) {}
    return <String>{};
  }

  Future<void> save(Set<String> mutedKeys) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(mutedKeys.toList()));
    } catch (_) {}
  }
}
