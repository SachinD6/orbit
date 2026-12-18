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

/// Resolves the device locale against the app locales, falling back to English.
Locale resolveAppLocale(Locale? locale, Iterable<Locale> supported) {
  if (locale == null) return const Locale('en');
  for (final candidate in supported) {
    if (candidate.languageCode == locale.languageCode) return candidate;
  }
  return const Locale('en');
}
