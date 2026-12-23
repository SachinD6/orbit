import 'package:flutter/material.dart';

import '../core_models/file_kinds.dart' as kinds;
import '../core_models/file_kinds.dart' show FileFilter;
import '../l10n/l10n.dart';
import 'orbit_icons.dart';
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
  const FileVisual(this.glyph, this.tint);

  final OrbitGlyph glyph;
  final Color tint;
}

/// Category hues tuned to clear 4.5:1 on the canvas, surface and raised
/// focus blocks in both themes (`#F3F5F9`, `#E8EDF5`, `#FFFFFF` light and
/// `#080808`, `#15171B`, `#1D2026` dark). Icon color only. Text keeps the
/// theme text colors.
Color categoryTint(kinds.FileCategory category) => switch (category) {
      kinds.FileCategory.images =>
        OrbitColors.isDark ? const Color(0xFF7FB0F8) : const Color(0xFF1D4ED8),
      kinds.FileCategory.videos =>
        OrbitColors.isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
      kinds.FileCategory.audio =>
        OrbitColors.isDark ? const Color(0xFF67E8F9) : const Color(0xFF0C6680),
      kinds.FileCategory.documents =>
        OrbitColors.isDark ? const Color(0xFFF7BD52) : const Color(0xFF9A4406),
      kinds.FileCategory.other =>
        OrbitColors.isDark ? const Color(0xFFA6B4C8) : const Color(0xFF475569),
    };

OrbitGlyph fileGlyph(String name, {bool folder = false}) {
  if (folder) return OrbitGlyph.folder;
  final extension = kinds.lowerExtensionOf(name);
  if (kinds.photoExtensions.contains(extension)) return OrbitGlyph.image;
  if (kinds.videoExtensions.contains(extension)) return OrbitGlyph.movie;
  if (kinds.audioExtensions.contains(extension)) return OrbitGlyph.musicNote;
  if (kinds.documentExtensions.contains(extension)) {
    return OrbitGlyph.document;
  }
  return OrbitGlyph.file;
}

FileVisual fileVisual(String name, {bool folder = false}) {
  if (folder) return FileVisual(OrbitGlyph.folder, OrbitColors.accent);
  final extension = kinds.lowerExtensionOf(name);
  if (kinds.photoExtensions.contains(extension)) {
    return FileVisual(
      OrbitGlyph.image,
      categoryTint(kinds.FileCategory.images),
    );
  }
  if (kinds.videoExtensions.contains(extension)) {
    return FileVisual(
      OrbitGlyph.movie,
      categoryTint(kinds.FileCategory.videos),
    );
  }
  if (kinds.audioExtensions.contains(extension)) {
    return FileVisual(
      OrbitGlyph.musicNote,
      categoryTint(kinds.FileCategory.audio),
    );
  }
  if (kinds.documentExtensions.contains(extension)) {
    return FileVisual(
      OrbitGlyph.document,
      categoryTint(kinds.FileCategory.documents),
    );
  }
  return FileVisual(
    OrbitGlyph.file,
    categoryTint(kinds.FileCategory.other),
  );
}

OrbitGlyph filterGlyph(FileFilter filter) => switch (filter) {
      FileFilter.all => OrbitGlyph.folder,
      FileFilter.images => OrbitGlyph.image,
      FileFilter.videos => OrbitGlyph.movie,
      FileFilter.audio => OrbitGlyph.musicNote,
      FileFilter.documents => OrbitGlyph.document,
      FileFilter.other => OrbitGlyph.file,
    };

/// Thin outline glyphs for home category cards and other custom-icon surfaces.
OrbitGlyph pinnedCategoryGlyph(FileFilter filter) => filterGlyph(filter);

/// Legacy Material fallbacks. Prefer [filterGlyph] and [pinnedCategoryGlyph].
IconData filterIcon(FileFilter filter) => switch (filter) {
      FileFilter.all => Icons.folder_rounded,
      FileFilter.images => Icons.image_rounded,
      FileFilter.videos => Icons.movie_rounded,
      FileFilter.audio => Icons.music_note_rounded,
      FileFilter.documents => Icons.description_rounded,
      FileFilter.other => Icons.insert_drive_file_rounded,
    };

IconData pinnedCategoryIcon(FileFilter filter) => switch (filter) {
      FileFilter.all => Icons.folder_outlined,
      FileFilter.images => Icons.image_outlined,
      FileFilter.videos => Icons.movie_outlined,
      FileFilter.audio => Icons.music_note_outlined,
      FileFilter.documents => Icons.description_outlined,
      FileFilter.other => Icons.insert_drive_file_outlined,
    };

Color filterTint(FileFilter filter) => switch (filter) {
      FileFilter.all => OrbitColors.accent,
      FileFilter.images => categoryTint(kinds.FileCategory.images),
      FileFilter.videos => categoryTint(kinds.FileCategory.videos),
      FileFilter.audio => categoryTint(kinds.FileCategory.audio),
      FileFilter.documents => categoryTint(kinds.FileCategory.documents),
      FileFilter.other => categoryTint(kinds.FileCategory.other),
    };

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

String weekdayShort(AppLocalizations l10n, int weekday) => switch (weekday) {
      DateTime.monday => l10n.weekdayMonShort,
      DateTime.tuesday => l10n.weekdayTueShort,
      DateTime.wednesday => l10n.weekdayWedShort,
      DateTime.thursday => l10n.weekdayThuShort,
      DateTime.friday => l10n.weekdayFriShort,
      DateTime.saturday => l10n.weekdaySatShort,
      _ => l10n.weekdaySunShort,
    };

/// Timeline section heading, weekday first: "Sun, 13 Dec".
String formatTimelineDate(int millis, {AppLocalizations? l10n}) {
  final strings = l10n ?? fallbackLocalizations();
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${weekdayShort(strings, date.weekday)}, ${date.day} '
      '${monthShort(strings, date.month)}';
}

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
