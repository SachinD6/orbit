import '../db/database.dart';

const String localeSettingsKey = 'locale_v1';
const String localeSystem = 'system';
const List<String> supportedLocalePreferences = [
  localeSystem,
  'en',
  'es',
  'hi',
];

String encodeLocalePreference(String value) =>
    supportedLocalePreferences.contains(value) ? value : localeSystem;

String decodeLocalePreference(String? value) =>
    encodeLocalePreference(value ?? localeSystem);

/// Persists the language choice in the existing settings table.
class LocaleStore {
  LocaleStore(this._db);

  final OrbitDatabase _db;

  Future<String> load() async {
    final row = await (_db.select(_db.settings)
          ..where((table) => table.key.equals(localeSettingsKey)))
        .getSingleOrNull();
    return decodeLocalePreference(row?.value);
  }

  Stream<String> watch() {
    final query = _db.select(_db.settings)
      ..where((table) => table.key.equals(localeSettingsKey));
    return query.watch().map(
          (rows) => rows.isEmpty
              ? localeSystem
              : decodeLocalePreference(rows.first.value),
        );
  }

  Future<void> save(String preference) {
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: localeSettingsKey,
            value: encodeLocalePreference(preference),
          ),
        );
  }
}
