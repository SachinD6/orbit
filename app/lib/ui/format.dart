import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'tokens.dart';

const Set<String> photoExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
  '.heic',
  '.heif',
};

const Set<String> documentExtensions = {
  '.txt',
  '.md',
  '.markdown',
  '.log',
  '.csv',
  '.json',
  '.yaml',
  '.yml',
  '.xml',
  '.pdf',
  '.doc',
  '.docx',
};

enum FileFilter { all, photos, documents, other }

extension FileFilterLabel on FileFilter {
  String get label => switch (this) {
        FileFilter.all => 'All',
        FileFilter.photos => 'Photos',
        FileFilter.documents => 'Documents',
        FileFilter.other => 'Other',
      };
}

/// True when [name] belongs in [filter]. Folders have no extension and are
/// never matched, so callers decide separately whether to keep them.
bool matchesFileFilter(String name, FileFilter filter) {
  final extension = p.extension(name).toLowerCase();
  return switch (filter) {
    FileFilter.all => true,
    FileFilter.photos => photoExtensions.contains(extension),
    FileFilter.documents => documentExtensions.contains(extension),
    FileFilter.other => !photoExtensions.contains(extension) &&
        !documentExtensions.contains(extension),
  };
}

class FileVisual {
  const FileVisual(this.icon, this.tint);

  final IconData icon;
  final Color tint;
}

FileVisual fileVisual(String name, {bool folder = false}) {
  if (folder) {
    return const FileVisual(Icons.folder_outlined, OrbitColors.accent);
  }
  final extension = p.extension(name).toLowerCase();
  if (photoExtensions.contains(extension)) {
    return const FileVisual(Icons.image_outlined, OrbitColors.success);
  }
  if (documentExtensions.contains(extension)) {
    return const FileVisual(
      Icons.description_outlined,
      OrbitColors.accent,
    );
  }
  return const FileVisual(
    Icons.insert_drive_file_outlined,
    OrbitColors.warning,
  );
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

DateTime _dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

/// "Today", "Yesterday", "3 days ago", then a short date.
String relativeDate(int millis, {DateTime? now}) {
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final today = _dayOf(now ?? DateTime.now());
  final days = today.difference(_dayOf(date)).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

/// Time of day for labels that already sit under a day heading.
String formatClock(DateTime time) {
  final minute = time.minute.toString().padLeft(2, '0');
  return '${time.hour}:$minute';
}

String formatCheckedAt(DateTime time, {DateTime? now}) {
  return '${relativeDate(time.millisecondsSinceEpoch, now: now)}, '
      '${formatClock(time)}';
}
