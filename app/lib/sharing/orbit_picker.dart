import 'package:flutter/services.dart';

/// One document returned by the Android Storage Access Framework picker.
/// [stagedPath] is only set when the provider did not report a size and the
/// native side copied the file into cache once.
class PickedDocument {
  const PickedDocument({
    required this.uri,
    required this.name,
    required this.size,
    this.stagedPath,
  });

  final String uri;
  final String name;
  final int size;
  final String? stagedPath;
}

/// Bridge to the native document picker and streaming stager.
///
/// [pick] returns immediately after selection with content URIs. [stage]
/// copies one URI straight into Orbit's staging temp file with a 1 MiB buffer
/// and computes the dedup HMAC-SHA256 hex digest in the same pass. Progress is
/// delivered through `onStageProgress` at most every 150 ms.
class OrbitPicker {
  OrbitPicker({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String channelName = 'orbit/picker';
  final MethodChannel _channel;
  final Map<String, void Function(int bytes)> _progress = {};

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method != 'onStageProgress') return null;
    final arguments = call.arguments;
    if (arguments is! Map) return null;
    final jobId = arguments['jobId'];
    final bytes = arguments['bytes'];
    if (jobId is String && bytes is num) {
      _progress[jobId]?.call(bytes.toInt());
    }
    return null;
  }

  Future<List<PickedDocument>> pick() async {
    final raw = await _channel.invokeMethod<Object?>('pickFiles');
    final documents = <PickedDocument>[];
    if (raw is! List) return documents;
    for (final item in raw) {
      if (item is! Map) continue;
      final uri = item['uri'];
      final name = item['name'];
      final size = item['size'];
      final path = item['path'];
      if (uri is! String || name is! String || size is! num) continue;
      documents.add(
        PickedDocument(
          uri: uri,
          name: name,
          size: size.toInt(),
          stagedPath: path is String && path.isNotEmpty ? path : null,
        ),
      );
    }
    return documents;
  }

  /// Opens Android's Storage Access Framework folder picker and returns the
  /// human-readable folder path for the persisted tree grant.
  Future<String?> pickDirectory() async {
    final raw = await _channel.invokeMethod<Object?>('pickDirectory');
    if (raw is Map && raw['path'] is String) return raw['path'] as String;
    return null;
  }

  /// Lists files under a previously picked tree folder. Returns null when the
  /// path has no persisted SAF grant, so callers can fall back to plain paths.
  Future<List<Map<String, Object?>>?> scanDirectory(String path) async {
    final raw = await _channel.invokeMethod<Object?>(
      'scanDirectory',
      {'path': path},
    );
    if (raw == null) return null;
    if (raw is! List) return const <Map<String, Object?>>[];
    return [
      for (final item in raw)
        if (item is Map) Map<String, Object?>.from(item),
    ];
  }

  Future<String> stage({
    required String jobId,
    required String uri,
    required String destinationPath,
    required List<int> hashKey,
    required void Function(int bytes) onProgress,
  }) async {
    _progress[jobId] = onProgress;
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'stageUri',
        {
          'jobId': jobId,
          'uri': uri,
          'dest': destinationPath,
          'hashKey': Uint8List.fromList(hashKey),
        },
      );
      if (raw is Map && raw['hash'] is String) {
        return raw['hash'] as String;
      }
      throw StateError('Staging returned no hash.');
    } finally {
      _progress.remove(jobId);
    }
  }

  Future<void> cancelStage(String jobId) async {
    try {
      await _channel.invokeMethod<Object?>('cancelStage', {'jobId': jobId});
    } on MissingPluginException {
      // Non-Android test hosts have no native stager.
    } on PlatformException {
      // The copy thread will stop on its own or already finished.
    }
  }

  /// Releases the persistable read grant for an abandoned [uri].
  Future<void> release(String uri) async {
    try {
      await _channel.invokeMethod<Object?>('releaseUri', {'uri': uri});
    } on MissingPluginException {
      // Non-Android test hosts have no native picker bridge.
    } on PlatformException {
      // The provider may not have granted persistable access.
    }
  }
}
