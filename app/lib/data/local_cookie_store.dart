import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/cookie_utils.dart';

class CookieRecord {
  const CookieRecord({
    required this.cookie,
    required this.savedAt,
    this.account,
  });

  final String cookie;
  final DateTime savedAt;
  final String? account;

  Map<String, dynamic> toJson() => {
    'cookie': cookie,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (account != null && account!.isNotEmpty) 'account': account,
  };

  factory CookieRecord.fromJson(Map<String, dynamic> json) {
    final cookie = json['cookie']?.toString() ?? '';
    final savedAt =
        DateTime.tryParse(json['savedAt']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final account = json['account']?.toString();
    return CookieRecord(
      cookie: cookie,
      savedAt: savedAt.toLocal(),
      account: account == null || account.isEmpty ? null : account,
    );
  }
}

/// Stores scraping cookies in the platform secure store (Android Keystore,
/// iOS Keychain, ...). Cookie values are never logged or sent to the backend.
class LocalCredentialStore {
  LocalCredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _keyFor(CookiePlatform platform) =>
      'readhub.cookie.${platform.key}.v1';

  Future<CookieRecord?> load(CookiePlatform platform) async {
    final raw = await _storage.read(key: _keyFor(platform));
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final record = CookieRecord.fromJson(Map<String, dynamic>.from(decoded));
      return record.cookie.trim().isEmpty ? null : record;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(CookiePlatform platform, CookieRecord record) {
    return _storage.write(
      key: _keyFor(platform),
      value: jsonEncode(record.toJson()),
    );
  }

  Future<void> clear(CookiePlatform platform) {
    return _storage.delete(key: _keyFor(platform));
  }
}
