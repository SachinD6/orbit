import 'package:flutter/material.dart';

import '../db/database.dart';

const String themeModeSettingsKey = 'theme_mode_v1';

String encodeThemeMode(ThemeMode mode) => switch (mode) {
      ThemeMode.system => 'system',
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
    };

ThemeMode decodeThemeMode(String? value) => switch (value) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };

/// Persists the appearance choice in the existing settings table.
class ThemeModeStore {
  ThemeModeStore(this._db);

  final OrbitDatabase _db;

  Future<ThemeMode> load() async {
    final row = await (_db.select(_db.settings)
          ..where((table) => table.key.equals(themeModeSettingsKey)))
        .getSingleOrNull();
    return decodeThemeMode(row?.value);
  }

  Stream<ThemeMode> watch() {
    final query = _db.select(_db.settings)
      ..where((table) => table.key.equals(themeModeSettingsKey));
    return query.watch().map(
          (rows) => rows.isEmpty
              ? ThemeMode.system
              : decodeThemeMode(rows.first.value),
        );
  }

  Future<void> save(ThemeMode mode) {
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: themeModeSettingsKey,
            value: encodeThemeMode(mode),
          ),
        );
  }
}
