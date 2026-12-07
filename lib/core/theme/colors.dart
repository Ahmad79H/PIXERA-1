import 'package:flutter/material.dart';

/// Palette tokens exactly as specified in the design contract.
class AppPalette {
  const AppPalette({
    required this.background,
    required this.backgroundAlt,
    required this.ink,
    required this.inkSoft,
    required this.accent,
    required this.accentGradient,
    required this.accentDeep,
    required this.positive,
    required this.negative,
    required this.warning,
    required this.card,
    required this.hairline,
    required this.isBrutalist,
  });

  final Color background;
  final Color backgroundAlt;
  final Color ink;
  final Color inkSoft;
  final Color accent;
  final Color accentGradient;
  final Color accentDeep;
  final Color positive;
  final Color negative;
  final Color warning;
  final Color card;
  final Color hairline;
  final bool isBrutalist;

  static const AppPalette light = AppPalette(
    background: Color(0xFFF4F7FC),
    backgroundAlt: Color(0xFFE9EFF8),
    ink: Color(0xFF172033),
    inkSoft: Color(0xFF7C879B),
    accent: Color(0xFF3985FF),
    accentGradient: Color(0xFF8EC5FF),
    accentDeep: Color(0xFF315CEB),
    positive: Color(0xFF28B463),
    negative: Color(0xFFE5484D),
    warning: Color(0xFFE68A00),
    card: Color(0xFFFFFFFF),
    hairline: Color(0x1A172033),
    isBrutalist: false,
  );

  static const AppPalette dark = AppPalette(
    background: Color(0xFF090A0D),
    backgroundAlt: Color(0xFF13151A),
    ink: Color(0xFFF7F8FA),
    inkSoft: Color(0xFFA3AAB8),
    accent: Color(0xFF30D158),
    accentGradient: Color(0xFF30D158),
    accentDeep: Color(0xFF24A845),
    positive: Color(0xFF30D158),
    negative: Color(0xFFFF453A),
    warning: Color(0xFFFF9F0A),
    card: Color(0xFF14171D),
    hairline: Color(0x1FFFFFFF),
    isBrutalist: false,
  );

  static const AppPalette brutalist = AppPalette(
    background: Color(0xFFF6F2E9),
    backgroundAlt: Color(0xFFEBE2D0),
    ink: Color(0xFF0A0A0A),
    inkSoft: Color(0xFF4A4A4A),
    accent: Color(0xFF1649FF),
    accentGradient: Color(0xFFFFE600),
    accentDeep: Color(0xFF1649FF),
    positive: Color(0xFF0D8A3E),
    negative: Color(0xFFF0281E),
    warning: Color(0xFFE68A00),
    card: Color(0xFFFFFCF5),
    hairline: Color(0xFF0A0A0A),
    isBrutalist: true,
  );
}

/// Theme mode enum persisted in shared_preferences.
enum AppThemeMode {
  light('Light'),
  dark('Dark'),
  brutalist('Brutalist'),
  system('Auto');

  const AppThemeMode(this.label);

  final String label;

  static AppThemeMode fromRaw(String? raw) {
    return AppThemeMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => AppThemeMode.system,
    );
  }
}

/// Inherited access to the active palette from any widget.
class AppPaletteScope extends InheritedWidget {
  const AppPaletteScope({super.key, required this.palette, required super.child});

  final AppPalette palette;

  static AppPalette of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppPaletteScope>();
    return scope?.palette ?? AppPalette.light;
  }

  @override
  bool updateShouldNotify(AppPaletteScope oldWidget) => oldWidget.palette != palette;
}

extension PaletteContext on BuildContext {
  AppPalette get palette => AppPaletteScope.of(this);
}
