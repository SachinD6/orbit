import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:orbit/ui/components.dart';
import 'package:orbit/vault/local_metadata_gateway.dart';
import 'package:orbit/vault/media_thumbnail_bridge.dart';
import 'package:orbit/vault/secret_store.dart';
import 'package:orbit/vault/thumbnail_cache.dart';
import 'package:orbit/vault/thumbnail_generator.dart';
import 'package:orbit/vault/thumbnail_pipeline.dart';
import 'package:orbit/vault/vault_service.dart';
import 'package:path/path.dart' as p;

ThumbnailEntry _realEntry(int color) => ThumbnailEntry(
      color: [color, color, color],
      jpegBytes: _solidJpeg(color),
    );

Uint8List _solidJpeg(int value) {
  final image = img.Image(width: 8, height: 8);
  img.fill(image, color: img.ColorRgb8(value, 100, 150));
  return Uint8List.fromList(img.encodeJpg(image, quality: 75));
}

class _MutableMediaExtractor extends MediaThumbnailExtractor {
  ThumbnailEntry? videoResult;
  int videoCalls = 0;

  @override
  Future<ThumbnailEntry?> extractVideoFrame(String url) async {
    videoCalls++;
    return videoResult;
  }

  @override
  Future<ThumbnailEntry?> extractAudioArtwork(String url) async => null;
}

class _StreamingLocalGateway
    implements TelegramGateway, StreamingDownloadGateway {
  _StreamingLocalGateway(this._inner);

  final LocalGateway _inner;
  final List<({String remoteFileId, int priority, bool keepWarm})> calls = [];
  final List<String> cancelled = [];

  @override
  Future<String> createVaultChannel() => _inner.createVaultChannel();

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      _inner.sendPart(uploadId, partNumber, partCount, bytes);

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) =>
      _inner.downloadRange(remoteFileId, offset, limit);

  @override
  Future<Uint8List> downloadRangeWithOptions(
    String remoteFileId,
    int offset,
    int limit, {
    DownloadRangeOptions options = const DownloadRangeOptions(),
  }) {
    calls.add((
      remoteFileId: remoteFileId,
      priority: options.priority,
      keepWarm: options.keepWarm,
    ));
    return _inner.downloadRange(remoteFileId, offset, limit);
  }

  @override
  Future<void> cancelDownload(String remoteFileId) async {
    cancelled.add(remoteFileId);
  }

  @override
  Future<int> captionLengthMax() => _inner.captionLengthMax();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      _inner.listPartRefs(uploadId);
}

Future<
    ({
      VaultService service,
      OrbitDatabase db,
      _StreamingLocalGateway gateway,
      _MutableMediaExtractor media,
    })> _makeHarness() async {
  final root = Directory.systemTemp.createTempSync('orbit-restore-fix-');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final appDir = Directory(p.join(root.path, 'app'))
    ..createSync(recursive: true);
  final dataDir = Directory(p.join(root.path, 'data'))
    ..createSync(recursive: true);
  final local = await LocalGateway.open(dataDir);
  final gateway = _StreamingLocalGateway(local);
  final db = OrbitDatabase.memory();
  addTearDown(db.close);
  final session = VaultSession.fromMasterKey(
    Uint8List.fromList(List<int>.generate(32, (i) => i + 11)),
  );
  final media = _MutableMediaExtractor();
  var tick = 0;
  HybridClock clock() {
    tick++;
    return HybridClock(
      physicalMillis: 1700000000000 + tick,
      counter: tick,
      deviceId: 'restore-fix-test',
    );
  }

  final generator = ThumbnailGenerator(
    mediaExtractor: media,
    taskRunner: runThumbnailTaskInline,
  );
  final service = VaultService(
    db: db,
    gateway: gateway,
    metadataGateway: LocalMetadataGateway(dataDir),
    session: session,
    clockFactory: clock,
    appDirectory: appDir,
    thumbnailGenerator: generator,
  );
  return (service: service, db: db, gateway: gateway, media: media);
}

void main() {
  test(
      'negative cache expires after failureRetryAfter so transient errors heal',
      () async {
    var clockTime = DateTime(2026, 1, 1, 12, 0, 0);
    var attempts = 0;
    final generator = ThumbnailGenerator(
      taskRunner: runThumbnailTaskInline,
      failureRetryAfter: const Duration(seconds: 20),
      now: () => clockTime,
      imageDecoder: (bytes) async => _realEntry(42),
    );
    final req = ThumbnailRequest(
      nodeId: 'transient-img',
      name: 'photo.png',
      versionId: 'v1',
      size: 4,
      readBytes: () async {
        attempts++;
        if (attempts == 1) {
          throw const GatewayFailure('temporary network blip');
        }
        return Uint8List.fromList([1, 2, 3, 4]);
      },
      openStream: () async => ThumbnailMediaStream(
        url: 'http://127.0.0.1:1/x',
        stop: () async {},
      ),
    );

    expect(await generator.generate(req), isNull);
    expect(attempts, 1);

    // Still inside retry window: returns negative-cached null immediately.
    clockTime = clockTime.add(const Duration(seconds: 10));
    expect(await generator.generate(req), isNull);
    expect(attempts, 1);

    // After TTL elapses: retries and succeeds.
    clockTime = clockTime.add(const Duration(seconds: 11));
    final recovered = await generator.generate(req);
    expect(recovered, isNotNull);
    expect(recovered!.isFallback, isFalse);
    expect(attempts, 2);
  });

  test(
      'video fallback cover is not persisted to disk and later real frame saves',
      () async {
    final harness = await _makeHarness();
    final videoId = await harness.service.importFile(
      null,
      'big.mp4',
      Uint8List.fromList(List<int>.generate(256, (i) => i)),
    );
    final cacheFile = harness.service.thumbnailCache!.fileFor(videoId);

    // First attempt fails frame extraction -> fallback cover returned, not cached on disk.
    harness.media.videoResult = null;
    final fallback = await harness.service.thumbnailEntryFor(videoId);
    expect(fallback, isNotNull);
    expect(fallback!.isFallback, isTrue);
    expect(cacheFile.existsSync(), isFalse);

    // Once extraction works, next load persists the real thumbnail to disk.
    harness.media.videoResult = _realEntry(77);
    final real = await harness.service.thumbnailEntryFor(videoId);
    expect(real, isNotNull);
    expect(real!.isFallback, isFalse);
    expect(real.color, [77, 77, 77]);
    expect(cacheFile.existsSync(), isTrue);
  });

  test('warmThumbnailFromBytes caches real image thumb and emits update',
      () async {
    final harness = await _makeHarness();
    final imageBytes = _solidJpeg(180);
    final nodeId = await harness.service.importFile(
      null,
      'restored.jpg',
      imageBytes,
    );
    final updates = <String>[];
    final sub = harness.service.thumbnailUpdates.listen(updates.add);
    addTearDown(sub.cancel);

    await harness.service.warmThumbnailFromBytes(
      nodeId: nodeId,
      name: 'restored.jpg',
      bytes: imageBytes,
    );
    await pumpEventQueue();

    expect(updates, contains(nodeId));
    expect(harness.service.peekThumbnail(nodeId), isNotNull);
    expect(
      harness.service.thumbnailCache!.fileFor(nodeId).existsSync(),
      isTrue,
    );
  });

  test(
      'active playback pauses cold remote thumbnails while warm hits stay instant',
      () async {
    final harness = await _makeHarness();
    final warmImageBytes = _solidJpeg(90);
    final warmId = await harness.service.importFile(
      null,
      'warm.jpg',
      warmImageBytes,
    );
    await harness.service.warmThumbnailFromBytes(
      nodeId: warmId,
      name: 'warm.jpg',
      bytes: warmImageBytes,
    );
    final coldVideoId = await harness.service.importFile(
      null,
      'movie.mp4',
      Uint8List.fromList(List<int>.generate(256, (i) => i)),
    );
    harness.media.videoResult = _realEntry(33);

    final updates = <String>[];
    final sub = harness.service.thumbnailUpdates.listen(updates.add);
    addTearDown(sub.cancel);

    final playback = await harness.service.openMediaStream(coldVideoId);
    // Warm hit returns instantly even while playback is active.
    expect(harness.service.peekThumbnail(warmId), isNotNull);

    // Cold remote thumbnail waits until foreground playback stops.
    final coldFuture = harness.service.thumbnailEntryFor(coldVideoId);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(harness.media.videoCalls, 0);

    await playback.stop();
    final entry = await coldFuture.timeout(const Duration(seconds: 5));
    expect(entry, isNotNull);
    expect(entry!.isFallback, isFalse);
    expect(harness.media.videoCalls, 1);
    expect(updates, contains(coldVideoId));
  });

  testWidgets('ThumbnailImage retries dropped handle and refreshes on update',
      (tester) async {
    final updates = StreamController<String>.broadcast();
    addTearDown(updates.close);

    // Part 1: LIFO drop triggers automatic retry.
    final gate = Completer<ThumbnailEntry?>();
    var calls = 0;
    final pipeline = ThumbnailPipeline(
      maxConcurrent: 1,
      maxQueued: 0,
      load: (nodeId, {fingerprint, isCancelled}) {
        calls++;
        if (nodeId == 'blocker') return gate.future;
        return Future.value(_realEntry(55));
      },
    );
    addTearDown(pipeline.dispose);
    final blocker = pipeline.request('blocker');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ThumbnailImage(
            nodeId: 'dropped-node',
            name: 'photo.jpg',
            loadThumbnailHandle: pipeline.request,
            thumbnailUpdates: updates.stream,
          ),
        ),
      ),
    );
    await tester.pump();
    // Dropped while blocker holds the slot.
    expect(pipeline.droppedCount, 1);
    expect(calls, 1);

    // Release blocker and let the 500ms retry timer fire.
    gate.complete(_realEntry(10));
    await blocker.future;
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pump();
    expect(calls, 2);

    // Part 2: synchronous cache-hit handle on update replaces rendered fallback.
    final fallbackEntry = ThumbnailEntry(
      color: const [10, 10, 10],
      jpegBytes: _solidJpeg(10),
      isFallback: true,
    );
    final realEntry = _realEntry(200);
    ThumbnailEntry? warmedEntry;
    var updateLoads = 0;
    final refreshPipeline = ThumbnailPipeline(
      peek: (nodeId, {fingerprint}) =>
          nodeId == 'video-node' ? warmedEntry : null,
      load: (nodeId, {fingerprint, isCancelled}) async {
        updateLoads++;
        return fallbackEntry;
      },
    );
    addTearDown(refreshPipeline.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ThumbnailImage(
            nodeId: 'video-node',
            name: 'clip.mp4',
            loadThumbnailHandle: refreshPipeline.request,
            thumbnailUpdates: updates.stream,
          ),
        ),
      ),
    );
    Uint8List renderedBytes() {
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image;
      final inner = provider is ResizeImage ? provider.imageProvider : provider;
      return (inner as MemoryImage).bytes;
    }

    await tester.pump();
    expect(updateLoads, 1);
    expect(renderedBytes(), fallbackEntry.jpegBytes);

    warmedEntry = realEntry;
    updates.add('video-node');
    await tester.pump();
    await tester.pump();
    expect(updateLoads, 1);
    expect(renderedBytes(), realEntry.jpegBytes);
  });

  test(
      'ThumbnailGenerator keeps shared flight alive when only one waiter cancels',
      () async {
    var firstCancelled = false;
    final gate = Completer<Uint8List>();
    var reads = 0;
    final generator = ThumbnailGenerator(
      taskRunner: runThumbnailTaskInline,
      imageDecoder: (bytes) async => _realEntry(88),
    );
    ThumbnailRequest req(bool Function()? isCancelled) => ThumbnailRequest(
          nodeId: 'shared-cancel',
          name: 'photo.png',
          versionId: 'v1',
          size: 4,
          isCancelled: isCancelled,
          readBytes: () async {
            reads++;
            return gate.future;
          },
          openStream: () async => ThumbnailMediaStream(
            url: 'http://127.0.0.1:1/x',
            stop: () async {},
          ),
        );

    final first = generator.generate(req(() => firstCancelled));
    final second = generator.generate(req(null));
    firstCancelled = true;
    gate.complete(Uint8List.fromList([1, 2, 3, 4]));
    final results = await Future.wait([first, second]);
    expect(reads, 1);
    expect(results[1], isNotNull);
    expect(results[1]!.color, [88, 88, 88]);
  });
}
