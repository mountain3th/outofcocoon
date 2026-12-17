import 'package:shared_preferences/shared_preferences.dart';

class ReaderSettings {
  const ReaderSettings({required this.fontSize, required this.lineHeight});

  final double fontSize;
  final double lineHeight;
}

class ReaderSettingsStore {
  static const _fontSizeKey = 'readhub.reader.font_size.v1';
  static const _lineHeightKey = 'readhub.reader.line_height.v1';

  Future<ReaderSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fontSize = (prefs.getDouble(_fontSizeKey) ?? 15.0).clamp(
        13.0,
        26.0,
      );
      final lineHeight = (prefs.getDouble(_lineHeightKey) ?? 1.85).clamp(
        1.4,
        2.4,
      );
      return ReaderSettings(fontSize: fontSize, lineHeight: lineHeight);
    } catch (_) {
      return const ReaderSettings(fontSize: 15.0, lineHeight: 1.85);
    }
  }

  Future<void> save(ReaderSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_fontSizeKey, settings.fontSize);
      await prefs.setDouble(_lineHeightKey, settings.lineHeight);
    } catch (_) {}
  }
}
