import 'package:flutter/material.dart';

import '../ui/tokens.dart';

export '../ui/tokens.dart' show OrbitColors, OrbitRadii, OrbitSpacing;

ThemeData orbitOnboardingTheme() {
  final dark = OrbitColors.isDark;
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: OrbitColors.accent,
    onPrimary: OrbitColors.onAccent,
    secondary: OrbitColors.accentAlt,
    onSecondary: OrbitColors.onAccent,
    surface: OrbitColors.background,
    onSurface: OrbitColors.textPrimary,
    onSurfaceVariant: OrbitColors.textSecondary,
    error: OrbitColors.danger,
    onError: OrbitColors.onAccent,
    outline: OrbitColors.hairline,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: OrbitColors.background,
    canvasColor: OrbitColors.background,
    splashColor: OrbitColors.accent.withOpacity(0.08),
    highlightColor: OrbitColors.accent.withOpacity(0.06),
    textTheme: TextTheme(
      displaySmall: TextStyle(
        fontSize: 36,
        height: 1.12,
        fontWeight: FontWeight.w900,
        letterSpacing: -1.1,
        color: OrbitColors.textPrimary,
      ),
      headlineSmall: TextStyle(
        fontSize: 27,
        height: 1.16,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.7,
        color: OrbitColors.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: OrbitColors.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 15,
        height: 1.45,
        color: OrbitColors.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: OrbitColors.textPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        height: 1.4,
        color: OrbitColors.textSecondary,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: OrbitColors.textPrimary,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textSecondary,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 58),
        backgroundColor: OrbitColors.accent,
        foregroundColor: OrbitColors.onAccent,
        disabledBackgroundColor: OrbitColors.surface,
        disabledForegroundColor: OrbitColors.textSecondary,
        elevation: 3,
        shadowColor: OrbitColors.accent.withOpacity(0.45),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.1,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 54),
        foregroundColor: OrbitColors.textPrimary,
        backgroundColor: OrbitColors.surfaceRaised,
        side: BorderSide(color: OrbitColors.hairline),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: OrbitColors.accent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        shape: const StadiumBorder(),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: OrbitColors.textPrimary,
        disabledForegroundColor: OrbitColors.textSecondary,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OrbitColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(color: OrbitColors.textSecondary),
      helperStyle: TextStyle(color: OrbitColors.textSecondary),
      hintStyle: TextStyle(color: OrbitColors.textSecondary),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium + 2),
        borderSide: BorderSide(color: OrbitColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium + 2),
        borderSide: BorderSide(color: OrbitColors.accent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium + 2),
        borderSide: BorderSide(color: OrbitColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium + 2),
        borderSide: BorderSide(color: OrbitColors.danger, width: 1.6),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: OrbitColors.accent,
      selectionColor: OrbitColors.accent.withOpacity(0.2),
      selectionHandleColor: OrbitColors.accent,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: OrbitColors.accent,
      linearTrackColor: OrbitColors.hairline,
    ),
  );
}
