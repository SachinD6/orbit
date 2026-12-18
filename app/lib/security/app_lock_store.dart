import '../db/database.dart';

const String appLockEnabledSettingsKey = 'app_lock_enabled_v1';
const String appLockScreenshotProtectionSettingsKey =
    'app_lock_screenshot_protection_v1';
const String appLockTimeoutSecondsSettingsKey = 'app_lock_timeout_seconds_v1';

const List<int> appLockTimeoutOptions = [0, 60, 300];

bool _decodeBool(String? value) => value == '1' || value == 'true';

String _encodeBool(bool value) => value ? '1' : '0';

int decodeAppLockTimeout(String? value) {
  final seconds = int.tryParse(value ?? '');
  if (seconds != null && appLockTimeoutOptions.contains(seconds)) {
    return seconds;
  }
  return 0;
}

class AppLockSettings {
  const AppLockSettings({
    this.enabled = false,
    this.screenshotProtection = false,
    this.timeoutSeconds = 0,
  });

  final bool enabled;
  final bool screenshotProtection;
  final int timeoutSeconds;

  AppLockSettings copyWith({
    bool? enabled,
    bool? screenshotProtection,
    int? timeoutSeconds,
  }) {
    return AppLockSettings(
      enabled: enabled ?? this.enabled,
      screenshotProtection: screenshotProtection ?? this.screenshotProtection,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppLockSettings &&
      other.enabled == enabled &&
      other.screenshotProtection == screenshotProtection &&
      other.timeoutSeconds == timeoutSeconds;

  @override
  int get hashCode => Object.hash(
        enabled,
        screenshotProtection,
        timeoutSeconds,
      );
}

/// Persists app lock preferences in the encrypted settings table.
class AppLockStore {
  AppLockStore(this._db);

  final OrbitDatabase _db;

  Future<AppLockSettings> load() async {
    final rows = await (_db.select(_db.settings)
          ..where((table) => table.key.isIn(const [
                appLockEnabledSettingsKey,
                appLockScreenshotProtectionSettingsKey,
                appLockTimeoutSecondsSettingsKey,
              ])))
        .get();
    return _fromRows({for (final row in rows) row.key: row.value});
  }

  Stream<AppLockSettings> watch() {
    final query = _db.select(_db.settings)
      ..where((table) => table.key.isIn(const [
            appLockEnabledSettingsKey,
            appLockScreenshotProtectionSettingsKey,
            appLockTimeoutSecondsSettingsKey,
          ]));
    return query.watch().map(
          (rows) => _fromRows({for (final row in rows) row.key: row.value}),
        );
  }

  Future<void> save(AppLockSettings settings) async {
    final timeout = appLockTimeoutOptions.contains(settings.timeoutSeconds)
        ? settings.timeoutSeconds
        : 0;
    await _db.batch((batch) {
      batch.insertAllOnConflictUpdate(_db.settings, [
        SettingsCompanion.insert(
          key: appLockEnabledSettingsKey,
          value: _encodeBool(settings.enabled),
        ),
        SettingsCompanion.insert(
          key: appLockScreenshotProtectionSettingsKey,
          value: _encodeBool(settings.screenshotProtection),
        ),
        SettingsCompanion.insert(
          key: appLockTimeoutSecondsSettingsKey,
          value: '$timeout',
        ),
      ]);
    });
  }

  AppLockSettings _fromRows(Map<String, String> rows) {
    return AppLockSettings(
      enabled: _decodeBool(rows[appLockEnabledSettingsKey]),
      screenshotProtection:
          _decodeBool(rows[appLockScreenshotProtectionSettingsKey]),
      timeoutSeconds: decodeAppLockTimeout(
        rows[appLockTimeoutSecondsSettingsKey],
      ),
    );
  }
}
