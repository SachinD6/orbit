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
    this.syncFolderPaths = const <String>[],
    this.syncIncludeDocuments = false,
    this.cloudOnlyAutoClean = false,
  });

  factory BackupRules.fromJson(Map<String, Object?> json) {
    final rawFolders = json['syncFolderPaths'];
    final folders = <String>[];
    if (rawFolders is List) {
      final seen = <String>{};
      for (final item in rawFolders) {
        if (item is String && item.trim().isNotEmpty && seen.add(item.trim())) {
          folders.add(item.trim());
        }
      }
    }
    return BackupRules(
      wifiOnly: json['wifiOnly'] == true,
      chargingOnly: json['chargingOnly'] == true,
      cameraFolderPath: _optionalString(json['cameraFolderPath']),
      syncFolderPaths: List<String>.unmodifiable(folders),
      syncIncludeDocuments: json['syncIncludeDocuments'] == true,
      cloudOnlyAutoClean: json['cloudOnlyAutoClean'] == true,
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

  /// Additional device folders scanned for auto-upload alongside
  /// [cameraFolderPath].
  final List<String> syncFolderPaths;

  /// When true, auto-sync also includes document, audio, and archive files
  /// in addition to photos and videos.
  final bool syncIncludeDocuments;

  /// When true on a cloud-backed (Telegram) vault, Orbit automatically frees
  /// TDLib's cached copies after uploads finish and streams/downloads on demand.
  final bool cloudOnlyAutoClean;

  /// Every configured auto-sync folder (camera folder first, deduped).
  List<String> get allSyncFolders {
    final seen = <String>{};
    final result = <String>[];
    final camera = cameraFolderPath?.trim();
    if (camera != null && camera.isNotEmpty && seen.add(camera)) {
      result.add(camera);
    }
    for (final folder in syncFolderPaths) {
      final trimmed = folder.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  BackupRules copyWith({
    bool? wifiOnly,
    bool? chargingOnly,
    Object? cameraFolderPath = _unset,
    List<String>? syncFolderPaths,
    bool? syncIncludeDocuments,
    bool? cloudOnlyAutoClean,
  }) {
    return BackupRules(
      wifiOnly: wifiOnly ?? this.wifiOnly,
      chargingOnly: chargingOnly ?? this.chargingOnly,
      cameraFolderPath: identical(cameraFolderPath, _unset)
          ? this.cameraFolderPath
          : cameraFolderPath as String?,
      syncFolderPaths: syncFolderPaths == null
          ? this.syncFolderPaths
          : List<String>.unmodifiable(syncFolderPaths),
      syncIncludeDocuments: syncIncludeDocuments ?? this.syncIncludeDocuments,
      cloudOnlyAutoClean: cloudOnlyAutoClean ?? this.cloudOnlyAutoClean,
    );
  }

  Map<String, Object?> toJson() => {
        'wifiOnly': wifiOnly,
        'chargingOnly': chargingOnly,
        'cameraFolderPath': cameraFolderPath,
        if (syncFolderPaths.isNotEmpty) 'syncFolderPaths': syncFolderPaths,
        if (syncIncludeDocuments) 'syncIncludeDocuments': syncIncludeDocuments,
        if (cloudOnlyAutoClean) 'cloudOnlyAutoClean': cloudOnlyAutoClean,
      };

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) {
    if (other is! BackupRules) return false;
    if (other.wifiOnly != wifiOnly ||
        other.chargingOnly != chargingOnly ||
        other.cameraFolderPath != cameraFolderPath ||
        other.syncIncludeDocuments != syncIncludeDocuments ||
        other.cloudOnlyAutoClean != cloudOnlyAutoClean ||
        other.syncFolderPaths.length != syncFolderPaths.length) {
      return false;
    }
    for (var i = 0; i < syncFolderPaths.length; i++) {
      if (other.syncFolderPaths[i] != syncFolderPaths[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        wifiOnly,
        chargingOnly,
        cameraFolderPath,
        Object.hashAll(syncFolderPaths),
        syncIncludeDocuments,
        cloudOnlyAutoClean,
      );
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
  ScannedCameraFile({
    this.file,
    String? path,
    this.uri,
    required this.size,
    required this.modifiedMillis,
  }) : path = path ?? file!.path;

  final File? file;
  final String path;
  final String? uri;
  final int size;
  final int modifiedMillis;

  String get name => p.basename(path);
  CameraSeenEntry get seenEntry => CameraSeenEntry(
        path: path,
        size: size,
        modifiedMillis: modifiedMillis,
      );
  String get key => seenEntry.key;
}

/// Lists files under a SAF tree folder, returning null when none is mapped.
typedef NativeFolderScan = Future<List<Map<String, Object?>>?> Function(
  String path,
);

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

const Set<String> _documentExtensions = {
  '.pdf',
  '.doc',
  '.docx',
  '.xls',
  '.xlsx',
  '.ppt',
  '.pptx',
  '.odt',
  '.ods',
  '.odp',
  '.txt',
  '.md',
  '.csv',
  '.json',
  '.xml',
  '.rtf',
  '.epub',
  '.zip',
  '.rar',
  '.7z',
  '.tar',
  '.gz',
  '.mp3',
  '.m4a',
  '.wav',
  '.flac',
  '.ogg',
  '.opus',
  '.aac',
};

bool isCameraMediaPath(String path) {
  final extension = p.extension(path).toLowerCase();
  return _imageExtensions.contains(extension) ||
      _videoExtensions.contains(extension);
}

bool isSyncableFilePath(String path, {bool includeDocuments = false}) {
  if (isCameraMediaPath(path)) return true;
  if (!includeDocuments) return false;
  final extension = p.extension(path).toLowerCase();
  return _documentExtensions.contains(extension);
}

/// Finds new camera media and remembers imported files in settings.
class BackupScanner {
  BackupScanner(this._db, {NativeFolderScan? nativeScan})
      : _nativeScan = nativeScan;

  final OrbitDatabase _db;
  final NativeFolderScan? _nativeScan;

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

  /// Lists media (and optionally documents when [includeDocuments] is true) at
  /// most [maxCameraScanDepth] folders below [cameraPath] whose key is not
  /// seen. Missing or unreadable folders yield no files.
  Future<List<ScannedCameraFile>> scan(
    String cameraPath, {
    bool includeDocuments = false,
  }) async {
    try {
      final native = _nativeScan;
      if (native != null) {
        final entries = await native(cameraPath);
        if (entries != null) {
          final found = <ScannedCameraFile>[];
          for (final entry in entries) {
            final path = entry['path'];
            final uri = entry['uri'];
            final size = entry['size'];
            final modified = entry['modifiedMillis'];
            if (path is! String ||
                uri is! String ||
                size is! num ||
                modified is! num) {
              continue;
            }
            if (!isSyncableFilePath(path, includeDocuments: includeDocuments)) {
              continue;
            }
            found.add(
              ScannedCameraFile(
                path: path,
                uri: uri,
                size: size.toInt(),
                modifiedMillis: modified.toInt(),
              ),
            );
          }
          return _filterUnseen(found);
        }
      }
      final root = Directory(cameraPath);
      if (!await root.exists()) return const [];
      final found = <ScannedCameraFile>[];
      await _walk(root, 0, found, includeDocuments: includeDocuments);
      return _filterUnseen(found);
    } on Object {
      return const [];
    }
  }

  Future<List<ScannedCameraFile>> _filterUnseen(
    List<ScannedCameraFile> found,
  ) async {
    final seen = {for (final entry in await loadSeen()) entry.key};
    return [
      for (final file in found)
        if (!seen.contains(file.key)) file,
    ]..sort((a, b) {
        final byModified = a.modifiedMillis.compareTo(b.modifiedMillis);
        if (byModified != 0) return byModified;
        return a.path.compareTo(b.path);
      });
  }

  Future<void> _walk(
    Directory directory,
    int depth,
    List<ScannedCameraFile> found, {
    required bool includeDocuments,
  }) async {
    final List<FileSystemEntity> entities;
    try {
      entities = await directory.list(followLinks: false).toList();
    } on Object {
      return;
    }
    entities.sort((a, b) => a.path.compareTo(b.path));
    for (final entity in entities) {
      if (entity is File) {
        await _collect(entity, found, includeDocuments: includeDocuments);
      } else if (entity is Directory && depth < maxCameraScanDepth) {
        await _walk(
          entity,
          depth + 1,
          found,
          includeDocuments: includeDocuments,
        );
      }
    }
  }

  Future<void> _collect(
    File file,
    List<ScannedCameraFile> found, {
    required bool includeDocuments,
  }) async {
    if (!isSyncableFilePath(file.path, includeDocuments: includeDocuments)) {
      return;
    }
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

/// Enqueues one SAF document URI from a picked device folder.
typedef CameraUriEnqueue = Future<String> Function(
  String uri,
  String name,
  int size,
);

/// Scans a camera folder and enqueues each new file. A file is remembered
/// only after its enqueue succeeds.
class CameraBackupImporter {
  CameraBackupImporter({
    required BackupScanner scanner,
    required CameraEnqueue enqueue,
    CameraUriEnqueue? enqueueUri,
  })  : _scanner = scanner,
        _enqueue = enqueue,
        _enqueueUri = enqueueUri;

  final BackupScanner _scanner;
  final CameraEnqueue _enqueue;
  final CameraUriEnqueue? _enqueueUri;
  var _running = false;

  Future<int> importNew(
    String cameraPath, {
    bool includeDocuments = false,
  }) =>
      importNewFromFolders(
        [cameraPath],
        includeDocuments: includeDocuments,
      );

  /// Scans multiple device folders and enqueues unseen files, avoiding
  /// duplicate enqueueing when folders overlap.
  Future<int> importNewFromFolders(
    Iterable<String> folderPaths, {
    bool includeDocuments = false,
  }) async {
    if (_running) return 0;
    _running = true;
    try {
      var imported = 0;
      final attemptedKeys = <String>{};
      for (final folderPath in folderPaths) {
        final trimmed = folderPath.trim();
        if (trimmed.isEmpty) continue;
        final files = await _scanner.scan(
          trimmed,
          includeDocuments: includeDocuments,
        );
        for (final file in files) {
          if (!attemptedKeys.add(file.key)) continue;
          try {
            final source = file.file;
            final uri = file.uri;
            final uriEnqueue = _enqueueUri;
            if (source != null) {
              await _enqueue(source, file.name);
            } else if (uri != null && uriEnqueue != null) {
              await uriEnqueue(uri, file.name, file.size);
            } else {
              continue;
            }
          } on Object {
            continue;
          }
          await _scanner.markSeen(file);
          imported++;
        }
      }
      return imported;
    } on Object {
      return 0;
    } finally {
      _running = false;
    }
  }
}
