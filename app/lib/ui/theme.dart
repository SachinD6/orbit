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
          dark ? const Color(0xFF131314) : const Color(0xFFFFFFFF),
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    );

/// Subtle fade-through and slide used for every push and pop. Incoming pages
/// fade in over a short horizontal slide while the page underneath eases
/// back. Reduced motion drops the transition completely.
class OrbitPageTransitionsBuilder extends PageTransitionsBuilder {
  const OrbitPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return FadeTransition(
      opacity: animation.drive(
        CurveTween(
          curve: const Interval(0.12, 1, curve: Curves.easeOut),
        ),
      ),
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(
            begin: const Offset(0.035, 0),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)),
        ),
        child: SlideTransition(
          position: secondaryAnimation.drive(
            Tween<Offset>(
              begin: Offset.zero,
              end: const Offset(-0.012, 0),
            ).chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Material route with Orbit's faster timings. Zero duration when the system
/// asks for reduced motion so both the visuals and test clocks settle at once.
class OrbitPageRoute<T> extends MaterialPageRoute<T> {
  OrbitPageRoute({required super.builder, super.settings});

  bool _reduceMotion = false;

  @override
  void install() {
    final context = navigator?.context;
    _reduceMotion = context != null && MediaQuery.of(context).disableAnimations;
    super.install();
  }

  @override
  Duration get transitionDuration =>
      _reduceMotion ? Duration.zero : const Duration(milliseconds: 260);

  @override
  Duration get reverseTransitionDuration =>
      _reduceMotion ? Duration.zero : const Duration(milliseconds: 200);
}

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
    surfaceContainerLowest: OrbitColors.background,
    surfaceContainerLow: OrbitColors.surface,
    surfaceContainer: OrbitColors.surface,
    surfaceContainerHigh: OrbitColors.surfaceRaised,
    surfaceContainerHighest: OrbitColors.surfaceRaised,
    onSurfaceVariant: OrbitColors.textSecondary,
    inverseSurface: OrbitColors.toastBackground,
    onInverseSurface: OrbitColors.toastForeground,
    inversePrimary: OrbitColors.toastAction,
    error: OrbitColors.danger,
    onError: OrbitColors.onAccent,
    outline: OrbitColors.hairline,
    outlineVariant: OrbitColors.hairline,
  );

  final textTheme = TextTheme(
    displaySmall: TextStyle(
      fontSize: 28,
      height: 1.14,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: OrbitColors.textPrimary,
    ),
    headlineSmall: TextStyle(
      fontSize: 22,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: OrbitColors.textPrimary,
    ),
    titleLarge: TextStyle(
      fontSize: 18,
      height: 1.28,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
      color: OrbitColors.textPrimary,
    ),
    titleMedium: TextStyle(
      fontSize: 15.5,
      height: 1.32,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      color: OrbitColors.textPrimary,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      height: 1.32,
      fontWeight: FontWeight.w600,
      color: OrbitColors.textPrimary,
    ),
    bodyLarge: TextStyle(
      fontSize: 15,
      height: 1.42,
      color: OrbitColors.textPrimary,
    ),
    bodyMedium: TextStyle(
      fontSize: 14,
      height: 1.42,
      color: OrbitColors.textPrimary,
    ),
    bodySmall: TextStyle(
      fontSize: 12.5,
      height: 1.38,
      color: OrbitColors.textSecondary,
    ),
    labelLarge: TextStyle(
      fontSize: 14,
      height: 1.25,
      fontWeight: FontWeight.w600,
      color: OrbitColors.textPrimary,
    ),
    labelMedium: TextStyle(
      fontSize: 12,
      height: 1.25,
      fontWeight: FontWeight.w600,
      color: OrbitColors.textSecondary,
    ),
    labelSmall: TextStyle(
      fontSize: 11,
      height: 1.25,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.7,
      color: OrbitColors.textSecondary,
    ),
  );

  final snackBackground = OrbitColors.toastBackground;
  final snackForeground = OrbitColors.toastForeground;
  final snackAction = OrbitColors.toastAction;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    textTheme: textTheme,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: OrbitPageTransitionsBuilder(),
        TargetPlatform.fuchsia: OrbitPageTransitionsBuilder(),
        TargetPlatform.iOS: OrbitPageTransitionsBuilder(),
        TargetPlatform.linux: OrbitPageTransitionsBuilder(),
        TargetPlatform.macOS: OrbitPageTransitionsBuilder(),
        TargetPlatform.windows: OrbitPageTransitionsBuilder(),
      },
    ),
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
      toolbarHeight: 56,
      systemOverlayStyle: orbitOverlayStyle(dark: dark),
      titleTextStyle: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: OrbitColors.textPrimary,
      ),
      iconTheme: IconThemeData(color: OrbitColors.textPrimary),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 64,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      indicatorColor: OrbitColors.accentSoft,
      indicatorShape: const StadiumBorder(),
      labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11.5,
          height: 1.2,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? OrbitColors.accent : OrbitColors.textSecondary,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          size: 23,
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
      labelType: NavigationRailLabelType.selected,
      minWidth: 72,
      selectedIconTheme: IconThemeData(color: OrbitColors.accent, size: 23),
      unselectedIconTheme:
          IconThemeData(color: OrbitColors.textSecondary, size: 23),
      selectedLabelTextStyle: TextStyle(
        fontSize: 11.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: OrbitColors.accent,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontSize: 11.5,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: OrbitColors.textSecondary,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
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
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: OrbitColors.accent,
        backgroundColor: OrbitColors.surfaceRaised,
        side: BorderSide(color: OrbitColors.hairline),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 44),
        foregroundColor: OrbitColors.accent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: const StadiumBorder(),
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
      extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
      extendedTextStyle: const TextStyle(
        fontSize: 14.5,
        height: 1.2,
        fontWeight: FontWeight.w600,
      ),
      shape: const StadiumBorder(),
    ),
    cardTheme: CardTheme(
      color: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(OrbitRadii.large)),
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
      minVerticalPadding: 10,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: OrbitColors.surfaceRaised,
      selectedColor: OrbitColors.accent,
      disabledColor: OrbitColors.surface,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w600,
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      elevation: 0,
      pressElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OrbitColors.surfaceRaised,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: TextStyle(color: OrbitColors.textSecondary),
      labelStyle: TextStyle(color: OrbitColors.textSecondary),
      helperStyle: TextStyle(color: OrbitColors.textSecondary),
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
    popupMenuTheme: PopupMenuThemeData(
      color: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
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
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.dialog),
      ),
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: OrbitColors.textPrimary,
      ),
      contentTextStyle: TextStyle(
        fontSize: 14.5,
        height: 1.45,
        color: OrbitColors.textSecondary,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: OrbitColors.surfaceRaised,
      modalBackgroundColor: OrbitColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: OrbitColors.textSecondary.withOpacity(0.44),
      dragHandleSize: const Size(36, 4),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OrbitRadii.sheet),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: snackBackground,
      contentTextStyle: TextStyle(
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w500,
        color: snackForeground,
      ),
      actionTextColor: snackAction,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.toast),
      ),
      insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: OrbitColors.accent,
      inactiveTrackColor: OrbitColors.hairline,
      thumbColor: OrbitColors.accent,
      overlayColor: OrbitColors.accent.withOpacity(0.14),
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      valueIndicatorColor: OrbitColors.accent,
      valueIndicatorTextStyle: TextStyle(
        color: OrbitColors.onAccent,
        fontWeight: FontWeight.w700,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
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
      selectionColor: OrbitColors.accent.withOpacity(0.22),
      selectionHandleColor: OrbitColors.accent,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: OrbitColors.accent,
      linearTrackColor: OrbitColors.hairline,
      circularTrackColor: OrbitColors.hairline,
    ),
  );
}
