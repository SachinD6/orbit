import 'package:flutter/material.dart';

class _OrbitPalette {
  const _OrbitPalette({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.hairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.accentAlt,
    required this.danger,
    required this.success,
    required this.warning,
    required this.heroStart,
    required this.heroEnd,
    required this.heroBorder,
  });

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color hairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color accentAlt;
  final Color danger;
  final Color success;
  final Color warning;
  final Color heroStart;
  final Color heroEnd;
  final Color heroBorder;
}

const _lightPalette = _OrbitPalette(
  background: Color(0xFFF3F5FC),
  surface: Color(0xFFE9EDF8),
  surfaceRaised: Color(0xFFFFFFFF),
  hairline: Color(0xFFDDE2F0),
  textPrimary: Color(0xFF131528),
  textSecondary: Color(0xFF5A6079),
  accent: Color(0xFF4F46E5),
  onAccent: Color(0xFFFFFFFF),
  accentSoft: Color(0xFFE7E7FF),
  accentAlt: Color(0xFF8B5CF6),
  danger: Color(0xFFC81E3A),
  success: Color(0xFF0C875F),
  warning: Color(0xFF9A5B00),
  heroStart: Color(0xFFE4E7FF),
  heroEnd: Color(0xFFF2E7FF),
  heroBorder: Color(0xFFD1D6FF),
);

const _darkPalette = _OrbitPalette(
  background: Color(0xFF0A0C15),
  surface: Color(0xFF151929),
  surfaceRaised: Color(0xFF1C2133),
  hairline: Color(0xFF2B3249),
  textPrimary: Color(0xFFF2F4FB),
  textSecondary: Color(0xFFA7AFC8),
  accent: Color(0xFF9CA8FF),
  onAccent: Color(0xFF0A0F2E),
  accentSoft: Color(0xFF232B55),
  accentAlt: Color(0xFFC8B6FF),
  danger: Color(0xFFFF8F86),
  success: Color(0xFF6BE3AE),
  warning: Color(0xFFFCD34D),
  heroStart: Color(0xFF1B2350),
  heroEnd: Color(0xFF2A2154),
  heroBorder: Color(0xFF39417A),
);

bool _orbitDark = false;

bool get orbitDarkMode => _orbitDark;

/// Sets the palette read by [OrbitColors]. Call before building ThemeData
/// and rebuild widgets that depend on Theme so they pick up the new colors.
void setOrbitDarkMode(bool dark) {
  _orbitDark = dark;
}

/// Semantic colors. Light is the default; dark tokens use the same names.
abstract final class OrbitColors {
  static bool get isDark => _orbitDark;
  static _OrbitPalette get _p => _orbitDark ? _darkPalette : _lightPalette;

  static Color get background => _p.background;
  static Color get surface => _p.surface;
  static Color get surfaceRaised => _p.surfaceRaised;
  static Color get hairline => _p.hairline;
  static Color get textPrimary => _p.textPrimary;
  static Color get textSecondary => _p.textSecondary;
  static Color get accent => _p.accent;
  static Color get onAccent => _p.onAccent;
  static Color get accentSoft => _p.accentSoft;
  static Color get accentAlt => _p.accentAlt;
  static Color get danger => _p.danger;
  static Color get success => _p.success;
  static Color get warning => _p.warning;
  static Color get heroStart => _p.heroStart;
  static Color get heroEnd => _p.heroEnd;
  static Color get heroBorder => _p.heroBorder;

  /// Brand gradient used for primary badges and accents.
  static LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent, accentAlt],
      );

  /// Quiet tinted gradient behind hero surfaces.
  static LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [heroStart, heroEnd],
      );
}

abstract final class OrbitRadii {
  static const small = 10.0;
  static const medium = 16.0;
  static const large = 24.0;
  static const xl = 30.0;
  static const full = 999.0;
}

abstract final class OrbitSpacing {
  static const one = 4.0;
  static const two = 8.0;
  static const three = 12.0;
  static const four = 16.0;
  static const six = 24.0;
  static const eight = 32.0;
  static const twelve = 48.0;
}

/// 180ms is the shared fade and press timing.
Duration orbitFade(BuildContext context) =>
    MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);
