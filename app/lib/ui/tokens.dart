import 'package:flutter/material.dart';

/// Light tokens from docs/DESIGN_SYSTEM.md. Orbit uses one calm light palette.
abstract final class OrbitColors {
  static const background = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF6F6F8);
  static const surfaceRaised = Color(0xFFFFFFFF);
  static const hairline = Color(0xFFE4E4EA);
  static const textPrimary = Color(0xFF111114);
  static const textSecondary = Color(0xFF5C5C66);
  static const accent = Color(0xFF3D5AFE);
  static const onAccent = Color(0xFFFFFFFF);
  static const danger = Color(0xFFC5221F);
  static const success = Color(0xFF1B7F3B);
  static const warning = Color(0xFF8A5300);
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
