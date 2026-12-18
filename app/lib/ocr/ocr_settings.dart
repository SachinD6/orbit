import '../db/database.dart';

const String ocrEnabledSettingsKey = 'ocr_enabled_v1';

bool decodeOcrEnabled(String? value) => value == '1' || value == 'true';

String encodeOcrEnabled(bool enabled) => enabled ? '1' : '0';

/// Persists the local OCR opt-in in the existing settings table. Off by
/// default and never enabled implicitly.
class OcrSettingsStore {
  OcrSettingsStore(this._db);

  final OrbitDatabase _db;

  Future<bool> load() async {
    final row = await (_db.select(_db.settings)
          ..where((table) => table.key.equals(ocrEnabledSettingsKey)))
        .getSingleOrNull();
    return decodeOcrEnabled(row?.value);
  }

  Stream<bool> watch() {
    final query = _db.select(_db.settings)
      ..where((table) => table.key.equals(ocrEnabledSettingsKey));
    return query.watch().map(
          (rows) => decodeOcrEnabled(rows.isEmpty ? null : rows.first.value),
        );
  }

  Future<void> save(bool enabled) {
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: ocrEnabledSettingsKey,
            value: encodeOcrEnabled(enabled),
          ),
        );
  }
}
