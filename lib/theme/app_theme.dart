import 'package:flutter/material.dart';

/// Flow Reader's "Ink & Vermilion" visual identity.
///
/// Editorial, print-inspired: deep blue-black ink surfaces in dark mode, warm
/// paper-cream in light mode, and a single decisive vermilion accent (the red
/// of a hanko stamp). Display type is Syne; body/UI type is Manrope. Both are
/// bundled as assets (see pubspec) so the app renders fully offline.
class AppTheme {
  AppTheme._();

  /// Distinctive display face used for the wordmark and headings.
  static const String displayFamily = 'Syne';

  /// Clean, refined body/UI face.
  static const String bodyFamily = 'Manrope';

  // --- Brand tokens -------------------------------------------------------
  /// Vermilion accent — the one color people remember.
  static const Color vermilion = Color(0xFFFF5648);
  static const Color vermilionDeep = Color(0xFFD8362A);

  // Dark "ink" surfaces.
  static const Color _inkSurface = Color(0xFF121318);
  static const Color _inkLowest = Color(0xFF0C0D11);
  static const Color _inkLow = Color(0xFF15171D);
  static const Color _inkContainer = Color(0xFF191B22);
  static const Color _inkHigh = Color(0xFF1F222B);
  static const Color _inkHighest = Color(0xFF262A34);
  static const Color _paperBone = Color(0xFFECEAE4);
  static const Color _inkMuted = Color(0xFFA2A5AF);

  // Light "paper" surfaces.
  static const Color _paperSurface = Color(0xFFF8F4ED);
  static const Color _paperContainer = Color(0xFFEFE9DF);
  static const Color _paperHigh = Color(0xFFE9E2D7);
  static const Color _paperHighest = Color(0xFFE2DBCF);
  static const Color _inkText = Color(0xFF1A1B20);
  static const Color _paperMuted = Color(0xFF5A5D66);

  static ThemeData get dark {
    final base = ColorScheme.fromSeed(
      seedColor: vermilion,
      brightness: Brightness.dark,
    );
    final scheme = base.copyWith(
      primary: vermilion,
      onPrimary: const Color(0xFF2A0A06),
      primaryContainer: const Color(0xFF4A1813),
      onPrimaryContainer: const Color(0xFFFFD9D2),
      secondary: const Color(0xFFE7B45A),
      onSecondary: const Color(0xFF2A1C00),
      surface: _inkSurface,
      onSurface: _paperBone,
      surfaceContainerLowest: _inkLowest,
      surfaceContainerLow: _inkLow,
      surfaceContainer: _inkContainer,
      surfaceContainerHigh: _inkHigh,
      surfaceContainerHighest: _inkHighest,
      onSurfaceVariant: _inkMuted,
      outline: const Color(0xFF3B3F49),
      outlineVariant: const Color(0xFF2A2D35),
    );
    return _build(scheme);
  }

  static ThemeData get light {
    final base = ColorScheme.fromSeed(
      seedColor: vermilion,
      brightness: Brightness.light,
    );
    final scheme = base.copyWith(
      primary: vermilionDeep,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFFFDAD4),
      onPrimaryContainer: const Color(0xFF410001),
      secondary: const Color(0xFF8A6A1F),
      onSecondary: Colors.white,
      surface: _paperSurface,
      onSurface: _inkText,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF3EEE5),
      surfaceContainer: _paperContainer,
      surfaceContainerHigh: _paperHigh,
      surfaceContainerHighest: _paperHighest,
      onSurfaceVariant: _paperMuted,
      outline: const Color(0xFFCFC8BA),
      outlineVariant: const Color(0xFFE3DDD1),
    );
    return _build(scheme);
  }

  /// Display style used for the wordmark and headlines.
  static TextStyle display({
    required Color color,
    double fontSize = 22,
    FontWeight weight = FontWeight.w800,
    double letterSpacing = -0.5,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      color: color,
      fontSize: fontSize,
      fontWeight: weight,
      letterSpacing: letterSpacing,
    );
  }

  static TextTheme _textTheme(ColorScheme scheme) {
    // Manrope for everything, then Syne for the large/expressive styles.
    final body = ThemeData(brightness: scheme.brightness)
        .textTheme
        .apply(
          fontFamily: bodyFamily,
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        );

    TextStyle? syne(TextStyle? from, {FontWeight weight = FontWeight.w800}) =>
        from?.copyWith(
          fontFamily: displayFamily,
          fontWeight: weight,
          letterSpacing: -0.5,
        );

    return body.copyWith(
      displayLarge: syne(body.displayLarge),
      displayMedium: syne(body.displayMedium),
      displaySmall: syne(body.displaySmall),
      headlineLarge: syne(body.headlineLarge),
      headlineMedium: syne(body.headlineMedium),
      headlineSmall: syne(body.headlineSmall),
      titleLarge: syne(body.titleLarge, weight: FontWeight.w700)
          ?.copyWith(letterSpacing: -0.3),
    );
  }

  static ThemeData _build(ColorScheme scheme) {
    final textTheme = _textTheme(scheme);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        extendedTextStyle: const TextStyle(
          fontFamily: bodyFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: bodyFamily,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: bodyFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
        inactiveTrackColor: scheme.outlineVariant,
        overlayColor: scheme.primary.withValues(alpha: 0.15),
        trackHeight: 4,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }
}
