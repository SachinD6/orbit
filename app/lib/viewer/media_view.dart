import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../main.dart';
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
  final ValueNotifier<double?> _seekDraft = ValueNotifier<double?>(null);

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
    _seekDraft.dispose();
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
      _seekDraft.value = null;
      setState(() {
        _stage = _MediaStage.loading;
        _controlsVisible = true;
        _muted = false;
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
      await controller.initialize();
      if (!mounted || attempt != _attempt) return;
      await controller.play();
      if (!mounted || attempt != _attempt) return;
      setState(() => _stage = _MediaStage.ready);
    } on Object {
      final stale = !mounted || attempt != _attempt;
      if (controller != null) {
        if (identical(_controller, controller)) _controller = null;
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

  void _onSeekChanged(double value) => _seekDraft.value = value;

  void _onSeekEnd(double value) {
    _seekDraft.value = null;
    unawaited(_seekTo(value));
  }

  Future<void> _seekTo(double millis) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.seekTo(Duration(milliseconds: millis.round()));
    } on Object {
      if (!mounted) return;
      _seekDraft.value = null;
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

  Future<void> _skipBy(Duration delta) async {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    var target = value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (value.duration > Duration.zero && target > value.duration) {
      target = value.duration;
    }
    try {
      await controller.seekTo(target);
    } on Object {
      // A skip beyond a stream boundary leaves the current position.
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
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                gradient: OrbitColors.heroGradient,
                shape: BoxShape.circle,
                border: Border.all(color: OrbitColors.heroBorder),
              ),
              child: Icon(
                Icons.play_disabled_rounded,
                size: 32,
                color: OrbitColors.textSecondary,
              ),
            ),
            const SizedBox(height: OrbitSpacing.four),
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
    final aspect = controller.value.aspectRatio;
    final ratio = aspect > 0 ? aspect : 16 / 9;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: Center(
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: VideoPlayer(controller),
                ),
              ),
            ),
            if (_controlsVisible)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: controller,
                      builder: (context, value, _) => AnimatedOpacity(
                        opacity: value.isPlaying ? 0 : 1,
                        duration: orbitFade(context),
                        child: _playDisc(),
                      ),
                    ),
                  ),
                ),
              ),
            if (_controlsVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: RepaintBoundary(
                  child: _videoControls(context, controller),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _playDisc() {
    return Container(
      width: 68,
      height: 68,
      decoration: BoxDecoration(
        gradient: OrbitColors.accentGradient,
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withOpacity(0.24),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        color: OrbitColors.onAccent,
        size: 42,
      ),
    );
  }

  Widget _videoControls(
    BuildContext context,
    VideoPlayerController controller,
  ) {
    const chrome = Colors.white;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.black.withOpacity(0.88),
              Colors.black.withOpacity(0),
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.three,
              OrbitSpacing.eight,
              OrbitSpacing.three,
              OrbitSpacing.three,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.two,
                OrbitSpacing.one,
                OrbitSpacing.two,
                OrbitSpacing.two,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF0B0D18).withOpacity(0.86),
                borderRadius: BorderRadius.circular(OrbitRadii.large + 2),
                border: Border.all(color: Colors.white.withOpacity(0.12)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: controller,
                    builder: (context, value, _) => _seekBar(value),
                  ),
                  ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: controller,
                    builder: (context, value, _) =>
                        ValueListenableBuilder<double?>(
                      valueListenable: _seekDraft,
                      builder: (context, draft, _) {
                        final position = _seekPosition(value, draft);
                        return Row(
                          children: [
                            IconButton(
                              tooltip: value.isPlaying ? 'Pause' : 'Play',
                              style: IconButton.styleFrom(
                                backgroundColor: OrbitColors.accent,
                                foregroundColor: OrbitColors.onAccent,
                                shape: const CircleBorder(),
                              ),
                              onPressed: _togglePlay,
                              icon: Icon(
                                value.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: OrbitColors.onAccent,
                              ),
                            ),
                            Expanded(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: OrbitSpacing.three,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(
                                      OrbitRadii.full,
                                    ),
                                  ),
                                  child: Text(
                                    '${_formatMediaTime(position)} / '
                                    '${_formatMediaTime(value.duration)}',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: chrome,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _muted ? 'Unmute' : 'Mute',
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withOpacity(0.12),
                                foregroundColor: chrome,
                                shape: const CircleBorder(),
                              ),
                              onPressed: _toggleMute,
                              icon: Icon(
                                _muted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: chrome,
                              ),
                            ),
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

  Widget _audio(BuildContext context) {
    final controller = _controller!;
    final theme = Theme.of(context);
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
            child: Container(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.six,
                OrbitSpacing.eight,
                OrbitSpacing.six,
                OrbitSpacing.six,
              ),
              decoration: BoxDecoration(
                color: OrbitColors.surfaceRaised,
                borderRadius: BorderRadius.circular(OrbitRadii.xl),
                border: Border.all(color: OrbitColors.hairline),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 112,
                    height: 112,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: OrbitColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: OrbitColors.hairline),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: OrbitColors.accentGradient,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: OrbitColors.accent.withOpacity(0.28),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.music_note,
                        size: 46,
                        color: OrbitColors.onAccent,
                      ),
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.four),
                  Text(
                    widget.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OrbitSpacing.three,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: OrbitColors.accentSoft,
                      borderRadius: BorderRadius.circular(OrbitRadii.full),
                    ),
                    child: Text(
                      'Encrypted audio',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: OrbitColors.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.six),
                  ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: controller,
                    builder: (context, value, _) =>
                        ValueListenableBuilder<double?>(
                      valueListenable: _seekDraft,
                      builder: (context, draft, _) {
                        final position = _seekPosition(value, draft);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 7,
                                ),
                              ),
                              child: _seekBar(value),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _formatMediaTime(position),
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    _formatMediaTime(value.duration),
                                    textAlign: TextAlign.end,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: OrbitSpacing.four),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: OrbitSpacing.two,
                              runSpacing: OrbitSpacing.two,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: OrbitColors.surface,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: OrbitColors.hairline,
                                    ),
                                  ),
                                  child: IconButton(
                                    tooltip: 'Back 10 seconds',
                                    onPressed: () => _skipBy(
                                      const Duration(seconds: -10),
                                    ),
                                    icon: const Icon(
                                      Icons.replay_10_rounded,
                                    ),
                                  ),
                                ),
                                FilledButton.icon(
                                  key: const ValueKey('media-play'),
                                  onPressed: _togglePlay,
                                  icon: Icon(
                                    value.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                  ),
                                  label: Text(
                                    value.isPlaying ? 'Pause' : 'Play',
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: OrbitColors.surface,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: OrbitColors.hairline,
                                    ),
                                  ),
                                  child: IconButton(
                                    tooltip: 'Forward 10 seconds',
                                    onPressed: () => _skipBy(
                                      const Duration(seconds: 10),
                                    ),
                                    icon: const Icon(
                                      Icons.forward_10_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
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

  Widget _seekBar(VideoPlayerValue value) {
    final maxMs = math.max(1, value.duration.inMilliseconds).toDouble();
    final canSeek = value.duration.inMilliseconds > 0;
    return ValueListenableBuilder<double?>(
      valueListenable: _seekDraft,
      builder: (context, draft, _) {
        final position = _seekPosition(value, draft);
        return Slider(
          key: const ValueKey('media-seek'),
          value: position.inMilliseconds.toDouble().clamp(0.0, maxMs),
          max: maxMs,
          onChanged: canSeek ? _onSeekChanged : null,
          onChangeEnd: canSeek ? _onSeekEnd : null,
          semanticFormatterCallback: (millis) =>
              _formatMediaTime(Duration(milliseconds: millis.round())),
        );
      },
    );
  }

  Duration _seekPosition(VideoPlayerValue value, double? draft) {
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
