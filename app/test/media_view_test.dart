import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/main.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/ui/theme.dart';
import 'package:orbit/vault/metadata_sync.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:orbit/viewer/media_view.dart';
import 'package:orbit/viewer/viewer_screen.dart';
import 'package:video_player/video_player.dart';

class _FakeStreamService extends VaultService {
  _FakeStreamService({
    required super.db,
    required super.gateway,
    required super.metadataGateway,
    required super.session,
    required super.clockFactory,
  });

  int streamOpens = 0;
  int stopCalls = 0;
  String? lastNodeId;

  @override
  Future<Uint8List> readFileBytes(String nodeId) async {
    throw StateError('media must stream instead of reading the whole file');
  }

  @override
  Future<MediaStreamHandle> openMediaStream(String nodeId) async {
    streamOpens++;
    lastNodeId = nodeId;
    return MediaStreamHandle(
      url: 'http://127.0.0.1:9/v/token/$nodeId',
      contentType: 'video/mp4',
      stop: () async {
        stopCalls++;
      },
    );
  }
}

class _FakeVideoController extends VideoPlayerController {
  _FakeVideoController() : super.networkUrl(Uri());

  bool disposed = false;

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(seconds: 90),
      size: Size(1920, 1080),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

_FakeStreamService _service() {
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  return _FakeStreamService(
    db: db,
    gateway: FakeGateway(),
    metadataGateway: InMemoryMetadataGateway(),
    session: VaultSession.fromMasterKey(Uint8List(32)),
    clockFactory: () => const HybridClock(
      physicalMillis: 1700000000000,
      counter: 0,
      deviceId: 'media-view-test',
    ),
  );
}

Widget _app(Widget home, _FakeStreamService service) {
  return ProviderScope(
    overrides: [vaultServiceProvider.overrideWithValue(service)],
    child: MaterialApp(theme: orbitTheme(), home: home),
  );
}

void _useView(WidgetTester tester, {double textScale = 1.0}) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  testWidgets('an mp4 opens the media view and reports a player failure',
      (tester) async {
    _useView(tester);
    final service = _service();
    await tester.pumpWidget(
      _app(
        const ViewerScreen(nodeId: 'node-1', name: 'clip.mp4'),
        service,
      ),
    );
    await tester.pumpAndSettle();

    expect(service.streamOpens, 1);
    expect(service.lastNodeId, 'node-1');
    expect(find.text('Preview not available yet'), findsNothing);
    expect(find.text('No preview for this file type yet'), findsNothing);
    expect(find.byKey(const ValueKey('media-error')), findsOneWidget);
    expect(find.text('This phone cannot play this file.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(service.stopCalls, 1);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(service.streamOpens, 2);
    expect(find.text('This phone cannot play this file.'), findsOneWidget);
    expect(service.stopCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an mp3 shows the audio card and survives 200 percent text',
      (tester) async {
    _useView(tester, textScale: 2.0);
    final service = _service();
    final controller = _FakeVideoController();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: MediaView(
            nodeId: 'node-1',
            name: 'song.mp3',
            controllerFactory: (_) => controller,
          ),
        ),
        service,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('song.mp3'), findsOneWidget);
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(find.byKey(const ValueKey('media-seek')), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(controller.value.isPlaying, isFalse);
    expect(find.text('Play'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.disposed, isTrue);
    expect(service.stopCalls, 1);
  });

  testWidgets('video controls toggle, mute, seek, and pause in background',
      (tester) async {
    _useView(tester);
    final service = _service();
    final controller = _FakeVideoController();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: MediaView(
            nodeId: 'node-1',
            name: 'clip.mp4',
            controllerFactory: (_) => controller,
          ),
        ),
        service,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Mute'), findsOneWidget);
    final aspect = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(aspect.aspectRatio, closeTo(1920 / 1080, 0.001));

    await tester.tap(find.byTooltip('Mute'));
    await tester.pump();
    expect(controller.value.volume, 0);
    expect(find.byTooltip('Unmute'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(controller.value.isPlaying, isFalse);
    expect(find.byTooltip('Play'), findsOneWidget);

    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(controller.value.isPlaying, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(controller.value.isPlaying, isFalse);

    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(controller.value.isPlaying, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(controller.value.isPlaying, isFalse);

    await tester.tap(find.byType(MediaView));
    await tester.pump();
    expect(find.byTooltip('Play'), findsNothing);
    await tester.tap(find.byType(MediaView));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.disposed, isTrue);
    expect(service.stopCalls, 1);
  });

  testWidgets('mkv, mov, webm, and transport streams use the video player',
      (tester) async {
    _useView(tester);
    for (final name in const [
      'clip.mkv',
      'clip.mov',
      'clip.webm',
      'clip.ts',
      'clip.3gp',
      'clip.flv',
    ]) {
      final service = _service();
      final controller = _FakeVideoController();
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: MediaView(
              nodeId: 'node-1',
              name: name,
              controllerFactory: (_) => controller,
            ),
          ),
          service,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayer), findsOneWidget, reason: name);
      expect(find.byKey(const ValueKey('media-error')), findsNothing,
          reason: name);
      expect(find.byType(Slider), findsOneWidget, reason: name);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(controller.disposed, isTrue, reason: name);
      expect(service.stopCalls, 1, reason: name);
    }
  });
}
