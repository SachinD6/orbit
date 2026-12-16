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
          dark ? const Color(0xFF0A0C15) : const Color(0xFFF3F5FC),
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    );

ThemeData? _lightThemeCache;
ThemeData? _darkThemeCache;

/// Returns the cached theme for [dark]. Building ThemeData runs
/// ColorScheme.fromSeed and allocates dozens of sub-themes, so rebuilding it
/// on every app frame is wasted work and changes Theme identity needlessly.
ThemeData orbitTheme({bool dark = false}) {
  setOrbitDarkMode(dark);
  if (dark) {
    return _darkThemeCache ??= _buildOrbitTheme(dark: true);
  }
  return _lightThemeCache ??= _buildOrbitTheme(dark: false);
}

ThemeData _buildOrbitTheme({required bool dark}) {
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
    secondary: OrbitColors.accentAlt,
    onSecondary: OrbitColors.onAccent,
    secondaryContainer: OrbitColors.accentSoft,
    onSecondaryContainer: OrbitColors.textPrimary,
    tertiary: OrbitColors.accentAlt,
    onTertiary: OrbitColors.onAccent,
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
      fontSize: 34,
      height: 1.08,
      fontWeight: FontWeight.w900,
      letterSpacing: -1.1,
      color: OrbitColors.textPrimary,
    ),
    headlineSmall: TextStyle(
      fontSize: 26,
      height: 1.16,
      fontWeight: FontWeight.w900,
      letterSpacing: -0.7,
      color: OrbitColors.textPrimary,
    ),
    titleLarge: TextStyle(
      fontSize: 22,
      height: 1.22,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.4,
      color: OrbitColors.textPrimary,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      height: 1.35,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.1,
      color: OrbitColors.textPrimary,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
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
    labelSmall: TextStyle(
      fontSize: 11,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.2,
      color: OrbitColors.textSecondary,
    ),
  );

  final snackBackground =
      dark ? const Color(0xFFE8EBF5) : const Color(0xFF1B1D2C);
  final snackForeground =
      dark ? const Color(0xFF121424) : const Color(0xFFF6F7FC);
  final snackAction = dark ? const Color(0xFF4338CA) : const Color(0xFFC7D2FE);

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
        fontSize: 24,
        height: 1.2,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.6,
        color: OrbitColors.textPrimary,
      ),
      iconTheme: IconThemeData(color: OrbitColors.textPrimary),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      indicatorColor: OrbitColors.accentSoft,
      indicatorShape: const StadiumBorder(),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          height: 1.2,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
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
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Colors.transparent,
      elevation: 0,
      indicatorColor: OrbitColors.accentSoft,
      indicatorShape: const StadiumBorder(),
      useIndicator: true,
      minWidth: 76,
      selectedIconTheme: IconThemeData(color: OrbitColors.accent, size: 24),
      unselectedIconTheme:
          IconThemeData(color: OrbitColors.textSecondary, size: 24),
      selectedLabelTextStyle: TextStyle(
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w800,
        color: OrbitColors.accent,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: OrbitColors.textSecondary,
      ),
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
        minimumSize: const Size(0, 52),
        backgroundColor: OrbitColors.accent,
        foregroundColor: OrbitColors.onAccent,
        disabledBackgroundColor: OrbitColors.surface,
        disabledForegroundColor: OrbitColors.textSecondary,
        elevation: 2,
        shadowColor: OrbitColors.accent.withOpacity(0.42),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.1,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        foregroundColor: OrbitColors.textPrimary,
        backgroundColor: OrbitColors.surfaceRaised,
        side: BorderSide(color: OrbitColors.hairline),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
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
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: OrbitColors.accent,
      foregroundColor: OrbitColors.onAccent,
      elevation: 6,
      focusElevation: 6,
      hoverElevation: 8,
      highlightElevation: 3,
      extendedIconLabelSpacing: 8,
      extendedPadding: const EdgeInsets.symmetric(horizontal: 24),
      extendedTextStyle: const TextStyle(
        fontSize: 15,
        height: 1.2,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.1,
      ),
      shape: const StadiumBorder(),
    ),
    cardTheme: CardTheme(
      color: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(OrbitRadii.large)),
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
      backgroundColor: OrbitColors.surfaceRaised,
      selectedColor: OrbitColors.accent,
      disabledColor: OrbitColors.surface,
      side: BorderSide(color: OrbitColors.hairline),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? OrbitColors.onAccent
              : OrbitColors.textPrimary,
        ),
      ),
      secondaryLabelStyle: TextStyle(
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: OrbitColors.onAccent,
      ),
      checkmarkColor: OrbitColors.onAccent,
      showCheckmark: false,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      elevation: 0,
      pressElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OrbitColors.surfaceRaised,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: TextStyle(color: OrbitColors.textSecondary),
      labelStyle: TextStyle(color: OrbitColors.textSecondary),
      helperStyle: TextStyle(color: OrbitColors.textSecondary),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: OrbitColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: OrbitColors.accent, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: OrbitColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: OrbitColors.danger, width: 1.8),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(OrbitRadii.large)),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      textStyle: TextStyle(fontSize: 14, color: OrbitColors.textPrimary),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.xl + 2),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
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
          top: Radius.circular(OrbitRadii.xl),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: snackBackground,
      contentTextStyle: TextStyle(fontSize: 14, color: snackForeground),
      actionTextColor: snackAction,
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
      overlayColor: OrbitColors.accent.withOpacity(0.14),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      valueIndicatorColor: OrbitColors.accent,
      valueIndicatorTextStyle: TextStyle(
        color: OrbitColors.onAccent,
        fontWeight: FontWeight.w700,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? OrbitColors.onAccent
            : OrbitColors.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? OrbitColors.accent
            : OrbitColors.surface,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : OrbitColors.hairline,
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: snackBackground,
        borderRadius: BorderRadius.circular(OrbitRadii.small),
      ),
      textStyle: TextStyle(fontSize: 12, color: snackForeground),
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
