import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:orbit/library/category_screen.dart';
import 'package:orbit/ui/components.dart';
import 'package:orbit/ui/format.dart';
import 'package:orbit/vault/media_thumbnail_bridge.dart';
import 'package:orbit/vault/thumbnail_cache.dart';
import 'package:orbit/vault/thumbnail_pipeline.dart';

import 'sqlcipher_host.dart';
import 'ui_harness.dart';

OrbitNode _imageNode(String id, String name, int physicalMillis, int counter) {
  final clock = HybridClock(
    physicalMillis: physicalMillis,
    counter: counter,
    deviceId: 'pagination-test',
  );
  return OrbitNode(
    id: id,
    parentId: null,
    name: name,
    kind: NodeKind.fileNode,
    createdClock: clock,
    updatedClock: clock,
  );
}

Future<void> _seedImagesAcrossMonths(OrbitDatabase db) async {
  // 950 images across 6 distinct months (oldest: Jul 2026, newest: Dec 2026).
  // Month distribution (newest first):
  //   Dec 2026: 160
  //   Nov 2026: 160
  //   Oct 2026: 160
  //   Sep 2026: 160
  //   Aug 2026: 160
  //   Jul 2026: 150
  final items =
      <({OrbitNode node, FileVersion version, List<PartRef> parts})>[];
  var index = 0;
  for (var monthOffset = 0; monthOffset < 6; monthOffset++) {
    final month = 12 - monthOffset;
    final count = monthOffset == 5 ? 150 : 160;
    for (var i = 0; i < count; i++) {
      final id = 'img-${index.toString().padLeft(4, '0')}';
      // Spread strictly descending across days inside the month.
      final day = 28 - (i ~/ 6);
      final hour = 23 - (i % 6);
      final ts = DateTime(2026, month, day, hour, 59 - (i % 60))
          .millisecondsSinceEpoch;
      final clock = HybridClock(
        physicalMillis: ts,
        counter: 10000 - index,
        deviceId: 'pagination-test',
      );
      items.add((
        node: _imageNode(id, '$id.png', ts, 10000 - index),
        version: FileVersion(
          id: 'v-$id',
          nodeId: id,
          size: 1024 + i,
          blockSize: 16,
          partBlockCount: 1,
          totalBlocks: 1,
          wrappedFileKey: Uint8List(56),
          dedupHash: 'hash-$id',
          createdClock: clock,
        ),
        parts: const <PartRef>[],
      ));
      index++;
    }
  }
  await db.batchSaveNodesAndVersions(items);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxPumps = 60,
}) async {
  for (var i = 0; i < maxPumps; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (condition()) return;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureHostSqlCipherForTests();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(thumbnailChannelName),
      (call) async => null,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(thumbnailChannelName),
      null,
    );
  });

  testWidgets(
      'category sliding window paginates past 500 items, stays <= 800, and jumps by month',
      (tester) async {
    final app = await startUi(tester, width: 390, height: 900);
    await _seedImagesAcrossMonths(app.db);
    await tester.pumpAndSettle();

    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const CategoryScreen(filter: FileFilter.images),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pageFinder = find.byKey(const ValueKey('category-filter-images'));
    expect(pageFinder, findsOneWidget);
    final dynamic pageState = tester.state(pageFinder);

    await _pumpUntil(
      tester,
      () =>
          (pageState.debugLoadedCount as int) >= 200 &&
          (pageState.debugMonthBuckets as List<TimelineMonthBucket>).length ==
              6,
    );
    await tester.pumpAndSettle();

    expect(pageState.debugLoadedCount as int, 200);
    expect(pageState.debugHasMoreAfter as bool, isTrue);
    expect(pageState.debugHasMoreBefore as bool, isFalse);

    final buckets = pageState.debugMonthBuckets as List<TimelineMonthBucket>;
    expect(buckets.length, 6);
    expect(buckets.first.year, 2026);
    expect(buckets.first.month, 12);
    expect(buckets.last.year, 2026);
    expect(buckets.last.month, 7);

    // Scroll repeatedly toward the bottom to load past the old 500-item cap
    // while keeping the in-memory sliding window strictly bounded at <= 800.
    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: pageFinder,
            matching: find.byType(Scrollable),
          )
          .first,
    );

    var sawPast500 = false;
    var sawTail = false;
    for (var step = 0; step < 30; step++) {
      final position = scrollable.position;
      scrollable.position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      final loaded = pageState.debugLoadedCount as int;
      expect(loaded, lessThanOrEqualTo(800));
      if (loaded > 500) sawPast500 = true;
      if (!(pageState.debugHasMoreAfter as bool)) {
        sawTail = true;
        break;
      }
    }

    expect(sawPast500, isTrue, reason: 'must paginate past old 500-item cap');
    expect(sawTail, isTrue, reason: 'must reach the oldest page of 950 items');
    expect(pageState.debugLoadedCount as int, 800);
    expect(pageState.debugHasMoreBefore as bool, isTrue);

    // Invoke the month-scrubber jump directly to July 2026 (oldest month).
    final timeline = tester.widget<OrbitTimelineScroll>(
      find.descendant(
        of: pageFinder,
        matching: find.byType(OrbitTimelineScroll),
      ),
    );
    expect(timeline.monthBuckets, isNotNull);
    expect(timeline.monthBuckets!.length, 6);
    expect(timeline.onJumpToMonth, isNotNull);

    final oldestBucket = buckets.last;
    timeline.onJumpToMonth!(oldestBucket);
    await _pumpUntil(
      tester,
      () => (pageState.debugLoadedCount as int) == oldestBucket.count,
    );
    await tester.pumpAndSettle();

    expect(pageState.debugHasMoreBefore as bool, isTrue);
    expect(pageState.debugLoadedCount as int, oldestBucket.count);
    expect(
      find.byKey(const ValueKey('category-item-img-0800')),
      findsOneWidget,
    );

    await stopUi(tester);
  });

  testWidgets('ThumbnailImage cancels active ThumbnailLoadHandle on dispose',
      (tester) async {
    final completers = <String, Completer<ThumbnailEntry?>>{};
    final pipeline = ThumbnailPipeline(
      maxConcurrent: 1,
      maxQueued: 10,
      load: (nodeId, {fingerprint, isCancelled}) {
        final completer = Completer<ThumbnailEntry?>();
        completers[nodeId] = completer;
        return completer.future;
      },
    );
    addTearDown(pipeline.dispose);

    ThumbnailLoadHandle? activeHandle;
    ThumbnailLoadHandle loader(String nodeId, {String? fingerprint}) {
      final handle = pipeline.request(nodeId, fingerprint: fingerprint);
      activeHandle = handle;
      return handle;
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ThumbnailImage(
            nodeId: 'n1',
            name: 'photo.png',
            loadThumbnailHandle: loader,
            thumbnailFingerprint: '1:photo.png:100:1',
          ),
        ),
      ),
    );
    expect(activeHandle, isNotNull);
    expect(activeHandle!.isCancelled, isFalse);

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    expect(activeHandle!.isCancelled, isTrue);
    completers['n1']?.complete(null);
    await tester.pump();

    // Also verify a queued (not-yet-started) request is removed before start.
    final blocker = pipeline.request('blocker');
    final queuedHandle = pipeline.request('queued-node');
    expect(pipeline.queuedCount, 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ThumbnailImage(
            nodeId: 'queued-widget',
            name: 'queued.png',
            loadThumbnailHandle: (id, {fingerprint}) {
              final h = pipeline.request(id, fingerprint: fingerprint);
              activeHandle = h;
              return h;
            },
            thumbnailFingerprint: '1:queued.png:200:2',
          ),
        ),
      ),
    );
    expect(pipeline.queuedCount, 2);

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    expect(activeHandle!.isCancelled, isTrue);
    expect(pipeline.queuedCount, 1);
    expect(pipeline.cancelledBeforeStartCount, 1);

    queuedHandle.cancel();
    blocker.cancel();
    completers['blocker']?.complete(null);
  });

  test(
      'categoryFilesPageResult preserves continuation when candidate scan hits cap',
      () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    await db.saveNode(
      OrbitNode(
        id: 'trashed-folder',
        parentId: null,
        name: 'Old Trash',
        kind: NodeKind.folder,
        createdClock:
            const HybridClock(physicalMillis: 10000, counter: 0, deviceId: 'd'),
        updatedClock:
            const HybridClock(physicalMillis: 10000, counter: 0, deviceId: 'd'),
        deletedClock:
            const HybridClock(physicalMillis: 10001, counter: 0, deviceId: 'd'),
      ),
    );
    await db.saveNode(
      OrbitNode(
        id: 'newest-visible',
        parentId: null,
        name: 'top.png',
        kind: NodeKind.fileNode,
        createdClock:
            const HybridClock(physicalMillis: 9000, counter: 0, deviceId: 'd'),
        updatedClock:
            const HybridClock(physicalMillis: 9000, counter: 0, deviceId: 'd'),
      ),
    );
    for (var i = 0; i < 2050; i++) {
      await db.saveNode(
        OrbitNode(
          id: 'hidden-$i',
          parentId: 'trashed-folder',
          name: 'h-$i.png',
          kind: NodeKind.fileNode,
          createdClock:
              HybridClock(physicalMillis: 8000 - i, counter: 0, deviceId: 'd'),
          updatedClock:
              HybridClock(physicalMillis: 8000 - i, counter: 0, deviceId: 'd'),
        ),
      );
    }
    await db.saveNode(
      OrbitNode(
        id: 'older-visible',
        parentId: null,
        name: 'bottom.png',
        kind: NodeKind.fileNode,
        createdClock:
            const HybridClock(physicalMillis: 1000, counter: 0, deviceId: 'd'),
        updatedClock:
            const HybridClock(physicalMillis: 1000, counter: 0, deviceId: 'd'),
      ),
    );

    final first = await db.categoryFilesPageResult(FileFilter.images, limit: 1);
    expect(first.entries.map((e) => e.row.id), ['newest-visible']);
    expect(first.hasMore, isTrue);

    final scanHit = await db.categoryFilesPageResult(
      FileFilter.images,
      limit: 1,
      afterCursor: first.nextCursor,
    );
    expect(scanHit.entries, isEmpty);
    expect(scanHit.hasMore, isTrue);
    expect(scanHit.nextCursor, isNotNull);

    final continued = await db.categoryFilesPageResult(
      FileFilter.images,
      limit: 1,
      afterCursor: scanHit.nextCursor,
    );
    expect(continued.entries.map((e) => e.row.id), ['older-visible']);
  });
}
