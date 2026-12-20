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
    required this.toastBackground,
    required this.toastForeground,
    required this.toastAction,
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
  final Color toastBackground;
  final Color toastForeground;
  final Color toastAction;
}

// Palette pairs are tuned so body, secondary, accent, danger, success and
// warning text all clear WCAG AA (4.5:1) on every surface they sit on.
const _lightPalette = _OrbitPalette(
  background: Color(0xFFF5F6F8),
  surface: Color(0xFFECEEF2),
  surfaceRaised: Color(0xFFFFFFFF),
  hairline: Color(0xFFDCE1E8),
  textPrimary: Color(0xFF111820),
  textSecondary: Color(0xFF5C6B7B),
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
  toastBackground: Color(0xFF1F2933),
  toastForeground: Color(0xFFFFFFFF),
  toastAction: Color(0xFF8CC7FF),
);

// Dark surfaces follow Telegram's deep navy palette. The accent is bright
// enough to read on every dark surface, so content on top switches to a deep
// navy instead of white.
const _darkPalette = _OrbitPalette(
  background: Color(0xFF0E1621),
  surface: Color(0xFF17212B),
  surfaceRaised: Color(0xFF1E2A38),
  hairline: Color(0xFF2B3948),
  textPrimary: Color(0xFFF5F7FA),
  textSecondary: Color(0xFF9AA6B4),
  accent: Color(0xFF4C9AFF),
  onAccent: Color(0xFF07131F),
  accentSoft: Color(0xFF122A44),
  accentAlt: Color(0xFF6AB2FF),
  accentEdge: Color(0xFF8CC7FF),
  danger: Color(0xFFFF6B6B),
  success: Color(0xFF4CD08A),
  warning: Color(0xFFF5B84B),
  heroStart: Color(0xFF1E2E40),
  heroMid: Color(0xFF1B2938),
  heroEnd: Color(0xFF172330),
  heroBorder: Color(0xFF2B3948),
  toastBackground: Color(0xFF263645),
  toastForeground: Color(0xFFF5F7FA),
  toastAction: Color(0xFF7CC0FF),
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
  static Color get toastBackground => _p.toastBackground;
  static Color get toastForeground => _p.toastForeground;
  static Color get toastAction => _p.toastAction;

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

  static Color get glassTint =>
      isDark ? const Color(0xFF1E2A38) : Colors.white;
  static Color get glassBorder => isDark
      ? Colors.white.withOpacity(0.10)
      : const Color(0xFF101828).withOpacity(0.08);
  static Color get glassHighlight =>
      isDark ? Colors.white.withOpacity(0.16) : Colors.white.withOpacity(0.90);
}

abstract final class OrbitRadii {
  static const small = 10.0;
  static const medium = 12.0;
  static const large = 16.0;
  static const dialog = 16.0;
  static const xl = 22.0;
  static const sheet = 20.0;
  static const tile = 12.0;
  static const toast = 14.0;
  static const nav = 24.0;
  static const full = 999.0;
}

abstract final class OrbitSpacing {
  static const one = 4.0;
  static const two = 8.0;
  static const three = 12.0;
  static const four = 16.0;
  static const five = 20.0;
  static const six = 24.0;
  static const eight = 32.0;
  static const twelve = 48.0;
  static const page = 16.0;
  static const row = 12.0;
  static const section = 20.0;
}

/// 180ms is the shared fade and press timing.
Duration orbitFade(BuildContext context) =>
    MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);
