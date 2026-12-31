import 'package:flutter/widgets.dart';

import 'gen/app_localizations.dart';

export 'gen/app_localizations.dart';

/// English strings for code paths without a [BuildContext].
AppLocalizations fallbackLocalizations() =>
    lookupAppLocalizations(const Locale('en'));

extension L10nContext on BuildContext {
  /// Localizations for this context, falling back to English when a test or
  /// isolated widget tree has no localization delegates installed.
  AppLocalizations get l10n =>
      AppLocalizations.of(this) ?? fallbackLocalizations();
}

/// Resolves the device locale list against the app locales, picking the first
/// preferred locale that Orbit supports and falling back to English.
///
/// Used as a `localeListResolutionCallback`, so later entries in the device
/// language list are considered when earlier ones are unsupported.
Locale resolveAppLocale(List<Locale>? locales, Iterable<Locale> supported) {
  if (locales == null || locales.isEmpty) return const Locale('en');
  for (final locale in locales) {
    for (final candidate in supported) {
      if (candidate.languageCode == locale.languageCode) return candidate;
    }
  }
  return const Locale('en');
}
