import 'dart:io';

import 'package:path/path.dart' as p;

/// Best-effort sweep of plaintext temp files that can survive a crash.
///
/// Removes everything under `<support>/orbit-tmp` (the shared decrypt temp
/// directory), stale `<vaultRoot>/bundle-*.tmp` files directly inside each
/// vault directory, and legacy top-level `.pdf` previews on Android when
/// [legacyTempDirectory] (or `Directory.systemTemp`) is the app cache dir.
/// Database `.migrating` files are owned by the database opener and are not
/// touched here.
void sweepStalePlaintextTemp(
  Directory supportDirectory, {
  Directory? legacyTempDirectory,
}) {
  _clearDirectory(Directory(p.join(supportDirectory.path, 'orbit-tmp')));
  final legacy =
      legacyTempDirectory ?? (Platform.isAndroid ? Directory.systemTemp : null);
  if (legacy != null) {
    _clearDirectory(Directory(p.join(legacy.path, 'orbit-ocr')));
    _clearDirectory(Directory(p.join(legacy.path, 'orbit-pdf')));
    _sweepLegacyPdfs(legacy);
  }
  final orbitRoot = Directory(p.join(supportDirectory.path, 'orbit'));
  if (!orbitRoot.existsSync()) return;
  try {
    for (final entity in orbitRoot.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      if (p.basename(entity.path) == 'telegram-tdlib') continue;
      _sweepBundleTemps(entity);
      _clearDirectory(Directory(p.join(entity.path, 'telegram-tmp')));
    }
  } on FileSystemException {
    // Startup cleanup is best effort.
  }
}

void _sweepLegacyPdfs(Directory directory) {
  try {
    if (!directory.existsSync()) return;
    for (final entity in directory.listSync(followLinks: false)) {
      if (entity is! File) continue;
      if (p.extension(entity.path).toLowerCase() == '.pdf') {
        _deleteEntity(entity);
      }
    }
  } on FileSystemException {
    // Startup cleanup is best effort.
  }
}

void _clearDirectory(Directory directory) {
  try {
    if (!directory.existsSync()) return;
    for (final entity in directory.listSync(followLinks: false)) {
      _deleteEntity(entity);
    }
  } on FileSystemException {
    // Startup cleanup is best effort.
  }
}

void _sweepBundleTemps(Directory vaultRoot) {
  try {
    for (final entity in vaultRoot.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('bundle-') && name.endsWith('.tmp')) {
        _deleteEntity(entity);
      }
    }
  } on FileSystemException {
    // Startup cleanup is best effort.
  }
}

void _deleteEntity(FileSystemEntity entity) {
  try {
    if (entity is Directory) {
      entity.deleteSync(recursive: true);
    } else if (entity is Link) {
      entity.deleteSync();
    } else if (entity.existsSync()) {
      entity.deleteSync();
    }
  } on FileSystemException {
    // Startup cleanup is best effort.
  }
}
