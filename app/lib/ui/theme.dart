import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// The one ThemeData for the shell, viewer, and dialogs. Onboarding keeps its
/// own tuned ThemeData but reads the same tokens.
SystemUiOverlayStyle orbitOverlayStyle({required bool dark}) =>
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor:
          dark ? const Color(0xFF0F1115) : const Color(0xFFFFFFFF),
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    );

ThemeData orbitTheme({bool dark = false}) {
  setOrbitDarkMode(dark);
  final brightness = dark ? Brightness.dark : Brightness.light;
  final base = ColorScheme.fromSeed(
    seedColor: OrbitColors.accent,
    brightness: brightness,
  );
  final scheme = base.copyWith(
    primary: OrbitColors.accent,
    onPrimary: OrbitColors.onAccent,
    primaryContainer: OrbitColors.accentSoft,
    onPrimaryContainer: OrbitColors.textPrimary,
    secondary: OrbitColors.accent,
    onSecondary: OrbitColors.onAccent,
    secondaryContainer: OrbitColors.accentSoft,
    onSecondaryContainer: OrbitColors.textPrimary,
    surface: OrbitColors.background,
    onSurface: OrbitColors.textPrimary,
    surfaceContainerHighest: OrbitColors.surface,
    onSurfaceVariant: OrbitColors.textSecondary,
    error: OrbitColors.danger,
    onError: OrbitColors.onAccent,
    outline: OrbitColors.hairline,
    outlineVariant: OrbitColors.hairline,
  );

  final textTheme = TextTheme(
    displaySmall: TextStyle(
      fontSize: 30,
      height: 1.15,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: OrbitColors.textPrimary,
    ),
    headlineSmall: TextStyle(
      fontSize: 22,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
      color: OrbitColors.textPrimary,
    ),
    titleLarge: TextStyle(
      fontSize: 20,
      height: 1.3,
      fontWeight: FontWeight.w700,
      color: OrbitColors.textPrimary,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      height: 1.35,
      fontWeight: FontWeight.w600,
      color: OrbitColors.textPrimary,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      height: 1.35,
      fontWeight: FontWeight.w600,
      color: OrbitColors.textPrimary,
    ),
    bodyLarge: TextStyle(
      fontSize: 14,
      height: 1.5,
      color: OrbitColors.textPrimary,
    ),
    bodyMedium: TextStyle(
      fontSize: 14,
      height: 1.45,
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
      fontWeight: FontWeight.w600,
      color: OrbitColors.textSecondary,
    ),
    labelSmall: TextStyle(
      fontSize: 11,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: OrbitColors.textSecondary,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    textTheme: textTheme,
    primaryColor: OrbitColors.accent,
    scaffoldBackgroundColor: OrbitColors.background,
    canvasColor: OrbitColors.background,
    iconTheme: IconThemeData(color: OrbitColors.textPrimary),
    splashFactory: InkRipple.splashFactory,
    splashColor: OrbitColors.accent.withOpacity(0.08),
    highlightColor: OrbitColors.accent.withOpacity(0.06),
    hoverColor: OrbitColors.accent.withOpacity(0.04),
    appBarTheme: AppBarTheme(
      backgroundColor: OrbitColors.background,
      foregroundColor: OrbitColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      systemOverlayStyle: orbitOverlayStyle(dark: dark),
      titleTextStyle: TextStyle(
        fontSize: 20,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: OrbitColors.textPrimary,
      ),
      iconTheme: IconThemeData(color: OrbitColors.textPrimary),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      backgroundColor: OrbitColors.background,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      indicatorColor: OrbitColors.accent.withOpacity(0.12),
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(OrbitRadii.full)),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          height: 1.2,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? OrbitColors.accent : OrbitColors.textSecondary,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? OrbitColors.accent
              : OrbitColors.textSecondary,
        );
      }),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: OrbitColors.textPrimary,
        disabledForegroundColor: OrbitColors.textSecondary,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        backgroundColor: OrbitColors.accent,
        foregroundColor: OrbitColors.onAccent,
        disabledBackgroundColor: OrbitColors.surface,
        disabledForegroundColor: OrbitColors.textSecondary,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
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
          borderRadius: BorderRadius.circular(OrbitRadii.small),
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: OrbitColors.accent,
      foregroundColor: OrbitColors.onAccent,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      extendedIconLabelSpacing: 8,
      extendedPadding: const EdgeInsets.symmetric(horizontal: 20),
      extendedTextStyle: const TextStyle(
        fontSize: 15,
        height: 1.2,
        fontWeight: FontWeight.w600,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(OrbitRadii.medium)),
      ),
    ),
    cardTheme: CardTheme(
      color: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius:
            const BorderRadius.all(Radius.circular(OrbitRadii.medium)),
        side: BorderSide(color: OrbitColors.hairline),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: OrbitColors.hairline,
      thickness: 1,
      space: 1,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: OrbitColors.textSecondary,
      textColor: OrbitColors.textPrimary,
      contentPadding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
      minVerticalPadding: OrbitSpacing.three,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: OrbitColors.surface,
      selectedColor: OrbitColors.accent.withOpacity(0.12),
      disabledColor: OrbitColors.surface,
      side: BorderSide(color: OrbitColors.hairline),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.full),
      ),
      labelStyle: TextStyle(
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: OrbitColors.textPrimary,
      ),
      secondaryLabelStyle: TextStyle(
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: OrbitColors.accent,
      ),
      checkmarkColor: OrbitColors.accent,
      showCheckmark: false,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      elevation: 0,
      pressElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OrbitColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: TextStyle(color: OrbitColors.textSecondary),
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
    popupMenuTheme: PopupMenuThemeData(
      color: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius:
            const BorderRadius.all(Radius.circular(OrbitRadii.medium)),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      textStyle: TextStyle(fontSize: 14, color: OrbitColors.textPrimary),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.large),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textPrimary,
      ),
      contentTextStyle: TextStyle(
        fontSize: 14,
        height: 1.5,
        color: OrbitColors.textSecondary,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: OrbitColors.surfaceRaised,
      modalBackgroundColor: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: OrbitColors.hairline,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.large),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: dark ? const Color(0xFFE3E6EC) : const Color(0xFF2A2A33),
      contentTextStyle: TextStyle(
        fontSize: 14,
        color: dark ? const Color(0xFF14171C) : Colors.white,
      ),
      actionTextColor: dark ? const Color(0xFF1A4FBF) : const Color(0xFFB7C4FF),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
      ),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: OrbitColors.accent,
      inactiveTrackColor: OrbitColors.hairline,
      thumbColor: OrbitColors.accent,
      overlayColor: OrbitColors.accent.withOpacity(0.12),
      trackHeight: 3,
      valueIndicatorColor: OrbitColors.textPrimary,
      valueIndicatorTextStyle: const TextStyle(color: Colors.white),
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
