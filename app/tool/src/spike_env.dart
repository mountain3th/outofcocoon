// Reads .env and config/rsshub.env without ever printing values.

import 'dart:io';

class SpikeEnv {
  SpikeEnv({
    required this.dotenvPath,
    required this.rsshubEnvPath,
    required this.dotenv,
    required this.rsshubEnv,
    required this.warnings,
  });

  final String dotenvPath;
  final String rsshubEnvPath;
  final Map<String, String> dotenv;
  final Map<String, String> rsshubEnv;
  final List<String> warnings;

  static Future<SpikeEnv> load({
    String dotenvPath = '.env',
    String rsshubEnvPath = 'config/rsshub.env',
  }) async {
    final warnings = <String>[];
    final dotenv = await _loadEnvFile(dotenvPath, warnings);
    final rsshubEnv = await _loadEnvFile(rsshubEnvPath, warnings);
    return SpikeEnv(
      dotenvPath: dotenvPath,
      rsshubEnvPath: rsshubEnvPath,
      dotenv: dotenv,
      rsshubEnv: rsshubEnv,
      warnings: warnings,
    );
  }

  String get zhihuCookies {
    final fromDotenv = dotenv['ZHIHU_COOKIES']?.trim() ?? '';
    if (fromDotenv.isNotEmpty) return fromDotenv;
    return rsshubEnv['ZHIHU_COOKIES']?.trim() ?? '';
  }

  /// BILIBILI_COOKIE_<label>. Hop-by-hop lookup exists, but RSSHub itself
  /// treats the suffix as a label and may use any configured cookie.
  Map<String, String> get bilibiliCookies {
    final out = <String, String>{};
    rsshubEnv.forEach((key, value) {
      const prefix = 'BILIBILI_COOKIE_';
      if (key.startsWith(prefix) && value.trim().isNotEmpty) {
        out[key.substring(prefix.length)] = value.trim();
      }
    });
    return out;
  }

  static Future<Map<String, String>> _loadEnvFile(
    String path,
    List<String> warnings,
  ) async {
    final file = File(path);
    if (!await file.exists()) {
      warnings.add('env file not found: $path');
      return {};
    }
    final text = await file.readAsString();
    final map = <String, String>{};
    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      var line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('export ')) line = line.substring(7).trim();
      final idx = line.indexOf('=');
      if (idx <= 0) continue;
      final key = line.substring(0, idx).trim();
      var value = line.substring(idx + 1).trim();
      if (value.length >= 2) {
        final first = value[0];
        final last = value[value.length - 1];
        if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
          value = value.substring(1, value.length - 1);
        }
      }
      map[key] = value;
    }
    return map;
  }
}
