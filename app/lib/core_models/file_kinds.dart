import 'package:path/path.dart' as p;

/// File extension groups shared by the index summary and the UI filters so
/// both always agree on what counts as an image, video, audio, or document.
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

const Set<String> videoExtensions = {
  '.mp4',
  '.mov',
  '.mkv',
  '.webm',
  '.avi',
  '.m4v',
  '.3gp',
  '.mpg',
  '.mpeg',
};

const Set<String> audioExtensions = {
  '.mp3',
  '.m4a',
  '.wav',
  '.aac',
  '.ogg',
  '.flac',
  '.opus',
  '.amr',
};

const Set<String> documentExtensions = {
  '.txt',
  '.md',
  '.markdown',
  '.log',
  '.csv',
  '.tsv',
  '.json',
  '.jsonc',
  '.yaml',
  '.yml',
  '.xml',
  '.svg',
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
  '.rtf',
  '.epub',
};

enum FileCategory { images, videos, audio, documents, other }

String lowerExtensionOf(String name) => p.extension(name).toLowerCase();

FileCategory categoryForExtension(String extension) {
  if (photoExtensions.contains(extension)) return FileCategory.images;
  if (videoExtensions.contains(extension)) return FileCategory.videos;
  if (audioExtensions.contains(extension)) return FileCategory.audio;
  if (documentExtensions.contains(extension)) return FileCategory.documents;
  return FileCategory.other;
}

/// Indexed extension for a node row: empty for folders, lowercase extension
/// with the leading dot for files.
String indexedExtensionFor(String name, int kindIndex) =>
    kindIndex == 0 ? '' : lowerExtensionOf(name);
