import 'dart:convert';

import '../db/database.dart';
import '../settings/backup_rules.dart';

/// Local viewer choices stored in the encrypted settings table.
class ViewerPreferences {
  const ViewerPreferences({
    this.showFilmstrip = true,
    this.autoPlayVideo = true,
    this.loopVideo = false,
  });

  final bool showFilmstrip;
  final bool autoPlayVideo;
  final bool loopVideo;

  ViewerPreferences copyWith({
    bool? showFilmstrip,
    bool? autoPlayVideo,
    bool? loopVideo,
  }) {
    return ViewerPreferences(
      showFilmstrip: showFilmstrip ?? this.showFilmstrip,
      autoPlayVideo: autoPlayVideo ?? this.autoPlayVideo,
      loopVideo: loopVideo ?? this.loopVideo,
    );
  }

  Map<String, Object?> toJson() => {
        'showFilmstrip': showFilmstrip,
        'autoPlayVideo': autoPlayVideo,
        'loopVideo': loopVideo,
      };

  factory ViewerPreferences.fromJson(Map<String, Object?> json) {
    return ViewerPreferences(
      showFilmstrip: json['showFilmstrip'] != false,
      autoPlayVideo: json['autoPlayVideo'] != false,
      loopVideo: json['loopVideo'] == true,
    );
  }
}

/// Persists viewer choices under one versioned settings key.
class ViewerPreferencesStore {
  ViewerPreferencesStore(this._db);

  static const String settingsKey = 'viewer_preferences_v1';

  final OrbitDatabase _db;

  Future<ViewerPreferences> load() async {
    final raw = await readSetting(_db, settingsKey);
    if (raw == null || raw.isEmpty) return const ViewerPreferences();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return ViewerPreferences.fromJson(decoded);
      }
      if (decoded is Map) {
        return ViewerPreferences.fromJson({
          for (final entry in decoded.entries) '${entry.key}': entry.value,
        });
      }
    } on Object {
      // Corrupt preferences fall back to defaults instead of blocking viewer.
    }
    return const ViewerPreferences();
  }

  Future<void> save(ViewerPreferences preferences) =>
      writeSetting(_db, settingsKey, jsonEncode(preferences.toJson()));
}
