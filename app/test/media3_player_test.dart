import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/viewer/media_tracks.dart';
import 'package:orbit/viewer/orbit_player.dart';

const MethodChannel _channel = MethodChannel(orbitMedia3ChannelName);

Map<String, Object?> _tracksMap() {
  return <String, Object?>{
    'audioTracks': <Map<String, Object?>>[
      <String, Object?>{
        'index': 0,
        'groupIndex': 2,
        'trackIndex': 0,
        'language': 'en',
        'label': 'English',
        'codec': 'audio/mp4a-latm',
        'selected': true,
      },
      <String, Object?>{
        'index': 1,
        'groupIndex': 2,
        'trackIndex': 1,
        'language': 'es',
        'label': 'Spanish',
        'codec': 'audio/mp4a-latm',
        'selected': false,
      },
    ],
    'subtitleTracks': <Map<String, Object?>>[
      <String, Object?>{
        'index': 0,
        'groupIndex': 5,
        'trackIndex': 0,
        'language': 'en',
        'label': 'English CC',
        'codec': 'text/vtt',
        'selected': false,
      },
    ],
    'selectedAudio': <String, Object?>{'groupIndex': 2, 'trackIndex': 0},
    'selectedText': null,
  };
}

Map<String, Object?> _event({
  bool playing = false,
  int playbackState = 3,
  bool isBuffering = false,
  bool ended = false,
  int positionMs = 0,
  int durationMs = 0,
  int bufferedMs = 0,
  double speed = 1.0,
  int videoWidth = 0,
  int videoHeight = 0,
  bool pip = false,
  String? error,
  List<String> cues = const [],
  List<Map<String, Object?>> audioTracks = const [],
  List<Map<String, Object?>> subtitleTracks = const [],
  Map<String, Object?>? selectedAudio,
  Map<String, Object?>? selectedText,
}) {
  return <String, Object?>{
    'playing': playing,
    'playbackState': playbackState,
    'isBuffering': isBuffering,
    'ended': ended,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'bufferedMs': bufferedMs,
    'speed': speed,
    'videoWidth': videoWidth,
    'videoHeight': videoHeight,
    'pip': pip,
    'error': error,
    'cues': cues,
    'audioTracks': audioTracks,
    'subtitleTracks': subtitleTracks,
    'selectedAudio': selectedAudio,
    'selectedText': selectedText,
  };
}

Future<void> _emitEvent(Map<String, Object?> event) async {
  final data = const StandardMethodCodec()
      .encodeMethodCall(MethodCall('onMediaEvent', event));
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(orbitMedia3ChannelName, data, (ByteData? _) {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;
  late Future<Object?> Function(MethodCall call) respond;

  Future<Object?> defaultRespond(MethodCall call) async {
    switch (call.method) {
      case 'create':
        return 42;
      case 'getTracks':
        return _tracksMap();
      case 'isInPip':
        return false;
      case 'enterPip':
      case 'startBackground':
      case 'stopBackground':
      case 'release':
        return true;
      default:
        if (call.method == 'open' ||
            call.method == 'play' ||
            call.method == 'pause' ||
            call.method == 'seekTo' ||
            call.method == 'setSpeed' ||
            call.method == 'setVolume' ||
            call.method == 'selectTrack' ||
            call.method == 'setTextEnabled') {
          return true;
        }
        return null;
    }
  }

  setUp(() {
    calls = [];
    respond = defaultRespond;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return respond(call);
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('missing plugin is handled gracefully', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    expect(await player.create(), isNull);
    expect(player.available, isFalse);
    expect(player.textureId, isNull);
    expect(await player.play(), isFalse);
    expect(await player.open('https://example.test/v.mp4'), isFalse);
    expect(player.state.error, isNull);
    player.dispose();
  });

  test('non-Android platform is unavailable and never calls the channel',
      () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: false);
    expect(player.available, isFalse);
    expect(await player.create(), isNull);
    expect(await player.play(), isFalse);
    expect(await player.pause(), isFalse);
    expect(await player.setSpeed(1.5), isFalse);
    expect(await player.setVolume(0.5), isFalse);
    expect(await player.enterPip(), isFalse);
    expect(await player.getTracks(), MediaTracks.empty);
    expect(calls, isEmpty);
    expect(player.available, isFalse);
    player.dispose();
  });

  test('create returns the texture id and is idempotent', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    var notifications = 0;
    player.addListener(() => notifications++);

    expect(player.available, isFalse);
    expect(await player.create(), 42);
    expect(player.available, isTrue);
    expect(player.textureId, 42);
    expect(notifications, 1);

    expect(await player.create(), 42);
    expect(calls.where((call) => call.method == 'create'), hasLength(1));
    player.dispose();
  });

  test('open and transport methods send the expected arguments', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    await player.create();

    expect(
      await player.open(
        'http://127.0.0.1:4321/v/token/abc',
        startPosition: const Duration(seconds: 12),
        autoPlay: false,
      ),
      isTrue,
    );
    var call = calls.last;
    expect(call.method, 'open');
    expect(call.arguments, <String, Object?>{
      'url': 'http://127.0.0.1:4321/v/token/abc',
      'startPositionMs': 12000,
      'autoPlay': false,
    });

    expect(await player.open('https://example.test/v.mp4'), isTrue);
    call = calls.last;
    expect(call.arguments, <String, Object?>{
      'url': 'https://example.test/v.mp4',
      'startPositionMs': 0,
      'autoPlay': true,
    });

    expect(await player.play(), isTrue);
    expect(calls.last.method, 'play');

    expect(await player.pause(), isTrue);
    expect(calls.last.method, 'pause');

    expect(await player.seekTo(const Duration(milliseconds: 1500)), isTrue);
    expect(calls.last.method, 'seekTo');
    expect(calls.last.arguments, <String, Object?>{'ms': 1500});

    expect(await player.setSpeed(1.5), isTrue);
    expect(calls.last.method, 'setSpeed');
    expect(calls.last.arguments, <String, Object?>{'speed': 1.5});

    expect(await player.setVolume(0.4), isTrue);
    expect(calls.last.method, 'setVolume');
    expect(calls.last.arguments, <String, Object?>{'volume': 0.4});

    final sysBefore = await player.getSystemVolume();
    expect(sysBefore, isNull);
    expect(calls.last.method, 'getSystemVolume');

    final sysSet = await player.setSystemVolume(0.6);
    expect(sysSet, isNull);
    expect(calls.last.method, 'setSystemVolume');
    expect(calls.last.arguments, <String, Object?>{'volume': 0.6});

    final beforeInvalid = calls.length;
    await expectLater(
      player.open('  '),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(
      player.open(
        'https://example.test/v.mp4',
        startPosition: const Duration(milliseconds: -1),
      ),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(
      player.seekTo(const Duration(milliseconds: -1)),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(player.setSpeed(0), throwsA(isA<ArgumentError>()));
    await expectLater(player.setSpeed(5), throwsA(isA<ArgumentError>()));
    await expectLater(player.setVolume(-0.1), throwsA(isA<ArgumentError>()));
    await expectLater(player.setVolume(1.1), throwsA(isA<ArgumentError>()));
    expect(calls.length, beforeInvalid);
    player.dispose();
  });

  test('track listing, selection and subtitle toggling send correct args',
      () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    await player.create();
    await player.open('https://example.test/v.mp4');
    await _emitEvent(_event(
      audioTracks:
          (_tracksMap()['audioTracks']! as List).cast<Map<String, Object?>>(),
      subtitleTracks: (_tracksMap()['subtitleTracks']! as List)
          .cast<Map<String, Object?>>(),
      selectedAudio: <String, Object?>{'groupIndex': 2, 'trackIndex': 0},
    ));

    final tracks = await player.getTracks();
    expect(calls.last.method, 'getTracks');
    expect(tracks.audioTracks, hasLength(2));
    expect(tracks.audioTracks.first.label, 'English');
    expect(tracks.audioTracks.first.displayName, 'English');
    expect(tracks.audioTracks[1].language, 'es');
    expect(tracks.subtitleTracks, hasLength(1));
    expect(
      tracks.selectedAudio,
      const MediaTrackSelection(groupIndex: 2, trackIndex: 0),
    );
    expect(tracks.selectedText, isNull);
    expect(tracks.subtitlesEnabled, isFalse);
    expect(tracks.hasSubtitles, isTrue);

    expect(await player.selectAudioTrack(tracks.audioTracks[1]), isTrue);
    expect(calls.last.method, 'selectTrack');
    expect(calls.last.arguments, <String, Object?>{
      'type': 'audio',
      'groupIndex': 2,
      'trackIndex': 1,
    });

    expect(
        await player.selectSubtitleTrack(tracks.subtitleTracks.first), isTrue);
    expect(calls.last.arguments, <String, Object?>{
      'type': 'text',
      'groupIndex': 5,
      'trackIndex': 0,
    });

    expect(await player.selectSubtitleTrack(null), isTrue);
    expect(calls.last.arguments, <String, Object?>{
      'type': 'text',
      'groupIndex': 5,
      'trackIndex': null,
    });

    expect(await player.toggleSubtitles(), isTrue);
    expect(calls.last.arguments, <String, Object?>{
      'type': 'text',
      'groupIndex': 5,
      'trackIndex': 0,
    });

    await _emitEvent(_event(
      audioTracks:
          (_tracksMap()['audioTracks']! as List).cast<Map<String, Object?>>(),
      subtitleTracks: <Map<String, Object?>>[
        <String, Object?>{
          'index': 0,
          'groupIndex': 5,
          'trackIndex': 0,
          'language': 'en',
          'label': 'English CC',
          'codec': 'text/vtt',
          'selected': true,
        },
      ],
      selectedAudio: <String, Object?>{'groupIndex': 2, 'trackIndex': 1},
      selectedText: <String, Object?>{'groupIndex': 5, 'trackIndex': 0},
    ));
    expect(player.state.selectedText,
        const MediaTrackSelection(groupIndex: 5, trackIndex: 0));

    expect(await player.toggleSubtitles(), isTrue);
    expect(calls.last.arguments, <String, Object?>{
      'type': 'text',
      'groupIndex': 5,
      'trackIndex': null,
    });

    expect(await player.setTextEnabled(false), isTrue);
    expect(calls.last.method, 'setTextEnabled');
    expect(calls.last.arguments, <String, Object?>{'enabled': false});

    await _emitEvent(_event(
      selectedText: const <String, Object?>{},
    ));
    final beforeNoSubs = calls.length;
    expect(await player.toggleSubtitles(), isFalse);
    expect(calls.length, beforeNoSubs);
    player.dispose();
  });

  test('onMediaEvent updates state, cues, tracks, error and pip', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    await player.create();
    await player.open('https://example.test/v.mp4');
    var notifications = 0;
    player.addListener(() => notifications++);

    await _emitEvent(_event(
      playing: true,
      playbackState: 3,
      positionMs: 1234,
      durationMs: 90000,
      bufferedMs: 5000,
      speed: 1.5,
      videoWidth: 1920,
      videoHeight: 1080,
      cues: <String>['Hello', '  '],
      audioTracks:
          (_tracksMap()['audioTracks']! as List).cast<Map<String, Object?>>(),
      subtitleTracks: (_tracksMap()['subtitleTracks']! as List)
          .cast<Map<String, Object?>>(),
      selectedAudio: <String, Object?>{'groupIndex': 2, 'trackIndex': 0},
      selectedText: <String, Object?>{'groupIndex': 5, 'trackIndex': 0},
    ));

    var state = player.state;
    expect(notifications, 1);
    expect(state.playing, isTrue);
    expect(state.playbackState, 3);
    expect(state.isBuffering, isFalse);
    expect(state.ended, isFalse);
    expect(state.position, const Duration(milliseconds: 1234));
    expect(state.duration, const Duration(milliseconds: 90000));
    expect(state.buffered, const Duration(milliseconds: 5000));
    expect(state.speed, 1.5);
    expect(state.videoWidth, 1920);
    expect(state.videoHeight, 1080);
    expect(state.aspectRatio, closeTo(16 / 9, 0.0001));
    expect(state.hasVideo, isTrue);
    expect(state.cues, <String>['Hello']);
    expect(state.audioTracks, hasLength(2));
    expect(state.subtitleTracks, hasLength(1));
    expect(state.audioTracks.first.displayName, 'English');
    expect(state.selectedAudio,
        const MediaTrackSelection(groupIndex: 2, trackIndex: 0));
    expect(state.selectedText,
        const MediaTrackSelection(groupIndex: 5, trackIndex: 0));
    expect(state.pip, isFalse);
    expect(state.error, isNull);

    await _emitEvent(_event(
      playing: false,
      playbackState: 4,
      ended: true,
      positionMs: 90000,
      durationMs: 90000,
      bufferedMs: 90000,
      videoWidth: 1280,
      videoHeight: 720,
      pip: true,
      error:
          'ERROR_CODE_IO_BAD_HTTP_STATUS: failed http://127.0.0.1:4567/v/token/abcdef1234567890abcdef '
          'token=supersecret at /home/alice/vault/clip.mp4',
    ));
    state = player.state;
    expect(notifications, 2);
    expect(state.playing, isFalse);
    expect(state.ended, isTrue);
    expect(state.pip, isTrue);
    expect(state.error, isNotNull);
    expect(state.error, contains('ERROR_CODE_IO_BAD_HTTP_STATUS'));
    expect(state.error, contains('[redacted local URL]'));
    expect(state.error, contains('token=[redacted]'));
    expect(state.error, contains('[redacted path]'));
    expect(state.error, isNot(contains('127.0.0.1')));
    expect(state.error, isNot(contains('supersecret')));
    expect(state.error, isNot(contains('/home/alice')));
    player.dispose();
  });

  test('buffering and ended fall back to playbackState when flags are absent',
      () {
    final buffering = OrbitPlayerState.fromEvent(<Object?, Object?>{
      'playbackState': 2,
    });
    expect(buffering.isBuffering, isTrue);
    expect(buffering.ended, isFalse);
    final ended = OrbitPlayerState.fromEvent(<Object?, Object?>{
      'playbackState': 4,
    });
    expect(ended.isBuffering, isFalse);
    expect(ended.ended, isTrue);
  });

  test('platform errors are recorded and sanitized', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    await player.create();
    respond = (call) async {
      if (call.method == 'play') {
        throw PlatformException(
          code: 'play_failed',
          message:
              'cannot play http://127.0.0.1:9999/v/token/secret token=hidden',
        );
      }
      return true;
    };
    expect(await player.play(), isFalse);
    expect(player.state.error, isNotNull);
    expect(player.state.error, contains('play_failed'));
    expect(player.state.error, isNot(contains('127.0.0.1')));
    expect(player.state.error, isNot(contains('hidden')));
    expect(player.state.hasError, isTrue);
    player.dispose();
  });

  test('pip and background commands forward to the channel', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    await player.create();
    expect(await player.enterPip(), isTrue);
    expect(calls.last.method, 'enterPip');
    expect(await player.isInPip(), isFalse);
    expect(calls.last.method, 'isInPip');
    expect(await player.startBackground(), isTrue);
    expect(calls.last.method, 'startBackground');
    expect(await player.stopBackground(), isTrue);
    expect(calls.last.method, 'stopBackground');
    player.dispose();
  });

  test('release resets state and dispose releases once', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    await player.create();
    await _emitEvent(_event(
      playing: true,
      positionMs: 100,
      durationMs: 1000,
    ));
    expect(player.state.playing, isTrue);

    await player.release();
    expect(calls.last.method, 'release');
    expect(player.available, isFalse);
    expect(player.textureId, isNull);
    expect(player.state.playing, isFalse);
    expect(player.state.position, Duration.zero);

    expect(await player.create(), 42);
    expect(player.available, isTrue);
    player.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(
      calls.where((call) => call.method == 'release'),
      hasLength(2),
    );
    player.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(
      calls.where((call) => call.method == 'release'),
      hasLength(2),
    );
  });

  test('dispose without create does not send release', () async {
    final player = OrbitMedia3Player(channel: _channel, isAndroid: true);
    player.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
  });

  testWidgets('OrbitVideoSurface renders a Texture with the texture id',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            height: 180,
            child: OrbitVideoSurface(textureId: 11, aspectRatio: 16 / 9),
          ),
        ),
      ),
    );
    final texture = tester.widget<Texture>(find.byType(Texture));
    expect(texture.textureId, 11);
    final aspect = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(aspect.aspectRatio, closeTo(16 / 9, 0.0001));
  });
}
