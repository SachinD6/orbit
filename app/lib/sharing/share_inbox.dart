import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class SharedFile {
  const SharedFile({required this.path, required this.name});

  final String path;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is SharedFile && other.path == path && other.name == name;

  @override
  int get hashCode => Object.hash(path, name);

  @override
  String toString() => 'SharedFile(path: $path, name: $name)';
}

/// Inbound Android shares copied by MainActivity into cacheDir/shared.
///
/// Boundary guard: only existing files under that directory are emitted.
/// Shares arriving before a listener subscribes are buffered here.
class ShareInbox {
  ShareInbox({
    MethodChannel? channel,
    Future<Directory> Function()? sharedDirectory,
  })  : _channel = channel ?? const MethodChannel('orbit/share_inbox'),
        _sharedDirectory = sharedDirectory ?? _defaultSharedDirectory {
    _controller =
        StreamController<SharedFile>.broadcast(onListen: _flushBuffered);
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  final MethodChannel _channel;
  final Future<Directory> Function() _sharedDirectory;
  late final StreamController<SharedFile> _controller;
  final List<SharedFile> _buffered = [];

  Future<Directory>? _sharedRootFuture;
  Future<void>? _startFuture;
  var _disposed = false;

  Stream<SharedFile> get stream => _controller.stream;

  Future<void> start() => _startFuture ??= _drainPendingShares();

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    _buffered.clear();
    await _controller.close();
  }

  static Future<Directory> _defaultSharedDirectory() async {
    final cache = await getTemporaryDirectory();
    return Directory(p.join(cache.path, 'shared'));
  }

  Future<void> _drainPendingShares() async {
    if (_disposed) return;
    try {
      final raw = await _channel.invokeMethod<Object?>('getPendingShares');
      _emitAll(await _validFiles(raw));
    } on MissingPluginException {
      // No native side (tests and non-Android): nothing is pending.
    } on PlatformException {
      // Live shares can still arrive through onSharedFiles.
    }
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method != 'onSharedFiles') return null;
    _emitAll(await _validFiles(call.arguments));
    return null;
  }

  Future<List<SharedFile>> _validFiles(Object? raw) async {
    if (raw is! List) return const [];
    final root = await _sharedRoot();
    final String resolvedRoot;
    try {
      resolvedRoot = p.normalize(await root.resolveSymbolicLinks());
    } on FileSystemException {
      // The cache directory can be cleared between a share and app start.
      // A missing inbox simply has no pending files.
      return const <SharedFile>[];
    }
    final files = <SharedFile>[];
    for (final entry in raw) {
      final file = await _validFile(entry, resolvedRoot);
      if (file != null) files.add(file);
    }
    return files;
  }

  Future<Directory> _sharedRoot() {
    return _sharedRootFuture ??= _resolveSharedRoot();
  }

  Future<Directory> _resolveSharedRoot() async {
    final dir = await _sharedDirectory();
    return Directory(p.normalize(p.absolute(dir.path)));
  }

  Future<SharedFile?> _validFile(Object? entry, String resolvedRoot) async {
    final parsed = _parse(entry);
    if (parsed == null) return null;
    final source = File(parsed.path);
    if (!await source.exists()) return null;
    final String resolved;
    try {
      resolved = p.normalize(await source.resolveSymbolicLinks());
    } on FileSystemException {
      return null;
    }
    if (!p.isWithin(resolvedRoot, resolved)) return null;
    return SharedFile(path: resolved, name: parsed.name);
  }

  SharedFile? _parse(Object? entry) {
    if (entry is! Map) return null;
    final rawPath = entry['path'];
    final rawName = entry['name'];
    if (rawPath is! String || rawName is! String) return null;
    final path = p.normalize(p.absolute(rawPath.trim()));
    if (path.isEmpty) return null;
    final name = _safeName(rawName);
    if (name.isEmpty) return null;
    return SharedFile(path: path, name: name);
  }

  String _safeName(String rawName) {
    final base = rawName.trim().replaceAll('\\', '/').split('/').last.trim();
    return base.isEmpty ? 'shared-file' : base;
  }

  void _emitAll(List<SharedFile> files) {
    for (final file in files) {
      if (_disposed || _controller.isClosed) return;
      if (_controller.hasListener) {
        _controller.add(file);
      } else {
        _buffered.add(file);
      }
    }
  }

  void _flushBuffered() {
    if (_buffered.isEmpty || _controller.isClosed) return;
    final pending = List<SharedFile>.of(_buffered);
    _buffered.clear();
    for (final file in pending) {
      _controller.add(file);
    }
  }
}
