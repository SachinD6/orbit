import 'package:flutter/material.dart';

import '../ui/tokens.dart';

export '../ui/tokens.dart' show OrbitColors, OrbitRadii, OrbitSpacing;

ThemeData orbitOnboardingTheme() {
  final dark = OrbitColors.isDark;
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: OrbitColors.accent,
    onPrimary: OrbitColors.onAccent,
    secondary: OrbitColors.accent,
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
    textTheme: TextTheme(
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
        foregroundColor: OrbitColors.onAccent,
        disabledBackgroundColor: OrbitColors.surface,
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
        side: BorderSide(color: OrbitColors.hairline),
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
      labelStyle: TextStyle(color: OrbitColors.textSecondary),
      helperStyle: TextStyle(color: OrbitColors.textSecondary),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.danger, width: 1.5),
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
