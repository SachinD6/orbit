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

const _lightPalette = _OrbitPalette(
  background: Color(0xFFF2F4FC),
  surface: Color(0xFFE7ECFA),
  surfaceRaised: Color(0xFFFFFFFF),
  hairline: Color(0xFFD9E0F5),
  textPrimary: Color(0xFF111427),
  textSecondary: Color(0xFF5A6280),
  accent: Color(0xFF4F46E5),
  onAccent: Color(0xFFFFFFFF),
  accentSoft: Color(0xFFE7E8FF),
  accentAlt: Color(0xFF8B5CF6),
  accentEdge: Color(0xFFD946EF),
  danger: Color(0xFFC81E3A),
  success: Color(0xFF0C875F),
  warning: Color(0xFF9A5B00),
  heroStart: Color(0xFFDCE6FF),
  heroMid: Color(0xFFEDE3FF),
  heroEnd: Color(0xFFDDF3FF),
  heroBorder: Color(0xFFC7D3FF),
);

const _darkPalette = _OrbitPalette(
  background: Color(0xFF070812),
  surface: Color(0xFF111422),
  surfaceRaised: Color(0xFF171C30),
  hairline: Color(0xFF293254),
  textPrimary: Color(0xFFF4F6FF),
  textSecondary: Color(0xFFA6B0CC),
  accent: Color(0xFF9AAAFF),
  onAccent: Color(0xFF070812),
  accentSoft: Color(0xFF202A58),
  accentAlt: Color(0xFFC4A1FF),
  accentEdge: Color(0xFF5EE7F7),
  danger: Color(0xFFFF7A85),
  success: Color(0xFF5CE6B5),
  warning: Color(0xFFFCD34D),
  heroStart: Color(0xFF111B4D),
  heroMid: Color(0xFF2B1763),
  heroEnd: Color(0xFF0A2D4D),
  heroBorder: Color(0xFF39488F),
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

  /// Brand gradient used for primary badges, progress fills and accents.
  static LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent, accentAlt, accentEdge],
        stops: const [0.0, 0.58, 1.0],
      );

  /// Quiet aurora gradient behind hero surfaces.
  static LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [heroStart, heroMid, heroEnd],
        stops: const [0.0, 0.52, 1.0],
      );

  /// Subtle glass sheen for raised cards. No blur or per-frame allocation.
  static LinearGradient get cardGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          surfaceRaised,
          Color.lerp(surfaceRaised, accentAlt, isDark ? 0.10 : 0.035)!,
        ],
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
