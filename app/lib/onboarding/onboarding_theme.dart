import 'package:flutter/material.dart';

import '../ui/theme.dart';
import '../ui/tokens.dart';

export '../ui/tokens.dart' show OrbitColors, OrbitRadii, OrbitSpacing;

/// Onboarding shares the app theme so buttons, inputs, sheets and toasts stay
/// consistent with the rest of Orbit.
ThemeData orbitOnboardingTheme() => orbitTheme(
      dark: OrbitColors.isDark,
      dynamicSeed: orbitDynamicSeed,
    );
