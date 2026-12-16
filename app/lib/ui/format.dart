import 'package:flutter/material.dart';

import '../core_models/file_kinds.dart' as kinds;
import 'tokens.dart';

enum FileFilter { all, images, videos, audio, documents, other }

extension FileFilterLabel on FileFilter {
  String get label => switch (this) {
        FileFilter.all => 'All',
        FileFilter.images => 'Images',
        FileFilter.videos => 'Videos',
        FileFilter.audio => 'Audio',
        FileFilter.documents => 'Documents',
        FileFilter.other => 'Other',
      };
}

/// True when [name] belongs in [filter]. Folders have no extension and are
/// never matched, so callers decide separately whether to keep them.
bool matchesFileFilter(String name, FileFilter filter) {
  final category = kinds.categoryForExtension(kinds.lowerExtensionOf(name));
  return switch (filter) {
    FileFilter.all => true,
    FileFilter.images => category == kinds.FileCategory.images,
    FileFilter.videos => category == kinds.FileCategory.videos,
    FileFilter.audio => category == kinds.FileCategory.audio,
    FileFilter.documents => category == kinds.FileCategory.documents,
    FileFilter.other => category == kinds.FileCategory.other,
  };
}

Color get _videoTint =>
    OrbitColors.isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
Color get _audioTint =>
    OrbitColors.isDark ? const Color(0xFFD0A8FF) : const Color(0xFF7434C9);

class FileVisual {
  const FileVisual(this.icon, this.tint);

  final IconData icon;
  final Color tint;
}

FileVisual fileVisual(String name, {bool folder = false}) {
  if (folder) {
    return FileVisual(Icons.folder_rounded, OrbitColors.accent);
  }
  final extension = kinds.lowerExtensionOf(name);
  if (kinds.photoExtensions.contains(extension)) {
    return FileVisual(Icons.image_outlined, OrbitColors.success);
  }
  if (kinds.videoExtensions.contains(extension)) {
    return FileVisual(Icons.movie_outlined, _videoTint);
  }
  if (kinds.audioExtensions.contains(extension)) {
    return FileVisual(Icons.music_note_outlined, _audioTint);
  }
  if (kinds.documentExtensions.contains(extension)) {
    return FileVisual(
      Icons.description_outlined,
      OrbitColors.accent,
    );
  }
  return FileVisual(
    Icons.insert_drive_file_outlined,
    OrbitColors.textSecondary,
  );
}

IconData filterIcon(FileFilter filter) => switch (filter) {
      FileFilter.all => Icons.folder_copy_outlined,
      FileFilter.images => Icons.image_outlined,
      FileFilter.videos => Icons.movie_outlined,
      FileFilter.audio => Icons.music_note_outlined,
      FileFilter.documents => Icons.description_outlined,
      FileFilter.other => Icons.insert_drive_file_outlined,
    };

Color filterTint(FileFilter filter) => switch (filter) {
      FileFilter.all => OrbitColors.accent,
      FileFilter.images => OrbitColors.success,
      FileFilter.videos => _videoTint,
      FileFilter.audio => _audioTint,
      FileFilter.documents => OrbitColors.accent,
      FileFilter.other => OrbitColors.textSecondary,
    };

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

/// Full local date and time for details sheets.
String formatFullDate(int millis) {
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final minute = time.minute.toString().padLeft(2, '0');
  return '${time.day} ${_months[time.month - 1]} ${time.year}, '
      '${time.hour}:$minute';
}

String formatCheckedAt(DateTime time, {DateTime? now}) {
  return '${relativeDate(time.millisecondsSinceEpoch, now: now)}, '
      '${formatClock(time)}';
}
