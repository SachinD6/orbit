import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../main.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';

/// Builds the platform player for a loopback URL. Tests can swap it out.
typedef MediaControllerFactory = VideoPlayerController Function(Uri url);

enum _MediaStage { loading, ready, error }

class MediaView extends ConsumerStatefulWidget {
  const MediaView({
    super.key,
    required this.nodeId,
    required this.name,
    this.controllerFactory,
  });

  final String nodeId;
  final String name;

  @visibleForTesting
  final MediaControllerFactory? controllerFactory;

  @override
  ConsumerState<MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends ConsumerState<MediaView>
    with WidgetsBindingObserver {
  _MediaStage _stage = _MediaStage.loading;
  MediaStreamHandle? _handle;
  VideoPlayerController? _controller;
  int _attempt = 0;
  var _controlsVisible = true;
  var _muted = false;
  double? _seekValue;
  Duration _lastPosition = Duration.zero;
  Duration _lastDuration = Duration.zero;
  bool _lastPlaying = false;

  bool get _isVideo =>
      mediaContentTypeFor(widget.name)?.startsWith('video/') ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attempt++;
    _release();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _pause();
    }
  }

  VideoPlayerController _createController(String url) {
    final factory = widget.controllerFactory;
    if (factory != null) return factory(Uri.parse(url));
    return VideoPlayerController.networkUrl(
      Uri.parse(url),
      videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
    );
  }

  Future<void> _open({bool retry = false}) async {
    final attempt = ++_attempt;
    if (retry) {
      setState(() {
        _stage = _MediaStage.loading;
        _controlsVisible = true;
        _muted = false;
        _seekValue = null;
      });
    }
    MediaStreamHandle? handle;
    VideoPlayerController? controller;
    try {
      handle = await ref.read(vaultServiceProvider).openMediaStream(
            widget.nodeId,
          );
      if (!mounted || attempt != _attempt) {
        await _stopQuietly(handle);
        return;
      }
      controller = _createController(handle.url);
      _handle = handle;
      _controller = controller;
      controller.addListener(_onPlayerChanged);
      await controller.initialize();
      if (!mounted || attempt != _attempt) return;
      await controller.play();
      if (!mounted || attempt != _attempt) return;
      setState(() => _stage = _MediaStage.ready);
    } on Object {
      final stale = !mounted || attempt != _attempt;
      if (controller != null) {
        if (identical(_controller, controller)) _controller = null;
        controller.removeListener(_onPlayerChanged);
        unawaited(_disposeQuietly(controller));
      }
      if (handle != null) {
        if (identical(_handle, handle)) _handle = null;
        await _stopQuietly(handle);
      }
      if (stale || !mounted || attempt != _attempt) return;
      setState(() => _stage = _MediaStage.error);
    }
  }

  void _release() {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onPlayerChanged);
      unawaited(_disposeQuietly(controller));
    }
    final handle = _handle;
    _handle = null;
    if (handle != null) {
      unawaited(_stopQuietly(handle));
    }
  }

  Future<void> _disposeQuietly(VideoPlayerController controller) async {
    try {
      await controller.dispose();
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

  void _onPlayerChanged() {
    if (!mounted) return;
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    if (value.position == _lastPosition &&
        value.duration == _lastDuration &&
        value.isPlaying == _lastPlaying) {
      return;
    }
    _lastPosition = value.position;
    _lastDuration = value.duration;
    _lastPlaying = value.isPlaying;
    setState(() {});
  }

  void _pause() {
    final controller = _controller;
    if (controller == null || _stage != _MediaStage.ready) return;
    unawaited(_pauseQuietly(controller));
  }

  Future<void> _pauseQuietly(VideoPlayerController controller) async {
    try {
      await controller.pause();
    } on Object {
      // The player may already be gone when the app leaves the foreground.
    }
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        await controller.play();
      }
    } on Object {
      _showPlaybackError();
    }
  }

  void _showPlaybackError() {
    if (!mounted) return;
    _release();
    setState(() => _stage = _MediaStage.error);
  }

  void _onSeekChanged(double value) => setState(() => _seekValue = value);

  void _onSeekEnd(double value) {
    setState(() => _seekValue = null);
    unawaited(_seekTo(value));
  }

  Future<void> _seekTo(double millis) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.seekTo(Duration(milliseconds: millis.round()));
    } on Object {
      if (!mounted) return;
      setState(() => _seekValue = null);
    }
  }

  Future<void> _toggleMute() async {
    final controller = _controller;
    if (controller == null) return;
    final muted = !_muted;
    setState(() => _muted = muted);
    try {
      await controller.setVolume(muted ? 0 : 1);
    } on Object {
      if (!mounted) return;
      setState(() => _muted = !muted);
    }
  }

  void _toggleControls() =>
      setState(() => _controlsVisible = !_controlsVisible);

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _MediaStage.loading => _loading(),
      _MediaStage.error => _error(context),
      _MediaStage.ready => _isVideo ? _video(context) : _audio(context),
    };
  }

  Widget _loading() {
    return Center(
      child: Semantics(
        label: 'Opening media',
        child: const SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      ),
    );
  }

  Widget _error(BuildContext context) {
    return Center(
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
            const Icon(
              Icons.play_disabled_outlined,
              size: 36,
              color: OrbitColors.textSecondary,
            ),
            const SizedBox(height: OrbitSpacing.three),
            Text(
              'This phone cannot play this file.',
              key: const ValueKey('media-error'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: OrbitSpacing.one),
            Text(
              'The file is still safe in your vault.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: OrbitSpacing.four),
            OutlinedButton(
              key: const ValueKey('media-retry'),
              onPressed: () => _open(retry: true),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _video(BuildContext context) {
    final controller = _controller!;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: controller.value.aspectRatio,
                child: VideoPlayer(controller),
              ),
            ),
            if (_controlsVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _videoControls(context, controller),
              ),
          ],
        ),
      ),
    );
  }

  Widget _videoControls(
    BuildContext context,
    VideoPlayerController controller,
  ) {
    final value = controller.value;
    final position = _seekPosition(value);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              OrbitColors.background.withOpacity(0.88),
              OrbitColors.background.withOpacity(0),
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.one,
              OrbitSpacing.six,
              OrbitSpacing.one,
              OrbitSpacing.one,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _seekBar(value),
                Row(
                  children: [
                    IconButton(
                      tooltip: value.isPlaying ? 'Pause' : 'Play',
                      onPressed: _togglePlay,
                      icon: Icon(
                        value.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${_formatMediaTime(position)} / '
                        '${_formatMediaTime(value.duration)}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: OrbitColors.textPrimary,
                            ),
                      ),
                    ),
                    IconButton(
                      tooltip: _muted ? 'Unmute' : 'Mute',
                      onPressed: _toggleMute,
                      icon: Icon(
                        _muted ? Icons.volume_off : Icons.volume_up,
                      ),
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

  Widget _audio(BuildContext context) {
    final controller = _controller!;
    final value = controller.value;
    final position = _seekPosition(value);
    return SafeArea(
      top: false,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.six,
            108,
            OrbitSpacing.six,
            OrbitSpacing.six,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: OrbitCard(
              child: Padding(
                padding: const EdgeInsets.all(OrbitSpacing.six),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: OrbitColors.accent.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.music_note,
                        size: 34,
                        color: OrbitColors.accent,
                      ),
                    ),
                    const SizedBox(height: OrbitSpacing.four),
                    Text(
                      widget.name,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: OrbitSpacing.four),
                    _seekBar(value),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _formatMediaTime(position),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _formatMediaTime(value.duration),
                            textAlign: TextAlign.end,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: OrbitSpacing.four),
                    FilledButton.icon(
                      key: const ValueKey('media-play'),
                      onPressed: _togglePlay,
                      icon: Icon(
                        value.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                      label: Text(value.isPlaying ? 'Pause' : 'Play'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _seekBar(VideoPlayerValue value) {
    final maxMs = math.max(1, value.duration.inMilliseconds).toDouble();
    final canSeek = value.duration.inMilliseconds > 0;
    final position = _seekPosition(value);
    return Slider(
      key: const ValueKey('media-seek'),
      value: position.inMilliseconds.toDouble().clamp(0.0, maxMs),
      max: maxMs,
      onChanged: canSeek ? _onSeekChanged : null,
      onChangeEnd: canSeek ? _onSeekEnd : null,
      semanticFormatterCallback: (millis) =>
          _formatMediaTime(Duration(milliseconds: millis.round())),
    );
  }

  Duration _seekPosition(VideoPlayerValue value) {
    final draft = _seekValue;
    if (draft != null) return Duration(milliseconds: draft.round());
    final duration = value.duration;
    if (duration > Duration.zero && value.position > duration) {
      return duration;
    }
    return value.position;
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
