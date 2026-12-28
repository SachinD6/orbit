import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/database.dart';

const String backupRulesSettingsKey = 'backup_rules_v1';
const String cameraSeenSettingsKey = 'camera_seen_v1';
const int maxCameraSeenEntries = 5000;
const int maxCameraScanDepth = 3;

const Object _unset = Object();

/// User backup rules. Defaults allow transfers at any time and scan nothing.
class BackupRules {
  const BackupRules({
    this.wifiOnly = false,
    this.chargingOnly = false,
    this.cameraFolderPath,
  });

  factory BackupRules.fromJson(Map<String, Object?> json) {
    return BackupRules(
      wifiOnly: json['wifiOnly'] == true,
      chargingOnly: json['chargingOnly'] == true,
      cameraFolderPath: _optionalString(json['cameraFolderPath']),
    );
  }

  factory BackupRules.decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const BackupRules();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const BackupRules();
      return BackupRules.fromJson(decoded);
    } on Object {
      return const BackupRules();
    }
  }

  final bool wifiOnly;
  final bool chargingOnly;
  final String? cameraFolderPath;

  BackupRules copyWith({
    bool? wifiOnly,
    bool? chargingOnly,
    Object? cameraFolderPath = _unset,
  }) {
    return BackupRules(
      wifiOnly: wifiOnly ?? this.wifiOnly,
      chargingOnly: chargingOnly ?? this.chargingOnly,
      cameraFolderPath: identical(cameraFolderPath, _unset)
          ? this.cameraFolderPath
          : cameraFolderPath as String?,
    );
  }

  Map<String, Object?> toJson() => {
        'wifiOnly': wifiOnly,
        'chargingOnly': chargingOnly,
        'cameraFolderPath': cameraFolderPath,
      };

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is BackupRules &&
      other.wifiOnly == wifiOnly &&
      other.chargingOnly == chargingOnly &&
      other.cameraFolderPath == cameraFolderPath;

  @override
  int get hashCode => Object.hash(wifiOnly, chargingOnly, cameraFolderPath);
}

String? _optionalString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}

/// Why transfers must wait, given live platform facts. Null means allowed.
String? backupBlockReason(
  BackupRules rules, {
  required bool wifiAvailable,
  required bool chargingAvailable,
}) {
  if (rules.wifiOnly && !wifiAvailable) return 'Waiting for Wi-Fi.';
  if (rules.chargingOnly && !chargingAvailable) {
    return 'Waiting for charging.';
  }
  return null;
}

Future<String?> readSetting(OrbitDatabase db, String key) async {
  final row = await (db.select(db.settings)..where((t) => t.key.equals(key)))
      .getSingleOrNull();
  return row?.value;
}

Future<void> writeSetting(
  OrbitDatabase db,
  String key,
  String value,
) {
  return db.into(db.settings).insertOnConflictUpdate(
        SettingsCompanion.insert(key: key, value: value),
      );
}

/// Persists [BackupRules] in the existing settings table. No schema change.
class BackupRulesStore {
  BackupRulesStore(this._db);

  final OrbitDatabase _db;

  Future<BackupRules> load() async =>
      BackupRules.decode(await readSetting(_db, backupRulesSettingsKey));

  Stream<BackupRules> watch() {
    final query = _db.select(_db.settings)
      ..where((t) => t.key.equals(backupRulesSettingsKey));
    return query.watch().map((rows) => rows.isEmpty
        ? const BackupRules()
        : BackupRules.decode(rows.first.value));
  }

  Future<void> save(BackupRules rules) =>
      writeSetting(_db, backupRulesSettingsKey, rules.encode());
}

/// One remembered camera file, keyed by path, size, and modification time.
class CameraSeenEntry {
  const CameraSeenEntry({
    required this.path,
    required this.size,
    required this.modifiedMillis,
  });

  factory CameraSeenEntry.fromJson(Map<String, dynamic> json) {
    final path = json['path'];
    final size = json['size'];
    final modified = json['modifiedMillis'];
    if (path is! String || size is! int || modified is! int) {
      throw const FormatException('invalid camera seen entry');
    }
    return CameraSeenEntry(path: path, size: size, modifiedMillis: modified);
  }

  final String path;
  final int size;
  final int modifiedMillis;

  String get key => '$path|$size|$modifiedMillis';

  Map<String, Object?> toJson() => {
        'path': path,
        'size': size,
        'modifiedMillis': modifiedMillis,
      };

  @override
  bool operator ==(Object other) =>
      other is CameraSeenEntry &&
      other.path == path &&
      other.size == size &&
      other.modifiedMillis == modifiedMillis;

  @override
  int get hashCode => Object.hash(path, size, modifiedMillis);
}

/// A media file found by [BackupScanner] that has not been imported yet.
class ScannedCameraFile {
  const ScannedCameraFile({
    required this.file,
    required this.size,
    required this.modifiedMillis,
  });

  final File file;
  final int size;
  final int modifiedMillis;

  String get path => file.path;
  String get name => p.basename(file.path);
  CameraSeenEntry get seenEntry => CameraSeenEntry(
        path: path,
        size: size,
        modifiedMillis: modifiedMillis,
      );
  String get key => seenEntry.key;
}

const Set<String> _imageExtensions = {
  '.jpg',
  '.jpeg',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
  '.heic',
  '.heif',
  '.avif',
};

const Set<String> _videoExtensions = {
  '.mp4',
  '.m4v',
  '.mov',
  '.webm',
  '.mkv',
  '.3gp',
  '.avi',
};

bool isCameraMediaPath(String path) {
  final extension = p.extension(path).toLowerCase();
  return _imageExtensions.contains(extension) ||
      _videoExtensions.contains(extension);
}

/// Finds new camera media and remembers imported files in settings.
class BackupScanner {
  BackupScanner(this._db);

  final OrbitDatabase _db;

  Future<List<CameraSeenEntry>> loadSeen() async {
    final raw = await readSetting(_db, cameraSeenSettingsKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final entries = <CameraSeenEntry>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        try {
          entries.add(CameraSeenEntry.fromJson(item));
        } on Object {
          continue;
        }
      }
      return entries;
    } on Object {
      return const [];
    }
  }

  Future<void> markSeen(ScannedCameraFile file) => markSeenAll([file]);

  Future<void> markSeenAll(Iterable<ScannedCameraFile> files) async {
    final incoming = [for (final file in files) file.seenEntry];
    if (incoming.isEmpty) return;
    final byKey = <String, CameraSeenEntry>{
      for (final entry in await loadSeen()) entry.key: entry,
    };
    for (final entry in incoming) {
      byKey[entry.key] = entry;
    }
    final kept = _newestSeen(byKey.values);
    await writeSetting(
      _db,
      cameraSeenSettingsKey,
      jsonEncode([for (final entry in kept) entry.toJson()]),
    );
  }

  List<CameraSeenEntry> _newestSeen(Iterable<CameraSeenEntry> entries) {
    final sorted = entries.toList()
      ..sort((a, b) {
        final byModified = b.modifiedMillis.compareTo(a.modifiedMillis);
        if (byModified != 0) return byModified;
        return b.path.compareTo(a.path);
      });
    return sorted.take(maxCameraSeenEntries).toList();
  }

  /// Lists media at most [maxCameraScanDepth] folders below [cameraPath]
  /// whose key is not seen. Missing or unreadable folders yield no files.
  Future<List<ScannedCameraFile>> scan(String cameraPath) async {
    try {
      final root = Directory(cameraPath);
      if (!await root.exists()) return const [];
      final found = <ScannedCameraFile>[];
      await _walk(root, 0, found);
      final seen = {for (final entry in await loadSeen()) entry.key};
      final unseen = [
        for (final file in found)
          if (!seen.contains(file.key)) file,
      ]..sort((a, b) {
          final byModified = a.modifiedMillis.compareTo(b.modifiedMillis);
          if (byModified != 0) return byModified;
          return a.path.compareTo(b.path);
        });
      return unseen;
    } on Object {
      return const [];
    }
  }

  Future<void> _walk(
    Directory directory,
    int depth,
    List<ScannedCameraFile> found,
  ) async {
    final List<FileSystemEntity> entities;
    try {
      entities = await directory.list(followLinks: false).toList();
    } on Object {
      return;
    }
    entities.sort((a, b) => a.path.compareTo(b.path));
    for (final entity in entities) {
      if (entity is File) {
        await _collect(entity, found);
      } else if (entity is Directory && depth < maxCameraScanDepth) {
        await _walk(entity, depth + 1, found);
      }
    }
  }

  Future<void> _collect(File file, List<ScannedCameraFile> found) async {
    if (!isCameraMediaPath(file.path)) return;
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) return;
      found.add(
        ScannedCameraFile(
          file: file,
          size: stat.size,
          modifiedMillis: stat.modified.millisecondsSinceEpoch,
        ),
      );
    } on Object {
      return;
    }
  }
}

typedef CameraEnqueue = Future<String> Function(File file, String name);

/// Scans a camera folder and enqueues each new file. A file is remembered
/// only after its enqueue succeeds.
class CameraBackupImporter {
  CameraBackupImporter(
      {required BackupScanner scanner, required CameraEnqueue enqueue})
      : _scanner = scanner,
        _enqueue = enqueue;

  final BackupScanner _scanner;
  final CameraEnqueue _enqueue;
  var _running = false;

  Future<int> importNew(String cameraPath) async {
    if (_running) return 0;
    _running = true;
    try {
      final files = await _scanner.scan(cameraPath);
      var imported = 0;
      for (final file in files) {
        try {
          await _enqueue(file.file, file.name);
        } on Object {
          continue;
        }
        await _scanner.markSeen(file);
        imported++;
      }
      return imported;
    } on Object {
      return 0;
    } finally {
      _running = false;
    }
  }
}
