import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/database.dart';

const String themeModeSettingsKey = 'theme_mode_v1';
const String dynamicColorSettingsKey = 'dynamic_color_v1';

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

String encodeDynamicColor(bool enabled) => enabled ? 'true' : 'false';

bool decodeDynamicColor(String? value) => value != 'false';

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

/// Persists the Android 12+ dynamic wallpaper color preference.
/// Defaults to `true` when no setting has been saved yet.
class DynamicColorStore {
  DynamicColorStore(this._db);

  final OrbitDatabase _db;

  Future<bool> load() async {
    final row = await (_db.select(_db.settings)
          ..where((table) => table.key.equals(dynamicColorSettingsKey)))
        .getSingleOrNull();
    return decodeDynamicColor(row?.value);
  }

  Stream<bool> watch() {
    final query = _db.select(_db.settings)
      ..where((table) => table.key.equals(dynamicColorSettingsKey));
    return query.watch().map(
          (rows) => rows.isEmpty ? true : decodeDynamicColor(rows.first.value),
        );
  }

  Future<void> save(bool enabled) {
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: dynamicColorSettingsKey,
            value: encodeDynamicColor(enabled),
          ),
        );
  }
}

/// Reads the system wallpaper seed color on Android 12+ via platform channel.
abstract final class OrbitDynamicColorBridge {
  static const MethodChannel _channel = MethodChannel('orbit/dynamic_color');

  /// Returns the ARGB wallpaper seed color, or `null` when unavailable.
  static Future<Color?> getSeedColor() async {
    try {
      final raw = await _channel.invokeMethod<int>('getSeedColor');
      if (raw == null) return null;
      return Color(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
