import 'package:flutter/material.dart';

import 'colors.dart';

/// Builds the three themes (Light, Dark, Brutalist) from palette tokens.
///
/// Fonts are resolved from the system. If bundled Inter / JetBrains Mono assets
/// are present they are used via fontFamily, otherwise Flutter silently falls
/// back — the app never crashes over a missing font.
class AppTheme {
  AppTheme._();

  static const String sansFamily = 'Inter';
  static const String monoFamily = 'JetBrainsMono';

  static ThemeData build(AppThemeMode mode, {Brightness platformBrightness = Brightness.light}) {
    final resolvedMode = switch (mode) {
      AppThemeMode.system =>
        platformBrightness == Brightness.dark ? AppThemeMode.dark : AppThemeMode.light,
      _ => mode,
    };
    final palette = switch (resolvedMode) {
      AppThemeMode.dark => AppPalette.dark,
      AppThemeMode.brutalist => AppPalette.brutalist,
      _ => AppPalette.light,
    };
    return _fromPalette(palette);
  }

  static AppPalette paletteFor(AppThemeMode mode, {Brightness platformBrightness = Brightness.light}) {
    return switch (mode) {
      AppThemeMode.dark => AppPalette.dark,
      AppThemeMode.brutalist => AppPalette.brutalist,
      AppThemeMode.light => AppPalette.light,
      AppThemeMode.system =>
        platformBrightness == Brightness.dark ? AppPalette.dark : AppPalette.light,
    };
  }

  static ThemeData _fromPalette(AppPalette p) {
    final baseText = TextStyle(color: p.ink, fontSize: 14, height: 1.35);
    final colorScheme = ColorScheme(
      brightness: p.background.computeLuminance() > 0.5 ? Brightness.light : Brightness.dark,
      primary: p.accent,
      onPrimary: p.isBrutalist ? Colors.white : Colors.white,
      secondary: p.accentDeep,
      onSecondary: Colors.white,
      error: p.negative,
      onError: Colors.white,
      surface: p.card,
      onSurface: p.ink,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.background,
      fontFamily: p.isBrutalist ? monoFamily : sansFamily,
      fontFamilyFallback: const <String>['Roboto', 'Helvetica Neue', 'Arial'],
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      textTheme: TextTheme(
        displaySmall: baseText.copyWith(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.8),
        headlineMedium: baseText.copyWith(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6),
        headlineSmall: baseText.copyWith(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.3),
        titleLarge: baseText.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        titleMedium: baseText.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
        bodyLarge: baseText.copyWith(fontSize: 15),
        bodyMedium: baseText.copyWith(fontSize: 13.5),
        bodySmall: baseText.copyWith(fontSize: 12, color: p.inkSoft),
        labelLarge: baseText.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: p.isBrutalist ? 1.2 : 0.2,
        ),
        labelSmall: baseText.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: p.isBrutalist ? 1.6 : 1.1,
          color: p.inkSoft,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: p.ink,
        titleTextStyle: baseText.copyWith(fontSize: 20, fontWeight: FontWeight.w800),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 22),
          side: BorderSide(color: p.hairline, width: p.isBrutalist ? 2 : 1),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.hairline, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.isBrutalist ? p.card : p.backgroundAlt,
        hintStyle: baseText.copyWith(color: p.inkSoft),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 16),
          borderSide: BorderSide(color: p.isBrutalist ? p.ink : Colors.transparent, width: p.isBrutalist ? 2 : 0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 16),
          borderSide: BorderSide(color: p.isBrutalist ? p.ink : p.hairline, width: p.isBrutalist ? 2 : 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 16),
          borderSide: BorderSide(color: p.accent, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 16),
          borderSide: BorderSide(color: p.negative, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 16),
          borderSide: BorderSide(color: p.negative, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.isBrutalist ? p.ink : p.accent,
          foregroundColor: p.isBrutalist ? p.accentGradient : Colors.white,
          minimumSize: const Size(48, 52),
          elevation: 0,
          textStyle: baseText.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: 14,
            letterSpacing: p.isBrutalist ? 1.4 : 0.2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 18),
            side: p.isBrutalist ? BorderSide(color: p.ink, width: 2) : BorderSide.none,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: p.isBrutalist ? p.ink : p.hairline, width: p.isBrutalist ? 2 : 1),
          textStyle: baseText.copyWith(fontWeight: FontWeight.w700, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 16),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          minimumSize: const Size(48, 44),
          textStyle: baseText.copyWith(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.isBrutalist ? p.backgroundAlt : p.backgroundAlt,
        selectedColor: p.isBrutalist ? p.accentGradient : p.accent,
        labelStyle: baseText.copyWith(fontWeight: FontWeight.w700, fontSize: 12),
        secondaryLabelStyle: baseText.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: 12,
          color: p.isBrutalist ? p.ink : Colors.white,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 30),
          side: BorderSide(color: p.isBrutalist ? p.ink : p.hairline, width: p.isBrutalist ? 2 : 1),
        ),
        showCheckmark: false,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: p.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(p.isBrutalist ? 0 : 28),
          ),
          side: p.isBrutalist ? BorderSide(color: p.ink, width: 2) : BorderSide.none,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 26),
          side: BorderSide(color: p.isBrutalist ? p.ink : p.hairline, width: p.isBrutalist ? 3 : 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.isBrutalist ? p.ink : p.ink,
        contentTextStyle: baseText.copyWith(color: p.isBrutalist ? p.accentGradient : Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.isBrutalist ? 0 : 14),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.accent,
        inactiveTrackColor: p.hairline,
        thumbColor: p.isBrutalist ? p.ink : p.accent,
        overlayColor: p.accent.withValues(alpha: 0.16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Colors.white : p.inkSoft,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p.accent : p.backgroundAlt,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (_) => p.isBrutalist ? p.ink : Colors.transparent,
        ),
      ),
      listTileTheme: ListTileThemeData(iconColor: p.inkSoft, textColor: p.ink),
    );
  }
}
