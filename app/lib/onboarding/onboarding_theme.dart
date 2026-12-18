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
    splashColor: OrbitColors.accent.withOpacity(0.08),
    highlightColor: OrbitColors.accent.withOpacity(0.06),
    textTheme: TextTheme(
      displaySmall: TextStyle(
        fontSize: 36,
        height: 1.12,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
        color: OrbitColors.textPrimary,
      ),
      headlineSmall: TextStyle(
        fontSize: 26,
        height: 1.18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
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
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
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
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.accent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        borderSide: BorderSide(color: OrbitColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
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
      circularTrackColor: OrbitColors.hairline,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: OrbitColors.surfaceRaised,
      modalBackgroundColor: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: OrbitColors.textSecondary.withOpacity(0.42),
      dragHandleSize: const Size(36, 4),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.dialog),
        side: BorderSide(color: OrbitColors.hairline),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: dark ? const Color(0xFFE8EAEE) : const Color(0xFF1B1E24),
      contentTextStyle: TextStyle(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w500,
        color: dark ? const Color(0xFF15181D) : const Color(0xFFF3F5F8),
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
  );
}
