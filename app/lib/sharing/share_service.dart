import 'package:flutter/services.dart';

/// Directory under the app's support/files directory where decrypted share
/// temp files live. Native cleanup sweeps it on startup.
const String shareTempDirectoryName = 'orbit-tmp';

const String _fallbackMimeType = 'application/octet-stream';

const Map<String, String> _mimeTypesByExtension = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'svg': 'image/svg+xml',
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'f4v': 'video/mp4',
  'mov': 'video/quicktime',
  'qt': 'video/quicktime',
  'webm': 'video/webm',
  'mkv': 'video/x-matroska',
  'mk3d': 'video/x-matroska',
  'avi': 'video/x-msvideo',
  'divx': 'video/x-msvideo',
  'wmv': 'video/x-ms-wmv',
  'asf': 'video/x-ms-asf',
  '3gp': 'video/3gpp',
  '3g2': 'video/3gpp2',
  'ts': 'video/mp2t',
  'm2ts': 'video/mp2t',
  'mts': 'video/mp2t',
  'flv': 'video/x-flv',
  'mpg': 'video/mpeg',
  'mpeg': 'video/mpeg',
  'm2v': 'video/mpeg',
  'vob': 'video/mpeg',
  'ogv': 'video/ogg',
  'mka': 'audio/x-matroska',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'm4b': 'audio/mp4',
  'wav': 'audio/wav',
  'wave': 'audio/wav',
  'ogg': 'audio/ogg',
  'oga': 'audio/ogg',
  'flac': 'audio/flac',
  'aac': 'audio/aac',
  'opus': 'audio/ogg',
  'amr': 'audio/amr',
  'awb': 'audio/amr-wb',
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'odp': 'application/vnd.oasis.opendocument.presentation',
  'txt': 'text/plain',
  'log': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
  'xml': 'application/xml',
  'html': 'text/html',
  'htm': 'text/html',
  'zip': 'application/zip',
  'rar': 'application/vnd.rar',
  '7z': 'application/x-7z-compressed',
  'tar': 'application/x-tar',
  'gz': 'application/gzip',
  'apk': 'application/vnd.android.package-archive',
  'epub': 'application/epub+zip',
  'rtf': 'application/rtf',
};

/// Best-effort MIME type from a file name or path. Falls back to
/// `application/octet-stream` for unknown extensions.
String mimeTypeForName(String name) {
  final normalized = name.replaceAll('\\', '/');
  final base = normalized.substring(normalized.lastIndexOf('/') + 1);
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return _fallbackMimeType;
  final extension = base.substring(dot + 1).toLowerCase();
  return _mimeTypesByExtension[extension] ?? _fallbackMimeType;
}

/// A decrypted temp file under [shareTempDirectoryName] to share or open.
class ShareFile {
  const ShareFile({required this.path, this.mimeType});

  final String path;
  final String? mimeType;
}

/// User-facing failure from the native outbound share/open bridge.
class ShareException implements Exception {
  const ShareException(this.code, this.message);

  factory ShareException.fromPlatformException(PlatformException error) {
    return ShareException(error.code, _friendlyMessage(error.code));
  }

  final String code;
  final String message;

  static String _friendlyMessage(String code) {
    switch (code) {
      case 'bad_path':
        return 'That file is not available to share.';
      case 'bad_args':
        return 'Those files could not be shared.';
      case 'no_handler':
        return 'No app can handle this file.';
      case 'share_failed':
        return 'Those files could not be shared.';
      case 'open_failed':
        return 'That file could not be opened.';
      default:
        return 'Sharing is not available right now.';
    }
  }

  @override
  String toString() => 'ShareException($code): $message';
}

/// Native outbound share/open bridge backed by a read-only FileProvider scoped
/// to the app's `orbit-tmp` directory.
class ShareService {
  ShareService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'orbit/share_out';
  static const int _maxShareFiles = 50;

  final MethodChannel _channel;

  Future<bool> shareFiles(List<ShareFile> files, {String? title}) async {
    if (files.isEmpty) {
      throw ArgumentError.value(
        files,
        'files',
        'At least one file is required.',
      );
    }
    if (files.length > _maxShareFiles) {
      throw ArgumentError.value(
        files.length,
        'files',
        'At most $_maxShareFiles files can be shared.',
      );
    }
    for (final file in files) {
      if (file.path.trim().isEmpty) {
        throw ArgumentError.value(
          file.path,
          'files',
          'Share file path must not be empty.',
        );
      }
    }
    try {
      final result = await _channel.invokeMethod<bool>('shareFiles', {
        'paths': [for (final file in files) file.path],
        'mimeTypes': [for (final file in files) file.mimeType],
        'title': title,
      });
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      throw ShareException.fromPlatformException(error);
    }
  }

  Future<bool> openFile(ShareFile file) async {
    if (file.path.trim().isEmpty) {
      throw ArgumentError.value(
        file.path,
        'file',
        'File path must not be empty.',
      );
    }
    try {
      final result = await _channel.invokeMethod<bool>('openFile', {
        'path': file.path,
        'mimeType': file.mimeType,
      });
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      throw ShareException.fromPlatformException(error);
    }
  }

  Future<void> cleanupShared() async {
    try {
      await _channel.invokeMethod<bool>('cleanupShared');
    } on MissingPluginException {
      // No native side (tests and non-Android): nothing to clean.
    } on PlatformException catch (error) {
      throw ShareException.fromPlatformException(error);
    }
  }
}
