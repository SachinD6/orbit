import 'package:flutter/material.dart';

import '../core_models/file_kinds.dart' as kinds;
import '../core_models/file_kinds.dart' show FileFilter;
import '../l10n/l10n.dart';
import 'tokens.dart';

export '../core_models/file_kinds.dart' show FileFilter;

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

String localizedFilterLabel(FileFilter filter, AppLocalizations l10n) =>
    switch (filter) {
      FileFilter.all => l10n.filterAll,
      FileFilter.images => l10n.filterImages,
      FileFilter.videos => l10n.filterVideos,
      FileFilter.audio => l10n.filterAudio,
      FileFilter.documents => l10n.filterDocuments,
      FileFilter.other => l10n.filterOther,
    };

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

class FileVisual {
  const FileVisual(this.icon, this.tint);

  final IconData icon;
  final Color tint;
}

FileVisual fileVisual(String name, {bool folder = false}) {
  if (folder) {
    return FileVisual(Icons.folder_outlined, OrbitColors.accent);
  }
  final extension = kinds.lowerExtensionOf(name);
  if (kinds.photoExtensions.contains(extension)) {
    return FileVisual(Icons.image_outlined, OrbitColors.textSecondary);
  }
  if (kinds.videoExtensions.contains(extension)) {
    return FileVisual(Icons.movie_outlined, OrbitColors.textSecondary);
  }
  if (kinds.audioExtensions.contains(extension)) {
    return FileVisual(Icons.music_note_outlined, OrbitColors.textSecondary);
  }
  if (kinds.documentExtensions.contains(extension)) {
    return FileVisual(Icons.description_outlined, OrbitColors.textSecondary);
  }
  return FileVisual(
    Icons.insert_drive_file_outlined,
    OrbitColors.textSecondary,
  );
}

IconData filterIcon(FileFilter filter) => switch (filter) {
      FileFilter.all => Icons.folder_outlined,
      FileFilter.images => Icons.image_outlined,
      FileFilter.videos => Icons.movie_outlined,
      FileFilter.audio => Icons.music_note_outlined,
      FileFilter.documents => Icons.description_outlined,
      FileFilter.other => Icons.insert_drive_file_outlined,
    };

Color filterTint(FileFilter filter) => OrbitColors.textSecondary;

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String monthShort(AppLocalizations l10n, int month) => switch (month) {
      1 => l10n.monthJan,
      2 => l10n.monthFeb,
      3 => l10n.monthMar,
      4 => l10n.monthApr,
      5 => l10n.monthMay,
      6 => l10n.monthJun,
      7 => l10n.monthJul,
      8 => l10n.monthAug,
      9 => l10n.monthSep,
      10 => l10n.monthOct,
      11 => l10n.monthNov,
      _ => l10n.monthDec,
    };

DateTime _dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

/// "Today", "Yesterday", "3 days ago", then a short date.
String relativeDate(int millis, {DateTime? now, AppLocalizations? l10n}) {
  final strings = l10n ?? fallbackLocalizations();
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final today = _dayOf(now ?? DateTime.now());
  final days = today.difference(_dayOf(date)).inDays;
  if (days <= 0) return strings.categoryToday;
  if (days == 1) return strings.categoryYesterday;
  if (days < 7) return strings.daysAgo(days);
  return '${date.day} ${monthShort(strings, date.month)} ${date.year}';
}

/// Time of day for labels that already sit under a day heading.
String formatClock(DateTime time) {
  final minute = time.minute.toString().padLeft(2, '0');
  return '${time.hour}:$minute';
}

/// Full local date and time for details sheets.
String formatFullDate(int millis, {AppLocalizations? l10n}) {
  final strings = l10n ?? fallbackLocalizations();
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final minute = time.minute.toString().padLeft(2, '0');
  return '${time.day} ${monthShort(strings, time.month)} ${time.year}, '
      '${time.hour}:$minute';
}

String formatCheckedAt(
  DateTime time, {
  DateTime? now,
  AppLocalizations? l10n,
}) {
  return '${relativeDate(time.millisecondsSinceEpoch, now: now, l10n: l10n)}, '
      '${formatClock(time)}';
}
