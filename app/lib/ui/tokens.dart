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
    required this.accentEdge,
    required this.danger,
    required this.success,
    required this.warning,
    required this.heroStart,
    required this.heroMid,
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
  final Color accentEdge;
  final Color danger;
  final Color success;
  final Color warning;
  final Color heroStart;
  final Color heroMid;
  final Color heroEnd;
  final Color heroBorder;
}

// Palette pairs are tuned so body, secondary, accent, danger, success and
// warning text all clear WCAG AA (4.5:1) on every surface they sit on.
const _lightPalette = _OrbitPalette(
  background: Color(0xFFF3F4F6),
  surface: Color(0xFFEAECF0),
  surfaceRaised: Color(0xFFFFFFFF),
  hairline: Color(0xFFD8DDE5),
  textPrimary: Color(0xFF14171C),
  textSecondary: Color(0xFF5F6B7B),
  accent: Color(0xFF1F5AE0),
  onAccent: Color(0xFFFFFFFF),
  accentSoft: Color(0xFFE6EEFF),
  accentAlt: Color(0xFF3B82F6),
  accentEdge: Color(0xFF60A5FA),
  danger: Color(0xFFC81E1E),
  success: Color(0xFF0E7352),
  warning: Color(0xFFA14A07),
  heroStart: Color(0xFFF7F8FA),
  heroMid: Color(0xFFF2F4F7),
  heroEnd: Color(0xFFEDF1F6),
  heroBorder: Color(0xFFD8DDE5),
);

// Dark accent is bright enough to read on charcoal surfaces, so content on
// top of it switches to a deep navy instead of white.
const _darkPalette = _OrbitPalette(
  background: Color(0xFF111317),
  surface: Color(0xFF1A1D22),
  surfaceRaised: Color(0xFF20242A),
  hairline: Color(0xFF2C313A),
  textPrimary: Color(0xFFF3F5F8),
  textSecondary: Color(0xFF9AA3B2),
  accent: Color(0xFF4C8DFF),
  onAccent: Color(0xFF0A1220),
  accentSoft: Color(0xFF16243D),
  accentAlt: Color(0xFF6AA5FF),
  accentEdge: Color(0xFF8BB8FF),
  danger: Color(0xFFFF6B6B),
  success: Color(0xFF4CD08A),
  warning: Color(0xFFF5B84B),
  heroStart: Color(0xFF1E242E),
  heroMid: Color(0xFF1A1E25),
  heroEnd: Color(0xFF171A20),
  heroBorder: Color(0xFF2C313A),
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
  static Color get accentEdge => _p.accentEdge;
  static Color get danger => _p.danger;
  static Color get success => _p.success;
  static Color get warning => _p.warning;
  static Color get heroStart => _p.heroStart;
  static Color get heroMid => _p.heroMid;
  static Color get heroEnd => _p.heroEnd;
  static Color get heroBorder => _p.heroBorder;

  /// Flat blue accent for controls and progress fills. Kept as a gradient
  /// type so older callers stay compatible without adding color noise.
  static LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent, accentAlt],
      );

  /// Quiet neutral surface for hero and status panels.
  static LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [heroStart, heroEnd],
      );

  /// Raised content surface. Clean cards stay flat, not tinted.
  static LinearGradient get cardGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [surfaceRaised, surfaceRaised],
      );

  static Color get glassTint => isDark ? const Color(0xFF171A20) : Colors.white;
  static Color get glassBorder => isDark
      ? Colors.white.withOpacity(0.14)
      : const Color(0xFF101828).withOpacity(0.10);
  static Color get glassHighlight =>
      isDark ? Colors.white.withOpacity(0.20) : Colors.white.withOpacity(0.90);
}

abstract final class OrbitRadii {
  static const small = 10.0;
  static const medium = 14.0;
  static const large = 22.0;
  static const dialog = 24.0;
  static const xl = 26.0;
  static const sheet = 28.0;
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
