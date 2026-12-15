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
    required this.danger,
    required this.success,
    required this.warning,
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
  final Color danger;
  final Color success;
  final Color warning;
}

const _lightPalette = _OrbitPalette(
  background: Color(0xFFFFFFFF),
  surface: Color(0xFFF6F6F8),
  surfaceRaised: Color(0xFFFFFFFF),
  hairline: Color(0xFFE4E4EA),
  textPrimary: Color(0xFF111114),
  textSecondary: Color(0xFF5C5C66),
  accent: Color(0xFF3D5AFE),
  onAccent: Color(0xFFFFFFFF),
  accentSoft: Color(0xFFEEF1FF),
  danger: Color(0xFFC5221F),
  success: Color(0xFF1B7F3B),
  warning: Color(0xFF8A5300),
);

const _darkPalette = _OrbitPalette(
  background: Color(0xFF0F1115),
  surface: Color(0xFF171A20),
  surfaceRaised: Color(0xFF1D2129),
  hairline: Color(0xFF2C313B),
  textPrimary: Color(0xFFF1F3F6),
  textSecondary: Color(0xFFA4AAB6),
  accent: Color(0xFF8AB4F8),
  onAccent: Color(0xFF0B1A33),
  accentSoft: Color(0xFF1A2740),
  danger: Color(0xFFF28B82),
  success: Color(0xFF81C995),
  warning: Color(0xFFFDD663),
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
  static Color get danger => _p.danger;
  static Color get success => _p.success;
  static Color get warning => _p.warning;
}

abstract final class OrbitRadii {
  static const small = 8.0;
  static const medium = 14.0;
  static const large = 20.0;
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
