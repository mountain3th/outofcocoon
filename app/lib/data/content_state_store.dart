import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ContentState {
  const ContentState({
    this.readIds = const {},
    this.dismissedIds = const {},
    this.blockedSources = const {},
  });

  final Set<String> readIds;
  final Set<String> dismissedIds;
  final Set<String> blockedSources;
}

/// Persists read marks, dismissed ("not interested") items and blocked sources
/// locally so the P2 feed ranking / filtering survives restarts.
class ContentStateStore {
  static const _readKey = 'readhub.content.read_ids.v1';
  static const _dismissedKey = 'readhub.content.dismissed_ids.v1';
  static const _blockedKey = 'readhub.content.blocked_sources.v1';

  Future<ContentState> load() async {
    final prefs = await SharedPreferences.getInstance();
    return ContentState(
      readIds: _decodeSet(prefs.getString(_readKey)),
      dismissedIds: _decodeSet(prefs.getString(_dismissedKey)),
      blockedSources: _decodeSet(prefs.getString(_blockedKey)),
    );
  }

  Future<void> save(ContentState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_readKey, jsonEncode(state.readIds.toList()));
    await prefs.setString(
      _dismissedKey,
      jsonEncode(state.dismissedIds.toList()),
    );
    await prefs.setString(
      _blockedKey,
      jsonEncode(state.blockedSources.toList()),
    );
  }

  Set<String> _decodeSet(String? raw) {
    if (raw == null || raw.isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
      }
    } catch (_) {}
    return <String>{};
  }
}
