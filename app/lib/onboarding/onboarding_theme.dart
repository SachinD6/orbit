import 'package:flutter/material.dart';

/// Dark tokens from docs/DESIGN_SYSTEM.md. Onboarding is dark only.
abstract final class OrbitColors {
  static const background = Color(0xFF000000);
  static const surface = Color(0xFF0B0B0D);
  static const surfaceRaised = Color(0xFF141418);
  static const hairline = Color(0xFF1F1F25);
  static const textPrimary = Color(0xFFF2F2F5);
  static const textSecondary = Color(0xFF9A9AA5);
  static const accent = Color(0xFF6C8CFF);
  static const danger = Color(0xFFFF6B6B);
  static const warning = Color(0xFFFBBF24);
}

abstract final class OrbitRadii {
  static const small = 8.0;
  static const medium = 14.0;
  static const large = 20.0;
}

ThemeData orbitOnboardingTheme() {
  const scheme = ColorScheme.dark(
    primary: OrbitColors.accent,
    onPrimary: OrbitColors.background,
    secondary: OrbitColors.accent,
    onSecondary: OrbitColors.background,
    surface: OrbitColors.surface,
    onSurface: OrbitColors.textPrimary,
    onSurfaceVariant: OrbitColors.textSecondary,
    error: OrbitColors.danger,
    onError: OrbitColors.background,
    outline: OrbitColors.hairline,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: OrbitColors.background,
    canvasColor: OrbitColors.background,
    textTheme: const TextTheme(
      displaySmall: TextStyle(
        fontSize: 28,
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textPrimary,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: OrbitColors.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.4,
        color: OrbitColors.textPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.4,
        color: OrbitColors.textSecondary,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textPrimary,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.3,
        color: OrbitColors.textSecondary,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 56),
        backgroundColor: OrbitColors.accent,
        foregroundColor: OrbitColors.background,
        disabledBackgroundColor: OrbitColors.surfaceRaised,
        disabledForegroundColor: OrbitColors.textSecondary,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: OrbitColors.textPrimary,
        side: const BorderSide(color: OrbitColors.hairline),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: OrbitColors.accent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OrbitRadii.medium),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OrbitColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: const TextStyle(color: OrbitColors.textSecondary),
      helperStyle: const TextStyle(color: OrbitColors.textSecondary),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: const BorderSide(color: OrbitColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: const BorderSide(color: OrbitColors.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: const BorderSide(color: OrbitColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: const BorderSide(color: OrbitColors.danger, width: 1.5),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: OrbitColors.accent,
      selectionColor: Color(0x556C8CFF),
      selectionHandleColor: OrbitColors.accent,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: OrbitColors.accent,
      linearTrackColor: OrbitColors.hairline,
    ),
  );
}
