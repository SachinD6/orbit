import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'update_service.dart';

enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  awaitingPermission,
  installing,
  error,
}

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.release,
    this.currentVersion,
    this.downloadedBytes = 0,
    this.totalBytes,
    this.apkPath,
    this.dismissed = false,
    this.error,
  });

  static const Object _unset = Object();

  final UpdatePhase phase;
  final UpdateRelease? release;
  final String? currentVersion;
  final int downloadedBytes;
  final int? totalBytes;
  final String? apkPath;
  final bool dismissed;
  final String? error;

  bool get showBanner =>
      phase == UpdatePhase.available && release != null && !dismissed;

  double? get progress {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (downloadedBytes / total).clamp(0.0, 1.0).toDouble();
  }

  UpdateState copyWith({
    UpdatePhase? phase,
    Object? release = _unset,
    Object? currentVersion = _unset,
    int? downloadedBytes,
    Object? totalBytes = _unset,
    Object? apkPath = _unset,
    bool? dismissed,
    Object? error = _unset,
  }) {
    return UpdateState(
      phase: phase ?? this.phase,
      release:
          identical(release, _unset) ? this.release : release as UpdateRelease?,
      currentVersion: identical(currentVersion, _unset)
          ? this.currentVersion
          : currentVersion as String?,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes:
          identical(totalBytes, _unset) ? this.totalBytes : totalBytes as int?,
      apkPath: identical(apkPath, _unset) ? this.apkPath : apkPath as String?,
      dismissed: dismissed ?? this.dismissed,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>(
  (ref) => UpdateController(ref.watch(updateServiceProvider)),
);

String displayOrbitVersion(String value) {
  final trimmed = value.trim();
  if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
    return trimmed.substring(1);
  }
  return trimmed;
}

String updateTileSubtitle(UpdateState state) {
  return switch (state.phase) {
    UpdatePhase.idle => 'Check for updates',
    UpdatePhase.checking => 'Checking...',
    UpdatePhase.upToDate => "You're on the latest version",
    UpdatePhase.available => state.release == null
        ? 'Update available'
        : 'Update to ${state.release!.version} available',
    UpdatePhase.downloading => 'Downloading update...',
    UpdatePhase.readyToInstall => 'Update downloaded',
    UpdatePhase.awaitingPermission => 'Allow app installs to continue',
    UpdatePhase.installing => 'Opening installer...',
    UpdatePhase.error => "Couldn't check for updates. Tap to retry.",
  };
}

class UpdateController extends StateNotifier<UpdateState> {
  UpdateController(this._service) : super(const UpdateState());

  final UpdateService _service;
  bool _checking = false;
  bool _downloading = false;
  bool _installing = false;

  Future<void> checkForUpdate({bool silent = false}) async {
    if (_checking) return;
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.readyToInstall ||
        state.phase == UpdatePhase.awaitingPermission ||
        state.phase == UpdatePhase.installing) {
      return;
    }
    _checking = true;
    final previous = state;
    if (!silent) {
      state = state.copyWith(phase: UpdatePhase.checking, error: null);
    }
    try {
      final version = await _service.getCurrentVersion();
      if (!mounted) return;
      if (version == null) {
        if (!silent) {
          state = state.copyWith(
            phase: UpdatePhase.error,
            error: "Couldn't check for updates.",
          );
        }
        return;
      }
      final release = await _service.checkForUpdate(version);
      if (!mounted) return;
      if (release == null) {
        state = state.copyWith(
          phase: UpdatePhase.upToDate,
          currentVersion: version,
          release: null,
          downloadedBytes: 0,
          totalBytes: null,
          apkPath: null,
          error: null,
        );
      } else {
        final sameRelease = previous.release?.version == release.version;
        state = state.copyWith(
          phase: UpdatePhase.available,
          currentVersion: version,
          release: release,
          downloadedBytes: 0,
          totalBytes: release.assetSize,
          apkPath: null,
          error: null,
          dismissed: sameRelease && previous.dismissed,
        );
      }
    } on Object {
      if (!mounted) return;
      if (!silent) {
        state = state.copyWith(
          phase: UpdatePhase.error,
          error: "Couldn't check for updates.",
        );
      }
    } finally {
      _checking = false;
    }
  }

  void dismissBanner() {
    if (state.release == null) return;
    state = state.copyWith(dismissed: true);
  }

  Future<void> startUpdate() async {
    final release = state.release;
    if (release == null || _downloading || _installing) return;
    if (state.phase == UpdatePhase.awaitingPermission ||
        state.phase == UpdatePhase.installing) {
      return;
    }
    await _downloadAndInstall(release);
  }

  Future<void> _downloadAndInstall(UpdateRelease release) async {
    _downloading = true;
    state = state.copyWith(
      phase: UpdatePhase.downloading,
      downloadedBytes: 0,
      totalBytes: release.assetSize,
      apkPath: null,
      error: null,
    );
    try {
      final file = await _service.download(
        release,
        onProgress: (received, total) {
          if (!mounted) return;
          state = state.copyWith(
            phase: UpdatePhase.downloading,
            downloadedBytes: received,
            totalBytes: total,
          );
        },
      );
      if (!mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.readyToInstall,
        apkPath: file.path,
        error: null,
      );
      _downloading = false;
      await _install();
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.error,
        error: _errorMessage(error, "Couldn't download the update."),
        apkPath: null,
      );
    } finally {
      _downloading = false;
    }
  }

  Future<void> installDownloaded() async {
    if (state.phase != UpdatePhase.readyToInstall) return;
    await _install();
  }

  Future<void> _install() async {
    final path = state.apkPath;
    if (path == null || _installing) return;
    _installing = true;
    try {
      if (!_isUsableApk(path)) {
        if (!mounted) return;
        state = state.copyWith(
          phase: UpdatePhase.error,
          error: 'The downloaded update is no longer available.',
          apkPath: null,
        );
        return;
      }
      var allowed = false;
      try {
        allowed = await _service.canInstallPackages();
      } on Object {
        allowed = false;
      }
      if (!mounted) return;
      if (!allowed) {
        state = state.copyWith(
          phase: UpdatePhase.awaitingPermission,
          error: null,
        );
        try {
          await _service.openInstallPermissionSettings();
        } on Object {
          // The sheet still explains how to grant install permission.
        }
        return;
      }
      state = state.copyWith(phase: UpdatePhase.installing, error: null);
      final launched = await _service.installApk(path);
      if (!mounted) return;
      if (!launched) {
        state = state.copyWith(
          phase: UpdatePhase.error,
          error: "Couldn't start the installer.",
        );
      }
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.error,
        error: _errorMessage(error, "Couldn't start the installer."),
      );
    } finally {
      _installing = false;
    }
  }

  bool _isUsableApk(String path) {
    try {
      final file = File(path);
      if (file.lengthSync() <= 0) return false;
      final handle = file.openSync();
      handle.closeSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> openPermissionSettings() async {
    try {
      await _service.openInstallPermissionSettings();
    } on Object {
      // Opening the system screen is best effort.
    }
  }

  Future<void> onAppResumed() async {
    if (state.phase == UpdatePhase.installing) {
      if (!_installing) {
        state = state.copyWith(phase: UpdatePhase.readyToInstall);
      }
      return;
    }
    if (state.phase != UpdatePhase.awaitingPermission) return;
    var allowed = false;
    try {
      allowed = await _service.canInstallPackages();
    } on Object {
      allowed = false;
    }
    if (!mounted || !allowed) return;
    await _install();
  }

  Future<void> retry() async {
    final current = state;
    if (current.phase != UpdatePhase.error) return;
    if (current.release == null) {
      await checkForUpdate();
      return;
    }
    final path = current.apkPath;
    if (path != null) {
      if (_isUsableApk(path)) {
        await _install();
      } else {
        state = state.copyWith(apkPath: null);
        await startUpdate();
      }
    } else {
      await startUpdate();
    }
  }

  String _errorMessage(Object error, String fallback) {
    if (error is UpdateException && error.message.isNotEmpty) {
      return error.message;
    }
    if (error is PlatformException) return fallback;
    return fallback;
  }
}
