import 'package:material_ui/material_ui.dart';

class ReadHubTheme {
  static const _lightBackground = Color(0xFFFAF8F3);
  static const _darkBackground = Color(0xFF14181A);
  static const _lightSurfaceLow = Color(0xFFF4F1E8);
  static const _darkSurfaceLow = Color(0xFF1B2022);

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  /// Muted pastel accents derived from the OutOfCocoon icon palette.
  static Color channelColor(String channel) {
    return switch (channel.trim()) {
      '财经' => const Color(0xFFB9812E),
      '科技' => const Color(0xFF3F6FC4),
      '学习' => const Color(0xFF7059B8),
      '生活' => const Color(0xFF3B8A63),
      '社会' => const Color(0xFFBF6548),
      '娱乐' => const Color(0xFFB45389),
      _ => const Color(0xFF3A7C74),
    };
  }

  static Color platformColor(String platform) {
    return switch (platform) {
      '知乎' => const Color(0xFF3F6FC4),
      'B站' => const Color(0xFF2F98A6),
      'RSS' => const Color(0xFFB9812E),
      _ => const Color(0xFF3A7C74),
    };
  }

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final base = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3A7C74),
      brightness: brightness,
    );
    final scheme = base.copyWith(
      primary: isDark ? const Color(0xFF9BD6CA) : const Color(0xFF2E6C63),
      onPrimary: isDark ? const Color(0xFF0E211E) : Colors.white,
      primaryContainer: isDark
          ? const Color(0xFF22453F)
          : const Color(0xFFD8ECE7),
      onPrimaryContainer: isDark
          ? const Color(0xFFD4EFE8)
          : const Color(0xFF123B35),
      secondary: isDark ? const Color(0xFFC7B9EE) : const Color(0xFF6958A5),
      onSecondary: isDark ? const Color(0xFF1D1730) : Colors.white,
      secondaryContainer: isDark
          ? const Color(0xFF383050)
          : const Color(0xFFE9E3F7),
      onSecondaryContainer: isDark
          ? const Color(0xFFE7DFF9)
          : const Color(0xFF2D2450),
      tertiary: isDark ? const Color(0xFFE6B19C) : const Color(0xFFAE6147),
      onTertiary: isDark ? const Color(0xFF2B1710) : Colors.white,
      tertiaryContainer: isDark
          ? const Color(0xFF46302A)
          : const Color(0xFFF6E2D9),
      onTertiaryContainer: isDark
          ? const Color(0xFFF6DDD2)
          : const Color(0xFF3E1F14),
      surface: isDark ? _darkBackground : _lightBackground,
      onSurface: isDark ? const Color(0xFFECE9E2) : const Color(0xFF1E2321),
      onSurfaceVariant: isDark
          ? const Color(0xFFACB4AF)
          : const Color(0xFF5E6660),
      surfaceContainerLowest: isDark
          ? const Color(0xFF101416)
          : const Color(0xFFFFFDF8),
      surfaceContainerLow: isDark ? _darkSurfaceLow : _lightSurfaceLow,
      surfaceContainer: isDark
          ? const Color(0xFF22282A)
          : const Color(0xFFEFEBE1),
      surfaceContainerHigh: isDark
          ? const Color(0xFF292F31)
          : const Color(0xFFE8E3D8),
      surfaceContainerHighest: isDark
          ? const Color(0xFF32393B)
          : const Color(0xFFE1DBCE),
      outline: isDark ? const Color(0xFF6A7571) : const Color(0xFF8A918B),
      outlineVariant: isDark
          ? const Color(0xFF30383A)
          : const Color(0xFFDED8CA),
      error: isDark ? const Color(0xFFF2A6A0) : const Color(0xFFB3413B),
      onError: isDark ? const Color(0xFF3A0B09) : Colors.white,
    );
    final baseText = ThemeData(
      brightness: brightness,
      useMaterial3: true,
    ).textTheme;
    final textTheme = baseText
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface)
        .copyWith(
          headlineSmall: baseText.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            height: 1.25,
          ),
          titleMedium: baseText.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.45,
          ),
          bodyMedium: baseText.bodyMedium?.copyWith(height: 1.75),
          bodySmall: baseText.bodySmall?.copyWith(height: 1.55),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
        labelStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        floatingLabelStyle: TextStyle(color: scheme.primary),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: textTheme.labelLarge,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
      ),
    );
  }
}
