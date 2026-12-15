import 'package:flutter/material.dart';

/// Dark tokens from docs/DESIGN_SYSTEM.md. Orbit is dark only.
abstract final class OrbitColors {
  static const background = Color(0xFF000000);
  static const surface = Color(0xFF0B0B0D);
  static const surfaceRaised = Color(0xFF141418);
  static const hairline = Color(0xFF1F1F25);
  static const textPrimary = Color(0xFFF2F2F5);
  static const textSecondary = Color(0xFF9A9AA5);
  static const accent = Color(0xFF6C8CFF);
  static const danger = Color(0xFFFF6B6B);
  static const success = Color(0xFF4ADE80);
  static const warning = Color(0xFFFBBF24);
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
