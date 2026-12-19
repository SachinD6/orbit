import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/liquid_glass.dart';
import '../ui/tokens.dart';
import '../vault/playback_store.dart';
import '../vault/vault_service.dart';
import 'media_tracks.dart';
import 'orbit_player.dart';

/// Builds the platform player for a loopback URL. Tests can swap it out.
typedef Media3PlayerFactory = OrbitMedia3Player Function();

enum _MediaStage { loading, ready, error }

enum _VideoFit {
  contain('Contain'),
  cover('Cover'),
  fill('Fill'),
  ratio169('16:9'),
  ratio43('4:3');

  const _VideoFit(this.label);

  final String label;
}

String _videoFitLabel(_VideoFit fit, AppLocalizations l10n) => switch (fit) {
      _VideoFit.contain => l10n.mediaFitContain,
      _VideoFit.cover => l10n.mediaFitCover,
      _VideoFit.fill => l10n.mediaFitFill,
      _VideoFit.ratio169 => fit.label,
      _VideoFit.ratio43 => fit.label,
    };

const playbackSpeeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

String formatPlaybackSpeed(double speed) {
  final text = speed == speed.roundToDouble()
      ? speed.toStringAsFixed(0)
      : speed.toString();
  return '${text}x';
}

/// Redacts loopback URLs, tokens, and local filesystem paths from error text.
String sanitizeMediaError(String raw) {
  var text = raw.trim();
  text = text.replaceAll(
    RegExp(
      r'https?://(?:127\.0\.0\.1|localhost|\[::1\])(?::\d+)?[^\s]*',
      caseSensitive: false,
    ),
    '[redacted local URL]',
  );
  text = text.replaceAll(
    RegExp(r'https?://[^\s]+', caseSensitive: false),
    '[redacted URL]',
  );
  text = text.replaceAll(
    RegExp(r'\b127\.0\.0\.1(?::\d+)?(?:/\S*)?'),
    '[redacted local URL]',
  );
  text = text.replaceAll(
    RegExp(r'file://[^\s]+', caseSensitive: false),
    '[redacted path]',
  );
  text = text.replaceAll(
    RegExp(
      r'(?:/Users/|/home/|/data/|/storage/|/var/|/tmp/|/private/|/mnt/|/sdcard/)[^\s,;:)\]]*',
    ),
    '[redacted path]',
  );
  text = text.replaceAll(
    RegExp(r'\b[A-Za-z]:\\[^\s,;:)\]]*'),
    '[redacted path]',
  );
  text = text.replaceAll(
    RegExp(r'token\s*[=:]\s*[^\s&,;)\]]+', caseSensitive: false),
    'token=[redacted]',
  );
  text = text.replaceAllMapped(
    RegExp(r'\b[A-Za-z0-9_-]{24,}\b'),
    (_) => '[redacted]',
  );
  return text.isEmpty ? 'No further details.' : text;
}

class MediaView extends ConsumerStatefulWidget {
  const MediaView({
    super.key,
    required this.nodeId,
    required this.name,
    this.media3PlayerFactory,
    this.playbackStore,
    this.onControlsVisibilityChanged,
  });

  final String nodeId;
  final String name;

  /// Notifies the parent viewer when video controls show or hide so its chrome
  /// can fade with the player like a native video app.
  final ValueChanged<bool>? onControlsVisibilityChanged;

  @visibleForTesting
  final Media3PlayerFactory? media3PlayerFactory;

  /// Optional store override for tests; production reads [databaseProvider].
  final PlaybackPositionStore? playbackStore;

  @override
  ConsumerState<MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends ConsumerState<MediaView>
    with WidgetsBindingObserver {
  static const _autoHideDelay = Duration(seconds: 3);
  static const _saveInterval = Duration(seconds: 5);
  static const _doubleTapWindow = Duration(milliseconds: 300);
  static const _hintDuration = Duration(milliseconds: 900);

  _MediaStage _stage = _MediaStage.loading;
  MediaStreamHandle? _handle;
  OrbitMedia3Player? _player;
  final ValueNotifier<OrbitPlayerState> _playerState =
      ValueNotifier(const OrbitPlayerState());
  PlaybackPositionStore? _playbackStore;
  int _attempt = 0;
  var _controlsVisible = true;
  var _muted = false;
  var _locked = false;
  var _fullscreen = false;
  var _completed = false;
  var _seeking = false;
  var _scrubbing = false;
  var _volumeDragging = false;
  var _longPressActive = false;
  var _wasPlaying = false;
  var _inPip = false;
  var _pipAvailable = false;
  var _backgroundActive = false;
  var _speed = 1.0;
  var _volume = 1.0;
  var _lastAudibleVolume = 1.0;
  _VideoFit _fit = _VideoFit.contain;
  String? _errorDetail;
  String? _gestureHint;
  Timer? _autoHideTimer;
  Timer? _hintTimer;
  Timer? _playbackSaveTimer;
  DateTime? _lastTapAt;
  Offset? _lastTapPosition;
  Duration? _scrubStartPosition;
  double? _scrubStartX;
  double? _scrubWidth;
  double _volumeStart = 1;
  double _volumeStartY = 0;
  double _volumeHeight = 1;
  final ValueNotifier<double?> _seekDraft = ValueNotifier<double?>(null);
  final GlobalKey _stackKey = GlobalKey();

  bool get _isVideo =>
      mediaContentTypeFor(widget.name)?.startsWith('video/') ?? false;

  void _notifyChromeVisibility(bool visible) {
    widget.onControlsVisibilityChanged?.call(visible);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playbackStore = widget.playbackStore ?? _resolvePlaybackStore();
    _open();
  }

  PlaybackPositionStore? _resolvePlaybackStore() {
    try {
      return PlaybackPositionStore(ref.read(databaseProvider));
    } on Object {
      return null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attempt++;
    _cancelAutoHide();
    _cancelHint();
    _playbackSaveTimer?.cancel();
    _playbackSaveTimer = null;
    if (_player != null) unawaited(_savePosition(force: true));
    if (_fullscreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
      );
    }
    _release();
    _seekDraft.dispose();
    _playerState.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_pauseForLifecycle());
    }
  }

  OrbitMedia3Player _createPlayer() {
    final factory = widget.media3PlayerFactory;
    if (factory != null) return factory();
    return OrbitMedia3Player();
  }

  Future<void> _open({bool retry = false}) async {
    final attempt = ++_attempt;
    if (retry) _resetForRetry();
    MediaStreamHandle? handle;
    OrbitMedia3Player? player;
    try {
      handle = await ref.read(vaultServiceProvider).openMediaStream(
            widget.nodeId,
          );
      if (!mounted || attempt != _attempt) {
        await _stopQuietly(handle);
        return;
      }
      player = _createPlayer();
      player.addListener(_onPlayerChanged);
      _player = player;
      _playerState.value = player.state;
      final textureId = await player.create();
      if (!mounted || attempt != _attempt) {
        await _abandonPlayer(player);
        await _stopQuietly(handle);
        return;
      }
      if (textureId == null || !player.available) {
        throw StateError('Playback failed.');
      }
      final savedMs = await _readSavedPositionMs();
      if (!mounted || attempt != _attempt) {
        await _abandonPlayer(player);
        await _stopQuietly(handle);
        return;
      }
      final startPosition = savedMs != null && savedMs > 5000
          ? Duration(milliseconds: savedMs)
          : Duration.zero;
      final opened = await player.open(
        handle.url,
        startPosition: startPosition,
        autoPlay: false,
      );
      if (!mounted || attempt != _attempt) {
        await _abandonPlayer(player);
        await _stopQuietly(handle);
        return;
      }
      if (!opened) {
        throw StateError(player.state.error ?? 'Playback failed.');
      }
      if (player.state.hasError) {
        throw StateError(player.state.error!);
      }
      final afterOpen = player.state;
      if (startPosition > Duration.zero &&
          savedMs != null &&
          afterOpen.duration > Duration.zero &&
          savedMs >= afterOpen.duration.inMilliseconds - 10000) {
        await player.seekTo(Duration.zero);
        if (!mounted || attempt != _attempt) {
          await _abandonPlayer(player);
          await _stopQuietly(handle);
          return;
        }
      }
      final played = await player.play();
      if (!mounted || attempt != _attempt) {
        await _abandonPlayer(player);
        await _stopQuietly(handle);
        return;
      }
      if (!played) {
        throw StateError(player.state.error ?? 'Playback failed.');
      }
      _handle = handle;
      final ready = player.state;
      _wasPlaying = ready.playing;
      _completed = ready.ended ||
          (!ready.playing &&
              ready.duration > Duration.zero &&
              ready.position >=
                  ready.duration - const Duration(milliseconds: 500));
      _inPip = ready.pip;
      _pipAvailable = player.available && _isVideo;
      if (!mounted) return;
      setState(() => _stage = _MediaStage.ready);
      _syncSaveTimer(_wasPlaying && !_completed);
      if (_isVideo) _armAutoHide();
    } on Object catch (error) {
      final stale = !mounted || attempt != _attempt;
      if (player != null) {
        await _abandonPlayer(player);
      }
      if (handle != null) {
        if (identical(_handle, handle)) _handle = null;
        await _stopQuietly(handle);
      }
      if (stale || !mounted || attempt != _attempt) return;
      setState(() {
        _stage = _MediaStage.error;
        _errorDetail = _describeError(error);
      });
    }
  }

  void _resetForRetry() {
    _seekDraft.value = null;
    _playerState.value = const OrbitPlayerState();
    _cancelAutoHide();
    _cancelHint();
    _playbackSaveTimer?.cancel();
    _playbackSaveTimer = null;
    setState(() {
      _stage = _MediaStage.loading;
      _controlsVisible = true;
      _muted = false;
      _locked = false;
      _fullscreen = false;
      _completed = false;
      _seeking = false;
      _scrubbing = false;
      _volumeDragging = false;
      _longPressActive = false;
      _inPip = false;
      _pipAvailable = false;
      _backgroundActive = false;
      _speed = 1.0;
      _volume = 1.0;
      _lastAudibleVolume = 1.0;
      _fit = _VideoFit.contain;
      _errorDetail = null;
      _gestureHint = null;
      _lastTapAt = null;
      _lastTapPosition = null;
    });
    _notifyChromeVisibility(true);
  }

  String _describeError(Object error) {
    if (error is PlatformException) {
      return [
        if (error.code.isNotEmpty) error.code,
        if (error.message != null && error.message!.isNotEmpty) error.message!,
        if (error.details != null) '${error.details}',
      ].join(': ');
    }
    return error.toString();
  }

  Future<int?> _readSavedPositionMs() async {
    final store = _playbackStore;
    if (store == null) return null;
    try {
      return (await store.positionFor(widget.nodeId))?.positionMs;
    } on Object {
      return null;
    }
  }

  Future<void> _savePosition({bool force = false}) async {
    final store = _playbackStore;
    final player = _player;
    if (store == null || player == null) return;
    final state = player.state;
    final positionMs = state.position.inMilliseconds;
    if (positionMs <= 0) return;
    final durationMs = state.duration.inMilliseconds;
    if (durationMs > 0 && positionMs >= durationMs - 500) return;
    try {
      await store.save(widget.nodeId, positionMs);
    } on Object {
      // Persisting position is best effort; playback continues if it fails.
    }
  }

  Future<void> _clearSavedPosition() async {
    final store = _playbackStore;
    if (store == null) return;
    try {
      await store.clear(widget.nodeId);
    } on Object {
      // Clearing a stale resume point must not interrupt playback.
    }
  }

  void _syncSaveTimer(bool running) {
    if (!running) {
      _playbackSaveTimer?.cancel();
      _playbackSaveTimer = null;
      return;
    }
    _playbackSaveTimer ??= Timer.periodic(_saveInterval, (_) {
      unawaited(_savePosition(force: true));
    });
  }

  void _onPlayerChanged() {
    final player = _player;
    if (player == null || !mounted) return;
    final state = player.state;
    _playerState.value = state;
    if (_stage != _MediaStage.ready) return;
    if (state.hasError) {
      _enterPlaybackError(state.error!);
      return;
    }
    var changed = false;
    final playing = state.playing;
    final nearEnd = state.duration > Duration.zero &&
        state.position >= state.duration - const Duration(milliseconds: 500);
    final completed = state.ended || (!playing && nearEnd);
    if (completed && !_completed) {
      _completed = true;
      changed = true;
      unawaited(_clearSavedPosition());
    } else if (!completed && _completed) {
      _completed = false;
      changed = true;
    }
    if (playing != _wasPlaying) {
      if (!playing) unawaited(_savePosition(force: true));
      _wasPlaying = playing;
    }
    if (_backgroundActive && playing) {
      _backgroundActive = false;
      changed = true;
    }
    _syncSaveTimer(playing && !_completed);
    if (state.pip != _inPip) {
      _inPip = state.pip;
      changed = true;
      if (_inPip) {
        _cancelAutoHide();
      } else if (!_locked) {
        _controlsVisible = true;
      }
    }
    if (_isVideo && !_inPip) {
      final holdVisible = _completed ||
          !playing ||
          state.isBuffering ||
          _seeking ||
          _scrubbing ||
          _volumeDragging ||
          _longPressActive ||
          _locked;
      if (holdVisible) {
        _cancelAutoHide();
        if (!_locked && !_controlsVisible) {
          _controlsVisible = true;
          changed = true;
          _notifyChromeVisibility(true);
        }
      } else if (_controlsVisible) {
        _armAutoHide();
      }
    }
    if (changed) setState(() {});
  }

  void _enterPlaybackError(String raw) {
    _cancelAutoHide();
    _playbackSaveTimer?.cancel();
    _playbackSaveTimer = null;
    _errorDetail = raw;
    // Defer disposal until the player's notification loop has finished.
    scheduleMicrotask(_release);
    if (!mounted) return;
    setState(() => _stage = _MediaStage.error);
    _notifyChromeVisibility(true);
  }

  void _release() {
    _playbackSaveTimer?.cancel();
    _playbackSaveTimer = null;
    final player = _player;
    _player = null;
    if (player != null) {
      try {
        player.removeListener(_onPlayerChanged);
      } on Object {
        // The player may already be disposed.
      }
      unawaited(_disposePlayerQuietly(player));
    }
    final handle = _handle;
    _handle = null;
    if (handle != null) {
      unawaited(_stopQuietly(handle));
    }
    _backgroundActive = false;
    _inPip = false;
  }

  Future<void> _abandonPlayer(OrbitMedia3Player player) async {
    if (identical(_player, player)) {
      try {
        player.removeListener(_onPlayerChanged);
      } on Object {
        // The player may already be disposed.
      }
      _player = null;
    } else {
      try {
        player.removeListener(_onPlayerChanged);
      } on Object {
        // Ignore a listener left on an already released instance.
      }
    }
    await _disposePlayerQuietly(player);
  }

  Future<void> _disposePlayerQuietly(OrbitMedia3Player player) async {
    try {
      player.dispose();
    } on Object {
      // A player that never initialized has nothing left to release.
    }
  }

  Future<void> _stopQuietly(MediaStreamHandle handle) async {
    try {
      await handle.stop();
    } on Object {
      // The loopback server may already be closed.
    }
  }

  Future<void> _pauseForLifecycle() async {
    final player = _player;
    if (player == null || _stage != _MediaStage.ready) return;
    if (_backgroundActive || player.state.pip) return;
    try {
      if (await player.isInPip()) return;
    } on Object {
      if (player.state.pip) return;
    }
    if (!mounted ||
        _backgroundActive ||
        _stage != _MediaStage.ready ||
        player.state.pip) {
      return;
    }
    final wasPlaying = player.state.playing;
    try {
      await player.pause();
    } on Object {
      // The player may already be gone when the app leaves the foreground.
      return;
    }
    var stillPip = player.state.pip;
    if (!stillPip) {
      try {
        stillPip = await player.isInPip();
      } on Object {
        stillPip = player.state.pip;
      }
    }
    if (stillPip && wasPlaying && mounted && identical(_player, player)) {
      try {
        await player.play();
      } on Object {
        // The PiP transition owns playback from here.
      }
    }
  }

  Future<void> _togglePlay() async {
    final player = _player;
    if (player == null) return;
    try {
      final bool ok;
      if (_completed) {
        await player.seekTo(Duration.zero);
        ok = await player.play();
      } else if (player.state.playing) {
        ok = await player.pause();
      } else {
        ok = await player.play();
      }
      if (!ok && player.state.error != null) {
        _showPlaybackError(player.state.error);
        return;
      }
    } on Object catch (error) {
      _showPlaybackError(error);
      return;
    }
    _pokeControls();
  }

  Future<void> _replay() async {
    final player = _player;
    if (player == null) return;
    try {
      await player.seekTo(Duration.zero);
      final ok = await player.play();
      if (!ok && player.state.error != null) {
        _showPlaybackError(player.state.error);
        return;
      }
    } on Object catch (error) {
      _showPlaybackError(error);
      return;
    }
    _pokeControls();
  }

  void _showPlaybackError([Object? error]) {
    if (!mounted) return;
    final raw = error == null
        ? context.l10n.mediaPlaybackFailed
        : _describeError(error);
    _cancelAutoHide();
    _release();
    setState(() {
      _stage = _MediaStage.error;
      _errorDetail = raw;
    });
    _notifyChromeVisibility(true);
  }

  void _onSeekChanged(double value) {
    if (_isVideo) {
      _seeking = true;
      _cancelAutoHide();
    }
    _seekDraft.value = value;
  }

  void _onSeekEnd(double value) {
    _seekDraft.value = null;
    unawaited(_seekTo(value));
  }

  Future<void> _seekTo(double millis) async {
    final player = _player;
    if (player == null) return;
    _seeking = true;
    _cancelAutoHide();
    if (_isVideo && !_locked && !_controlsVisible && mounted) {
      setState(() => _controlsVisible = true);
    }
    try {
      await player.seekTo(Duration(milliseconds: millis.round()));
    } on Object {
      if (mounted) _seekDraft.value = null;
    } finally {
      _seeking = false;
      if (mounted) _pokeControls();
    }
  }

  Future<void> _toggleMute() async {
    final player = _player;
    if (player == null) return;
    final muted = !_muted;
    final target =
        muted ? 0.0 : (_lastAudibleVolume > 0 ? _lastAudibleVolume : 1.0);
    setState(() => _muted = muted);
    final bool ok;
    try {
      ok = await player.setVolume(target);
    } on Object {
      if (!mounted) return;
      setState(() => _muted = !muted);
      return;
    }
    if (!ok) {
      if (!mounted) return;
      setState(() => _muted = !muted);
      return;
    }
    _volume = target;
    if (!muted) _lastAudibleVolume = target;
    _pokeControls();
  }

  Future<void> _skipBy(Duration delta) async {
    final player = _player;
    if (player == null) return;
    final state = player.state;
    var target = state.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (state.duration > Duration.zero && target > state.duration) {
      target = state.duration;
    }
    await _seekTo(target.inMilliseconds.toDouble());
  }

  Future<void> _setSpeed(double speed) async {
    final player = _player;
    if (player == null) return;
    final previous = _speed;
    setState(() => _speed = speed);
    _pokeControls();
    final bool ok;
    try {
      ok = await player.setSpeed(speed);
    } on Object {
      if (!mounted) return;
      setState(() => _speed = previous);
      return;
    }
    if (!ok && mounted) {
      setState(() => _speed = previous);
    }
  }

  Future<void> _setControllerSpeed(double speed) async {
    final player = _player;
    if (player == null) return;
    try {
      await player.setSpeed(speed);
    } on Object {
      // Temporary hold speed is best effort; release restores the menu value.
    }
  }

  Future<void> _enterPip() async {
    final player = _player;
    if (player == null) return;
    try {
      final ok = await player.enterPip();
      if (!mounted) return;
      if (!ok) {
        setState(() => _pipAvailable = false);
        return;
      }
      _cancelAutoHide();
    } on Object {
      if (mounted) setState(() => _pipAvailable = false);
    }
  }

  Future<void> _toggleBackground() async {
    final player = _player;
    if (player == null) return;
    final l10n = context.l10n;
    try {
      if (_backgroundActive) {
        await player.stopBackground();
        if (!mounted) return;
        setState(() => _backgroundActive = false);
        if (_stage == _MediaStage.ready) {
          await player.play();
          if (!mounted) return;
        }
        _showSnack(l10n.mediaBackgroundStopped);
      } else {
        if (!player.state.playing && !_completed) {
          await player.play();
          if (!mounted) return;
        }
        final ok = await player.startBackground();
        if (!mounted) return;
        if (ok) {
          setState(() => _backgroundActive = true);
          _showSnack(l10n.mediaPlayingInBackground);
        } else {
          _showSnack(l10n.mediaBackgroundUnavailable);
        }
      }
    } on Object {
      if (!mounted) return;
      _showSnack(l10n.mediaBackgroundUnavailable);
    }
    _pokeControls();
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 150),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showTracksSheet() async {
    final player = _player;
    if (player == null) return;
    final l10n = context.l10n;
    _cancelAutoHide();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: OrbitColors.surfaceRaised,
      showDragHandle: true,
      builder: (sheetContext) {
        return ValueListenableBuilder<OrbitPlayerState>(
          valueListenable: _playerState,
          builder: (context, state, _) {
            final audioTracks = state.audioTracks;
            final subtitleTracks = state.subtitleTracks;
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  OrbitSpacing.four,
                  0,
                  OrbitSpacing.four,
                  OrbitSpacing.four,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.mediaTracksTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('media-tracks-done'),
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(l10n.actionDone),
                        ),
                      ],
                    ),
                    if (audioTracks.isNotEmpty) ...[
                      const SizedBox(height: OrbitSpacing.two),
                      Text(
                        l10n.filterAudio,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      for (var i = 0; i < audioTracks.length; i++)
                        ListTile(
                          key: ValueKey('media-audio-track-$i'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(audioTracks[i].displayName),
                          leading: Icon(
                            _sameSelection(
                              audioTracks[i],
                              state.selectedAudio,
                            )
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                          ),
                          selected: _sameSelection(
                            audioTracks[i],
                            state.selectedAudio,
                          ),
                          onTap: () => unawaited(
                            player.selectAudioTrack(audioTracks[i]),
                          ),
                        ),
                    ],
                    const SizedBox(height: OrbitSpacing.two),
                    Text(
                      l10n.mediaSubtitles,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    ListTile(
                      key: const ValueKey('media-subtitle-off'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.mediaTracksOff),
                      leading: Icon(
                        state.selectedText == null
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                      ),
                      selected: state.selectedText == null,
                      onTap: () => unawaited(player.selectSubtitleTrack(null)),
                    ),
                    for (var i = 0; i < subtitleTracks.length; i++)
                      ListTile(
                        key: ValueKey('media-subtitle-track-$i'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(subtitleTracks[i].displayName),
                        leading: Icon(
                          _sameSelection(
                            subtitleTracks[i],
                            state.selectedText,
                          )
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                        ),
                        selected: _sameSelection(
                          subtitleTracks[i],
                          state.selectedText,
                        ),
                        onTap: () => unawaited(
                          player.selectSubtitleTrack(subtitleTracks[i]),
                        ),
                      ),
                    if (audioTracks.isEmpty && subtitleTracks.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: OrbitSpacing.two),
                        child: Text(
                          l10n.mediaNoEmbeddedTracks,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (!mounted) return;
    _pokeControls();
  }

  bool _sameSelection(MediaTrack track, MediaTrackSelection? selection) {
    if (selection != null) {
      return selection.groupIndex == track.groupIndex &&
          selection.trackIndex == track.trackIndex;
    }
    return track.selected;
  }

  void _cancelAutoHide() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
  }

  void _armAutoHide() {
    if (_autoHideTimer != null ||
        !_isVideo ||
        _locked ||
        _inPip ||
        !_controlsVisible ||
        _stage != _MediaStage.ready ||
        _seeking ||
        _scrubbing ||
        _volumeDragging ||
        _longPressActive) {
      return;
    }
    final player = _player;
    if (player == null) return;
    final state = player.state;
    if (state.pip ||
        !state.playing ||
        state.isBuffering ||
        state.ended ||
        _completed) {
      return;
    }
    _autoHideTimer = Timer(_autoHideDelay, () {
      _autoHideTimer = null;
      if (!mounted || _locked || _inPip || _seeking || _scrubbing) return;
      final current = _player;
      if (current == null) return;
      final currentState = current.state;
      if (currentState.pip ||
          !currentState.playing ||
          currentState.isBuffering ||
          currentState.ended) {
        return;
      }
      if (_controlsVisible) {
        setState(() => _controlsVisible = false);
        _notifyChromeVisibility(false);
      }
    });
  }

  void _restartAutoHide() {
    _cancelAutoHide();
    _armAutoHide();
  }

  void _pokeControls() {
    if (!_isVideo || _stage != _MediaStage.ready) return;
    if (_inPip) return;
    if (!_locked && !_controlsVisible && mounted) {
      setState(() => _controlsVisible = true);
      _notifyChromeVisibility(true);
    }
    _restartAutoHide();
  }

  void _setControlsVisible(bool visible) {
    if (_locked && visible) return;
    _cancelAutoHide();
    if (_controlsVisible != visible && mounted) {
      setState(() => _controlsVisible = visible);
      _notifyChromeVisibility(visible);
    }
    if (visible) _restartAutoHide();
  }

  void _toggleControls() {
    if (_locked) return;
    _setControlsVisible(!_controlsVisible);
  }

  void _showHint(String text) {
    _hintTimer?.cancel();
    if (!mounted) return;
    setState(() => _gestureHint = text);
    _hintTimer = Timer(_hintDuration, () {
      _hintTimer = null;
      if (mounted && _gestureHint != null) {
        setState(() => _gestureHint = null);
      }
    });
  }

  void _cancelHint() {
    _hintTimer?.cancel();
    _hintTimer = null;
  }

  void _clearHint() {
    _cancelHint();
    if (mounted && _gestureHint != null) {
      setState(() => _gestureHint = null);
    }
  }

  void _handleVideoTap(Offset position, Size size) {
    if (_locked) return;
    final now = DateTime.now();
    final lastAt = _lastTapAt;
    final lastPosition = _lastTapPosition;
    final third = size.width / 3;
    final isDouble = lastAt != null &&
        lastPosition != null &&
        now.difference(lastAt) <= _doubleTapWindow &&
        (position - lastPosition).distance <= 48;
    if (isDouble) {
      _lastTapAt = null;
      _lastTapPosition = null;
      if (position.dx < third) {
        _setControlsVisible(!_controlsVisible);
        unawaited(_skipBy(const Duration(seconds: -10)));
        _showHint('-10s');
      } else if (position.dx > size.width - third) {
        _setControlsVisible(!_controlsVisible);
        unawaited(_skipBy(const Duration(seconds: 10)));
        _showHint('+10s');
      } else if (_controlsVisible) {
        unawaited(_togglePlay());
      } else {
        _setControlsVisible(true);
      }
      return;
    }
    _lastTapAt = now;
    _lastTapPosition = position;
    _toggleControls();
  }

  void _onScrubStart(Offset position, Size size) {
    final player = _player;
    if (player == null) return;
    final state = player.state;
    final duration = state.duration;
    if (duration <= Duration.zero) return;
    _lastTapAt = null;
    _cancelAutoHide();
    _scrubStartPosition = state.position;
    _scrubStartX = position.dx;
    _scrubWidth = size.width;
    _scrubbing = true;
    if (!_locked && !_controlsVisible && mounted) {
      setState(() => _controlsVisible = true);
    }
    final start = _clampDuration(_scrubStartPosition!, duration);
    _seekDraft.value = start.inMilliseconds.toDouble();
  }

  void _onScrubUpdate(Offset position, Size size) {
    if (!_scrubbing) return;
    final player = _player;
    final start = _scrubStartPosition;
    final startX = _scrubStartX;
    if (player == null || start == null || startX == null) return;
    final durationMs = player.state.duration.inMilliseconds;
    final width = _scrubWidth ?? size.width;
    if (durationMs <= 0 || width <= 0) return;
    final delta = (position.dx - startX) * durationMs / width;
    final target = (start.inMilliseconds + delta)
        .clamp(0.0, durationMs.toDouble())
        .toDouble();
    _seekDraft.value = target;
  }

  void _onScrubEnd() {
    if (!_scrubbing) return;
    final draft = _seekDraft.value;
    _scrubbing = false;
    _scrubStartPosition = null;
    _scrubStartX = null;
    _scrubWidth = null;
    _seekDraft.value = null;
    if (draft != null) {
      unawaited(_seekTo(draft));
    } else {
      _pokeControls();
    }
  }

  void _onScrubCancel() {
    if (!_scrubbing) return;
    _scrubbing = false;
    _scrubStartPosition = null;
    _scrubStartX = null;
    _scrubWidth = null;
    _seekDraft.value = null;
    _pokeControls();
  }

  Size _stackSize() {
    final box = _stackKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) return box.size;
    return const Size(1, 1);
  }

  Offset _stackLocal(Offset global) {
    final box = _stackKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) return box.globalToLocal(global);
    return global;
  }

  void _onVerticalStart(Offset position, Size size) {
    // shortcut: left-side vertical drag brightness is deferred to the native worker,
    // it needs a brightness plugin. Only right-side volume drag is implemented.
    final player = _player;
    if (player == null) return;
    final l10n = context.l10n;
    if (size.width <= 0 || position.dx < size.width * 2 / 3) {
      _volumeDragging = false;
      return;
    }
    _volumeDragging = true;
    _volumeStart = _muted ? 0 : _volume;
    _volumeStartY = position.dy;
    _volumeHeight = size.height;
    _lastTapAt = null;
    _cancelAutoHide();
    if (!_locked && !_controlsVisible && mounted) {
      _controlsVisible = true;
    }
    _showHint(l10n.mediaVolumeHint((_volumeStart * 100).round()));
  }

  void _onVerticalUpdate(Offset position, Size size) {
    if (!_volumeDragging) return;
    final player = _player;
    if (player == null) return;
    final height = size.height > 0 ? size.height : _volumeHeight;
    if (height <= 0) return;
    final delta = (_volumeStartY - position.dy) / height;
    final volume = (_volumeStart + delta).clamp(0.0, 1.0).toDouble();
    final muted = volume <= 0.001;
    setState(() {
      _volume = volume;
      _muted = muted;
      if (!muted) _lastAudibleVolume = volume;
    });
    _showHint(context.l10n.mediaVolumeHint((volume * 100).round()));
    unawaited(_applyVolume(player, volume));
  }

  Future<void> _applyVolume(
    OrbitMedia3Player player,
    double volume,
  ) async {
    try {
      await player.setVolume(volume);
    } on Object {
      // Volume gestures are best effort if the platform player is gone.
    }
  }

  void _onVerticalEnd() {
    if (!_volumeDragging) return;
    _volumeDragging = false;
    _restartAutoHide();
  }

  void _onLongPressStart() {
    final player = _player;
    if (player == null || _longPressActive) return;
    _longPressActive = true;
    _lastTapAt = null;
    _cancelAutoHide();
    unawaited(_setControllerSpeed(2.0));
    _showHint('2x');
  }

  void _onLongPressEnd() {
    if (!_longPressActive) return;
    _longPressActive = false;
    unawaited(_setControllerSpeed(_speed));
    _clearHint();
    _restartAutoHide();
  }

  void _lockControls() {
    _cancelAutoHide();
    _clearHint();
    setState(() {
      _locked = true;
      _controlsVisible = false;
    });
    _notifyChromeVisibility(false);
  }

  void _unlockControls() {
    setState(() {
      _locked = false;
      _controlsVisible = true;
    });
    _notifyChromeVisibility(true);
    _restartAutoHide();
  }

  void _cycleFit() {
    final l10n = context.l10n;
    final next = _VideoFit.values[(_fit.index + 1) % _VideoFit.values.length];
    setState(() => _fit = next);
    _showHint(l10n.mediaFitHint(_videoFitLabel(next, l10n)));
    _pokeControls();
  }

  void _toggleFullscreen() {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
    _pokeControls();
  }

  Future<void> _copyErrorDetail(String detail) async {
    try {
      await Clipboard.setData(ClipboardData(text: detail));
    } on Object {
      // Copy is optional when no clipboard channel is available.
    }
  }

  Future<void> _showErrorDetails() async {
    final l10n = context.l10n;
    final rawDetail = _errorDetail?.trim() ?? '';
    final detail = rawDetail.isEmpty
        ? l10n.mediaNoFurtherDetails
        : sanitizeMediaError(rawDetail);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.mediaPlaybackDetails),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: SelectableText(
              detail,
              key: const ValueKey('media-error-detail-text'),
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('media-error-copy'),
            onPressed: () => unawaited(_copyErrorDetail(detail)),
            child: Text(l10n.actionCopy),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.actionClose),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _MediaStage.loading => _loading(),
      _MediaStage.error => _error(context),
      _MediaStage.ready => _isVideo ? _video(context) : _audio(context),
    };
  }

  Widget _loading() {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Semantics(
          label: context.l10n.mediaOpening,
          child: const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _error(BuildContext context) {
    final l10n = context.l10n;
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.six,
              108,
              OrbitSpacing.six,
              OrbitSpacing.six,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.10),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(0.18),
                    ),
                  ),
                  child: const Icon(
                    Icons.play_disabled_rounded,
                    size: 32,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: OrbitSpacing.four),
                Text(
                  l10n.mediaCannotPlay,
                  key: const ValueKey('media-error'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: OrbitSpacing.one),
                Text(
                  l10n.viewerFileStillSafeInVault,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white70,
                      ),
                ),
                const SizedBox(height: OrbitSpacing.four),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: OrbitSpacing.two,
                  runSpacing: OrbitSpacing.two,
                  children: [
                    OutlinedButton(
                      key: const ValueKey('media-retry'),
                      onPressed: () => _open(retry: true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withOpacity(0.32),
                        ),
                      ),
                      child: Text(l10n.actionTryAgain),
                    ),
                    TextButton(
                      key: const ValueKey('media-error-details'),
                      onPressed: _showErrorDetails,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                      ),
                      child: Text(l10n.actionDetails),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _video(BuildContext context) {
    final textureId = _player?.textureId;
    final surface = ColoredBox(
      color: Colors.black,
      child: RepaintBoundary(
        child: textureId == null
            ? const SizedBox.expand()
            : ValueListenableBuilder<OrbitPlayerState>(
                valueListenable: _playerState,
                builder: (context, state, _) => _videoSurface(
                  textureId,
                  state,
                ),
              ),
      ),
    );
    if (_inPip) {
      return surface;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          key: _stackKey,
          fit: StackFit.expand,
          children: [
            surface,
            _gestureLayer(size),
            _bufferingOverlay(),
            if (!_locked && _controlsVisible) _playDiscOverlay(context),
            _cueOverlay(),
            if (_locked) _unlockButton(context),
            if (!_locked && _controlsVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: RepaintBoundary(
                  child: _videoControls(context),
                ),
              ),
            _scrubPreview(),
            if (_gestureHint != null) _hintOverlay(context, _gestureHint!),
          ],
        );
      },
    );
  }

  Widget _videoSurface(int textureId, OrbitPlayerState state) {
    final aspect = state.aspectRatio > 0 ? state.aspectRatio : 16 / 9;
    final width =
        state.videoWidth > 0 ? state.videoWidth.toDouble() : aspect * 1000;
    final height =
        state.videoHeight > 0 ? state.videoHeight.toDouble() : 1000.0;
    final sizedPlayer = SizedBox(
      width: width,
      height: height,
      child: OrbitVideoSurface(textureId: textureId),
    );
    return switch (_fit) {
      _VideoFit.contain => Center(
          child: OrbitVideoSurface(textureId: textureId, aspectRatio: aspect),
        ),
      _VideoFit.cover => ClipRect(
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: sizedPlayer,
            ),
          ),
        ),
      _VideoFit.fill => ClipRect(
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.fill,
              child: sizedPlayer,
            ),
          ),
        ),
      _VideoFit.ratio169 => Center(
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRect(
              child: FittedBox(
                fit: BoxFit.contain,
                child: sizedPlayer,
              ),
            ),
          ),
        ),
      _VideoFit.ratio43 => Center(
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRect(
              child: FittedBox(
                fit: BoxFit.contain,
                child: sizedPlayer,
              ),
            ),
          ),
        ),
    };
  }

  Widget _bufferingOverlay() {
    return ValueListenableBuilder<OrbitPlayerState>(
      valueListenable: _playerState,
      builder: (context, state, _) {
        if (!state.isBuffering) return const SizedBox.shrink();
        return IgnorePointer(
          child: Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.52),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const SizedBox(
                key: ValueKey('media-buffering'),
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _playDiscOverlay(BuildContext context) {
    return ValueListenableBuilder<OrbitPlayerState>(
      valueListenable: _playerState,
      builder: (context, state, _) {
        if (state.isBuffering) return const SizedBox.shrink();
        return Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: state.playing && !_completed ? 0 : 1,
                duration: orbitFade(context),
                child: _playDisc(replay: _completed),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _cueOverlay() {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<OrbitPlayerState>(
          valueListenable: _playerState,
          builder: (context, state, _) {
            if (state.cues.isEmpty) return const SizedBox.shrink();
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(
                  left: OrbitSpacing.four,
                  right: OrbitSpacing.four,
                  bottom: _locked || !_controlsVisible ? OrbitSpacing.six : 200,
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    key: const ValueKey('media-cue'),
                    constraints: const BoxConstraints(maxWidth: 680),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.76),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      state.cues.join('\n'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        shadows: const [
                          Shadow(color: Colors.black, blurRadius: 4),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _gestureLayer(Size size) {
    if (_locked) return const SizedBox.expand();
    return GestureDetector(
      key: const ValueKey('media-gestures'),
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _handleVideoTap(details.localPosition, size),
      onHorizontalDragStart: (details) =>
          _onScrubStart(details.localPosition, size),
      onHorizontalDragUpdate: (details) =>
          _onScrubUpdate(details.localPosition, size),
      onHorizontalDragEnd: (_) => _onScrubEnd(),
      onHorizontalDragCancel: _onScrubCancel,
      onVerticalDragStart: (details) =>
          _onVerticalStart(details.localPosition, size),
      onVerticalDragUpdate: (details) =>
          _onVerticalUpdate(details.localPosition, size),
      onVerticalDragEnd: (_) => _onVerticalEnd(),
      onVerticalDragCancel: _onVerticalEnd,
      onLongPressStart: (_) => _onLongPressStart(),
      onLongPressEnd: (_) => _onLongPressEnd(),
      onLongPressCancel: _onLongPressEnd,
    );
  }

  Widget _scrubPreview() {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<double?>(
          valueListenable: _seekDraft,
          builder: (context, draft, _) {
            if (draft == null || !_scrubbing) return const SizedBox.shrink();
            return Center(
              child: GlassSurface(
                key: const ValueKey('media-scrub-preview'),
                borderRadius: BorderRadius.circular(OrbitRadii.large),
                blur: 0,
                tint: const Color(0xFF0B0D18),
                opacity: 0.8,
                border: Border.all(color: Colors.white.withOpacity(0.18)),
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.four,
                  vertical: OrbitSpacing.two,
                ),
                child: Text(
                  _formatMediaTime(Duration(milliseconds: draft.round())),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _hintOverlay(BuildContext context, String text) {
    return Positioned(
      left: OrbitSpacing.four,
      right: OrbitSpacing.four,
      top: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: OrbitSpacing.four),
          child: Center(
            child: IgnorePointer(
              child: GlassSurface(
                key: const ValueKey('media-hint'),
                borderRadius: BorderRadius.circular(OrbitRadii.full),
                blur: 0,
                tint: const Color(0xFF0B0D18),
                opacity: 0.78,
                border: Border.all(color: Colors.white.withOpacity(0.18)),
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.four,
                  vertical: OrbitSpacing.two,
                ),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _unlockButton(BuildContext context) {
    return Positioned(
      top: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.three),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(OrbitRadii.full),
            blur: 0,
            tint: const Color(0xFF0B0D18),
            opacity: 0.55,
            border: Border.all(color: Colors.white.withOpacity(0.22)),
            child: IconButton(
              key: const ValueKey('media-unlock'),
              tooltip: context.l10n.mediaUnlockControls,
              onPressed: _unlockControls,
              icon: const Icon(
                Icons.lock_open_rounded,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _playDisc({bool replay = false}) {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.54),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withOpacity(0.18)),
      ),
      child: Icon(
        replay ? Icons.replay_rounded : Icons.play_arrow_rounded,
        color: Colors.white,
        size: 42,
      ),
    );
  }

  Widget _videoControls(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _pokeControls,
      onVerticalDragStart: (details) =>
          _onVerticalStart(_stackLocal(details.globalPosition), _stackSize()),
      onVerticalDragUpdate: (details) =>
          _onVerticalUpdate(_stackLocal(details.globalPosition), _stackSize()),
      onVerticalDragEnd: (_) => _onVerticalEnd(),
      onVerticalDragCancel: _onVerticalEnd,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            stops: const [0.0, 0.5, 1.0],
            colors: [
              Colors.black.withOpacity(0.94),
              Colors.black.withOpacity(0.58),
              Colors.transparent,
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 36, 8, 8),
            child: ValueListenableBuilder<OrbitPlayerState>(
              valueListenable: _playerState,
              builder: (context, value, _) => ValueListenableBuilder<double?>(
                valueListenable: _seekDraft,
                builder: (context, draft, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _seekBlock(context, value, draft, onDark: true),
                      const SizedBox(height: 2),
                      _videoTransportRow(context, value),
                      const SizedBox(height: 2),
                      _videoUtilityDock(context),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _seekBlock(
    BuildContext context,
    OrbitPlayerState value,
    double? draft, {
    required bool onDark,
  }) {
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.labelSmall?.copyWith(
      color:
          onDark ? Colors.white.withOpacity(0.78) : OrbitColors.textSecondary,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final position = _seekPosition(value, draft);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _seekBar(value, onDark: onDark),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              _clampedText(
                context,
                _formatMediaTime(position),
                style: textStyle,
              ),
              const Spacer(),
              _clampedText(
                context,
                _formatMediaTime(value.duration),
                style: textStyle,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _videoTransportRow(BuildContext context, OrbitPlayerState value) {
    final l10n = context.l10n;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _overlayIconButton(
          tooltip: _muted ? l10n.mediaUnmute : l10n.mediaMute,
          icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          onPressed: _toggleMute,
        ),
        _overlayIconButton(
          tooltip: l10n.mediaBack10Seconds,
          icon: Icons.replay_10_rounded,
          iconSize: 34,
          onPressed: () => _skipBy(const Duration(seconds: -10)),
        ),
        _videoPlayButton(value),
        _overlayIconButton(
          tooltip: l10n.mediaForward10Seconds,
          icon: Icons.forward_10_rounded,
          iconSize: 34,
          onPressed: () => _skipBy(const Duration(seconds: 10)),
        ),
        _overlayIconButton(
          key: const ValueKey('media-fullscreen'),
          tooltip:
              _fullscreen ? l10n.mediaExitFullscreen : l10n.mediaFullscreen,
          icon: _fullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          onPressed: _toggleFullscreen,
        ),
      ],
    );
  }

  Widget _videoPlayButton(OrbitPlayerState value) {
    final l10n = context.l10n;
    final tooltip = _completed
        ? l10n.mediaReplay
        : value.playing
            ? l10n.transferPause
            : l10n.mediaPlay;
    final icon = _completed
        ? Icons.replay_rounded
        : value.playing
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded;
    return IconButton(
      tooltip: tooltip,
      onPressed: _completed ? _replay : _togglePlay,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0A0C12),
        fixedSize: const Size(56, 56),
        shape: const CircleBorder(),
      ),
      iconSize: 36,
      icon: Icon(icon),
    );
  }

  Widget _videoUtilityDock(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.09),
          borderRadius: BorderRadius.circular(OrbitRadii.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _speedMenu(context, onDark: true),
            _overlayIconButton(
              key: const ValueKey('media-tracks'),
              tooltip: l10n.mediaTracksTitle,
              icon: Icons.subtitles_rounded,
              onPressed: () => unawaited(_showTracksSheet()),
            ),
            _overlayIconButton(
              key: const ValueKey('media-fit'),
              tooltip: l10n.mediaVideoFitTooltip(_videoFitLabel(_fit, l10n)),
              icon: Icons.aspect_ratio_rounded,
              onPressed: _cycleFit,
            ),
            _overlayIconButton(
              key: const ValueKey('media-background'),
              tooltip: _backgroundActive
                  ? l10n.mediaStopBackground
                  : l10n.mediaPlayInBackground,
              icon: _backgroundActive
                  ? Icons.stop_circle_rounded
                  : Icons.headphones_rounded,
              onPressed: () => unawaited(_toggleBackground()),
            ),
            if (_pipAvailable)
              _overlayIconButton(
                key: const ValueKey('media-pip'),
                tooltip: l10n.mediaPictureInPicture,
                icon: Icons.picture_in_picture_alt_rounded,
                onPressed: () => unawaited(_enterPip()),
              ),
            _overlayIconButton(
              key: const ValueKey('media-lock'),
              tooltip: l10n.mediaLockControls,
              icon: Icons.lock_rounded,
              onPressed: _lockControls,
            ),
          ],
        ),
      ),
    );
  }

  Widget _overlayIconButton({
    Key? key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    double iconSize = 26,
    bool dock = false,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: iconSize,
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor:
            dock ? Colors.white.withOpacity(0.08) : Colors.transparent,
        fixedSize: const Size(48, 48),
        padding: EdgeInsets.zero,
        shape: const CircleBorder(),
      ),
      icon: Icon(icon),
    );
  }

  Widget _clampedText(
    BuildContext context,
    String text, {
    TextStyle? style,
    Key? key,
  }) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Text(text, key: key, maxLines: 1, style: style),
    );
  }

  Widget _speedMenu(BuildContext context, {bool onDark = false}) {
    final l10n = context.l10n;
    final foreground = onDark ? Colors.white : OrbitColors.textPrimary;
    return PopupMenuButton<double>(
      key: const ValueKey('media-speed'),
      tooltip: l10n.mediaPlaybackSpeed,
      padding: EdgeInsets.zero,
      onSelected: (speed) => unawaited(_setSpeed(speed)),
      itemBuilder: (context) => [
        for (final speed in playbackSpeeds)
          PopupMenuItem<double>(
            value: speed,
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: speed == _speed
                      ? const Icon(Icons.check_rounded, size: 16)
                      : null,
                ),
                const SizedBox(width: OrbitSpacing.one),
                Text(formatPlaybackSpeed(speed)),
              ],
            ),
          ),
      ],
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: onDark ? Colors.white.withOpacity(0.14) : OrbitColors.surface,
          borderRadius: BorderRadius.circular(OrbitRadii.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.speed_rounded, size: 18, color: foreground),
            const SizedBox(width: OrbitSpacing.one),
            _clampedText(
              context,
              formatPlaybackSpeed(_speed),
              key: const ValueKey('media-speed-label'),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _audio(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final media = MediaQuery.sizeOf(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final artSize = math
        .min(media.width - 72, math.min(media.height * 0.32, 320.0))
        .clamp(160.0, 320.0);
    final extension =
        p.extension(widget.name).replaceFirst('.', '').toUpperCase();
    final subtitle = extension.isEmpty ? l10n.filterAudio : extension;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.42, 1.0],
          colors: [
            Color(0xFF1C315E),
            Color(0xFF0B1220),
            Colors.black,
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              OrbitSpacing.six,
              topInset + 64,
              OrbitSpacing.six,
              OrbitSpacing.six,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: _albumArt(artSize)),
                  const SizedBox(height: OrbitSpacing.six),
                  Text(
                    widget.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _clampedText(
                    context,
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white60,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.four),
                  ValueListenableBuilder<OrbitPlayerState>(
                    valueListenable: _playerState,
                    builder: (context, value, _) =>
                        ValueListenableBuilder<double?>(
                      valueListenable: _seekDraft,
                      builder: (context, draft, _) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _seekBlock(context, value, draft, onDark: true),
                            const SizedBox(height: OrbitSpacing.three),
                            _audioTransportRow(value),
                            const SizedBox(height: OrbitSpacing.three),
                            _audioUtilityRow(context),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _albumArt(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4C8DFF), Color(0xFF243E78), Color(0xFF101B35)],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4C8DFF).withOpacity(0.28),
            blurRadius: 42,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size * 0.68,
            height: size * 0.68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.05),
              border: Border.all(
                color: Colors.white.withOpacity(0.12),
                width: 1.5,
              ),
            ),
          ),
          Container(
            width: size * 0.46,
            height: size * 0.46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.08),
            ),
          ),
          Icon(Icons.music_note, color: Colors.white, size: size * 0.26),
        ],
      ),
    );
  }

  Widget _audioTransportRow(OrbitPlayerState value) {
    final l10n = context.l10n;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _overlayIconButton(
          tooltip: l10n.mediaBack10Seconds,
          icon: Icons.replay_10_rounded,
          iconSize: 32,
          onPressed: () => _skipBy(const Duration(seconds: -10)),
        ),
        const SizedBox(width: OrbitSpacing.six),
        _audioPlayButton(value),
        const SizedBox(width: OrbitSpacing.six),
        _overlayIconButton(
          tooltip: l10n.mediaForward10Seconds,
          icon: Icons.forward_10_rounded,
          iconSize: 32,
          onPressed: () => _skipBy(const Duration(seconds: 10)),
        ),
      ],
    );
  }

  Widget _audioPlayButton(OrbitPlayerState value) {
    final l10n = context.l10n;
    final tooltip = _completed
        ? l10n.mediaReplay
        : value.playing
            ? l10n.transferPause
            : l10n.mediaPlay;
    final icon = _completed
        ? Icons.replay_rounded
        : value.playing
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded;
    return IconButton(
      key: const ValueKey('media-play'),
      tooltip: tooltip,
      onPressed: _completed ? _replay : _togglePlay,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0A0C12),
        fixedSize: const Size(72, 72),
        shape: const CircleBorder(),
      ),
      iconSize: 38,
      icon: Icon(icon),
    );
  }

  Widget _audioUtilityRow(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _speedMenu(context, onDark: true),
        const SizedBox(width: OrbitSpacing.two),
        _overlayIconButton(
          key: const ValueKey('media-tracks'),
          tooltip: l10n.mediaTracksTitle,
          icon: Icons.subtitles_rounded,
          onPressed: () => unawaited(_showTracksSheet()),
          dock: true,
        ),
        const SizedBox(width: OrbitSpacing.two),
        _overlayIconButton(
          key: const ValueKey('media-background'),
          tooltip: _backgroundActive
              ? l10n.mediaStopBackground
              : l10n.mediaPlayInBackground,
          icon: _backgroundActive
              ? Icons.stop_circle_rounded
              : Icons.headphones_rounded,
          onPressed: () => unawaited(_toggleBackground()),
          dock: true,
        ),
      ],
    );
  }

  Widget _seekBar(OrbitPlayerState value, {bool onDark = false}) {
    final maxMs = math.max(1, value.duration.inMilliseconds).toDouble();
    final canSeek = value.duration.inMilliseconds > 0;
    return ValueListenableBuilder<double?>(
      valueListenable: _seekDraft,
      builder: (context, draft, _) {
        final position = _seekPosition(value, draft);
        final positionMs = position.inMilliseconds.toDouble().clamp(0.0, maxMs);
        final bufferedMs = math.max(
          positionMs,
          value.buffered.inMilliseconds.toDouble().clamp(0.0, maxMs),
        );
        return SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: onDark ? Colors.white : OrbitColors.accent,
            inactiveTrackColor:
                (onDark ? Colors.white : OrbitColors.textSecondary)
                    .withOpacity(onDark ? 0.24 : 0.22),
            secondaryActiveTrackColor: onDark
                ? Colors.white.withOpacity(0.42)
                : OrbitColors.accent.withOpacity(0.28),
            thumbColor: onDark ? Colors.white : OrbitColors.accent,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            overlayColor:
                (onDark ? Colors.white : OrbitColors.accent).withOpacity(0.12),
          ),
          child: Slider(
            key: const ValueKey('media-seek'),
            value: positionMs,
            secondaryTrackValue: bufferedMs,
            max: maxMs,
            onChanged: canSeek ? _onSeekChanged : null,
            onChangeEnd: canSeek ? _onSeekEnd : null,
            semanticFormatterCallback: (millis) =>
                _formatMediaTime(Duration(milliseconds: millis.round())),
          ),
        );
      },
    );
  }

  Duration _seekPosition(OrbitPlayerState value, double? draft) {
    if (draft != null) return Duration(milliseconds: draft.round());
    final duration = value.duration;
    if (duration > Duration.zero && value.position > duration) {
      return duration;
    }
    return value.position;
  }

  Duration _clampDuration(Duration position, Duration duration) {
    if (position < Duration.zero) return Duration.zero;
    if (position > duration) return duration;
    return position;
  }
}

String _formatMediaTime(Duration duration) {
  final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds)}'
      : '$minutes:${two(seconds)}';
}
