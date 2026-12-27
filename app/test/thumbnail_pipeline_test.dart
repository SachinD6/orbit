import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_cipher.dart';
import 'package:orbit/core_crypto/crypto_worker.dart';
import 'package:orbit/vault/thumbnail_cache.dart';
import 'package:orbit/vault/thumbnail_pipeline.dart';
import 'package:path/path.dart' as p;

const _nodeIdA = 'ab1234567890abcdef1234567890abcd';
const _nodeIdB = 'cd1234567890abcdef1234567890abcd';

Uint8List _key([int seed = 9]) =>
    Uint8List.fromList(List<int>.generate(32, (i) => i + seed));

Uint8List _jpegPayload([int seed = 1]) => Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      0x00,
      0x10,
      ...utf8.encode('JFIF'),
      ...List<int>.generate(48, (i) => (i * 11 + seed) % 256),
    ]);

Uint8List _sealLegacyThumb({
  required Uint8List key,
  required String nodeId,
  required List<int> color,
  required Uint8List jpeg,
}) {
  final nonce = Uint8List.fromList(List<int>.generate(24, (i) => i + 3));
  final aad = Uint8List.fromList([
    ...utf8.encode('orbit-thumb-v1'),
    ...utf8.encode(nodeId),
  ]);
  final plain = Uint8List(3 + jpeg.length)
    ..setAll(0, color)
    ..setAll(3, jpeg);
  final sealed = defaultBlockCipher.seal(
    key: key,
    nonce: nonce,
    aad: aad,
    plaintext: plain,
  );
  return Uint8List(nonce.length + sealed.length)
    ..setAll(0, nonce)
    ..setAll(nonce.length, sealed);
}

ThumbnailEntry _entry(int id) => ThumbnailEntry(
      color: [id % 256, (id * 3) % 256, (id * 7) % 256],
      jpegBytes: _jpegPayload(id),
    );

void main() {
  group('ThumbnailCache sharded storage with worker pool', () {
    late Directory root;
    late CryptoWorker pool;
    late ThumbnailCache cache;
    late Uint8List key;

    setUp(() {
      root = Directory.systemTemp.createTempSync('orbit-thumb-sharded-');
      pool = CryptoWorker.forTesting(forceIsolate: true, poolSize: 2);
      key = _key();
      cache = ThumbnailCache(root, key, worker: pool, useWorkerPool: true);
    });

    tearDown(() async {
      await pool.dispose();
      if (root.existsSync()) {
        root.deleteSync(recursive: true);
      }
    });

    test('reads legacy flat thumb file via worker pool fallback', () async {
      final jpeg = _jpegPayload(42);
      final legacy = cache.legacyFileFor(_nodeIdA);
      expect(
        legacy.path,
        p.join(root.path, 'cache', 'thumbs', '$_nodeIdA.thumb'),
      );
      legacy.parent.createSync(recursive: true);
      legacy.writeAsBytesSync(
        _sealLegacyThumb(
          key: key,
          nodeId: _nodeIdA,
          color: const [12, 34, 56],
          jpeg: jpeg,
        ),
      );
      expect(cache.shardedFileFor(_nodeIdA).existsSync(), isFalse);

      final entry = await cache.get(_nodeIdA);
      expect(entry, isNotNull);
      expect(entry!.color, [12, 34, 56]);
      expect(entry.jpegBytes, jpeg);
      expect(pool.spawnedWorkerCount, greaterThanOrEqualTo(1));
    });

    test('put writes to sharded path and removes stale legacy flat file',
        () async {
      final legacy = cache.legacyFileFor(_nodeIdA);
      legacy.parent.createSync(recursive: true);
      legacy.writeAsBytesSync(
        _sealLegacyThumb(
          key: key,
          nodeId: _nodeIdA,
          color: const [1, 2, 3],
          jpeg: _jpegPayload(1),
        ),
      );

      final freshJpeg = _jpegPayload(99);
      await cache.put(_nodeIdA, freshJpeg, const [77, 88, 99]);

      final sharded = cache.shardedFileFor(_nodeIdA);
      expect(cache.fileFor(_nodeIdA).path, sharded.path);
      expect(
        sharded.path,
        p.join(root.path, 'cache', 'thumbs', 'ab', '$_nodeIdA.thumb'),
      );
      expect(sharded.existsSync(), isTrue);
      expect(legacy.existsSync(), isFalse);

      final entry = await cache.get(_nodeIdA);
      expect(entry, isNotNull);
      expect(entry!.color, [77, 88, 99]);
      expect(entry.jpegBytes, freshJpeg);
    });

    test('delete removes both sharded and legacy files', () async {
      await cache.put(_nodeIdB, _jpegPayload(7), const [4, 5, 6]);
      final sharded = cache.shardedFileFor(_nodeIdB);
      final legacy = cache.legacyFileFor(_nodeIdB);
      legacy.writeAsBytesSync(
        _sealLegacyThumb(
          key: key,
          nodeId: _nodeIdB,
          color: const [1, 1, 1],
          jpeg: _jpegPayload(2),
        ),
      );
      expect(sharded.existsSync(), isTrue);
      expect(legacy.existsSync(), isTrue);

      await cache.delete(_nodeIdB);

      expect(sharded.existsSync(), isFalse);
      expect(legacy.existsSync(), isFalse);
      expect(await cache.get(_nodeIdB), isNull);
    });
  });

  group('ThumbnailPipeline', () {
    test('returns SynchronousFuture immediately on warm peek hit', () async {
      final warm = _entry(1);
      var loads = 0;
      final pipeline = ThumbnailPipeline(
        peek: (nodeId, {fingerprint}) => nodeId == 'warm' ? warm : null,
        load: (nodeId, {fingerprint, isCancelled}) async {
          loads++;
          return _entry(2);
        },
      );
      addTearDown(pipeline.dispose);

      final handle = pipeline.request('warm');
      expect(handle.future, isA<SynchronousFuture<ThumbnailEntry?>>());
      expect(await handle.future, same(warm));
      expect(loads, 0);
      expect(pipeline.queuedCount, 0);
      expect(pipeline.activeCount, 0);
    });

    test('executes queued requests in LIFO order', () async {
      final gates = <String, Completer<ThumbnailEntry?>>{};
      final started = <String>[];
      final pipeline = ThumbnailPipeline(
        maxConcurrent: 2,
        maxQueued: 10,
        load: (nodeId, {fingerprint, isCancelled}) {
          started.add(nodeId);
          final gate = Completer<ThumbnailEntry?>();
          gates[nodeId] = gate;
          return gate.future;
        },
      );
      addTearDown(pipeline.dispose);

      final handles = <String, ThumbnailLoadHandle>{
        for (final id in ['n1', 'n2', 'n3', 'n4', 'n5', 'n6'])
          id: pipeline.request(id),
      };
      expect(started, ['n1', 'n2']);
      expect(pipeline.activeCount, 2);
      expect(pipeline.queuedCount, 4);

      gates['n1']!.complete(_entry(1));
      await handles['n1']!.future;
      expect(started, ['n1', 'n2', 'n6']);

      gates['n2']!.complete(_entry(2));
      await handles['n2']!.future;
      expect(started, ['n1', 'n2', 'n6', 'n5']);

      gates['n6']!.complete(_entry(6));
      await handles['n6']!.future;
      gates['n5']!.complete(_entry(5));
      await handles['n5']!.future;
      expect(started, ['n1', 'n2', 'n6', 'n5', 'n4', 'n3']);

      gates['n4']!.complete(_entry(4));
      gates['n3']!.complete(_entry(3));
      await Future.wait([handles['n4']!.future, handles['n3']!.future]);
      expect(pipeline.activeCount, 0);
      expect(pipeline.queuedCount, 0);
    });

    test('bounded queue drops oldest items when flooded with 50 requests',
        () async {
      final gates = <String, Completer<ThumbnailEntry?>>{};
      final started = <String>[];
      final pipeline = ThumbnailPipeline(
        maxConcurrent: 2,
        maxQueued: 30,
        load: (nodeId, {fingerprint, isCancelled}) {
          started.add(nodeId);
          final gate = Completer<ThumbnailEntry?>();
          gates[nodeId] = gate;
          return gate.future;
        },
      );
      addTearDown(pipeline.dispose);

      final handles = <ThumbnailLoadHandle>[
        for (var i = 0; i < 50; i++) pipeline.request('item-$i'),
      ];

      // 0 and 1 start immediately; 2..19 (18 items) are evicted; 20..49 stay queued.
      expect(pipeline.activeCount, 2);
      expect(pipeline.queuedCount, 30);
      expect(pipeline.droppedCount, 18);

      for (var i = 2; i < 20; i++) {
        expect(await handles[i].future, isNull);
      }

      // Drain remaining active and queued entries.
      while (gates.isNotEmpty) {
        final keys = gates.keys.toList();
        for (final id in keys) {
          final idx = int.parse(id.split('-').last);
          gates.remove(id)!.complete(_entry(idx));
        }
        await Future<void>.delayed(Duration.zero);
      }
      final results = await Future.wait([for (final h in handles) h.future]);
      expect(results[0], isNotNull);
      expect(results[1], isNotNull);
      for (var i = 20; i < 50; i++) {
        expect(results[i], isNotNull);
      }
      expect(started.length, 32);
      expect(started.sublist(2), [for (var i = 49; i >= 20; i--) 'item-$i']);
    });

    test(
        'cancelling queued handles prevents load and refcounts deduplicated waiters',
        () async {
      final gates = <String, Completer<ThumbnailEntry?>>{};
      final started = <String>[];
      final pipeline = ThumbnailPipeline(
        maxConcurrent: 1,
        maxQueued: 10,
        load: (nodeId, {fingerprint, isCancelled}) {
          started.add(nodeId);
          final gate = Completer<ThumbnailEntry?>();
          gates[nodeId] = gate;
          return gate.future;
        },
      );
      addTearDown(pipeline.dispose);

      final active = pipeline.request('active');
      final dropMe = pipeline.request('drop-me');
      final shared1 = pipeline.request('shared');
      final shared2 = pipeline.request('shared');
      final bumpMe = pipeline.request('bump-me');
      // Re-requesting 'shared' bumps it above 'bump-me' in LIFO order.
      final shared3 = pipeline.request('shared');

      dropMe.cancel();
      expect(dropMe.isCancelled, isTrue);
      expect(await dropMe.future, isNull);
      expect(pipeline.cancelledBeforeStartCount, 1);

      // Cancelling 2 of 3 waiters keeps 'shared' queued and alive.
      shared1.cancel();
      shared2.cancel();
      expect(await shared1.future, isNull);
      expect(await shared2.future, isNull);
      expect(pipeline.cancelledBeforeStartCount, 1);
      expect(pipeline.queuedCount, 2);

      // Release active -> 'shared' runs before 'bump-me' because it was bumped.
      gates['active']!.complete(_entry(1));
      await active.future;
      expect(started, ['active', 'shared']);

      gates['shared']!.complete(_entry(2));
      final sharedResult = await shared3.future;
      expect(sharedResult, isNotNull);
      expect(sharedResult!.color, _entry(2).color);

      gates['bump-me']!.complete(_entry(3));
      expect(await bumpMe.future, isNotNull);
      expect(started, ['active', 'shared', 'bump-me']);
    });

    test('invalidate drops queued entry and allows fresh reload', () async {
      final gates = <String, Completer<ThumbnailEntry?>>{};
      var callCount = 0;
      final pipeline = ThumbnailPipeline(
        maxConcurrent: 1,
        maxQueued: 10,
        load: (nodeId, {fingerprint, isCancelled}) {
          callCount++;
          final key = '$nodeId-$callCount';
          final gate = Completer<ThumbnailEntry?>();
          gates[key] = gate;
          return gate.future;
        },
      );
      addTearDown(pipeline.dispose);

      final first = pipeline.request('hold');
      final stale = pipeline.request('target', fingerprint: 'v1');
      pipeline.invalidate('target');
      expect(await stale.future, isNull);

      final fresh = pipeline.request('target', fingerprint: 'v2');
      gates['hold-1']!.complete(_entry(1));
      await first.future;

      gates['target-2']!.complete(_entry(22));
      final result = await fresh.future;
      expect(result, isNotNull);
      expect(result!.color, _entry(22).color);
      expect(callCount, 2);
    });

    test('dispose completes waiting handles with null and blocks new requests',
        () async {
      final gate = Completer<ThumbnailEntry?>();
      final pipeline = ThumbnailPipeline(
        maxConcurrent: 1,
        maxQueued: 10,
        load: (nodeId, {fingerprint, isCancelled}) => gate.future,
      );

      final active = pipeline.request('a');
      final queued = pipeline.request('b');

      pipeline.dispose();

      expect(await active.future, isNull);
      expect(await queued.future, isNull);
      expect(pipeline.queuedCount, 0);

      final after = pipeline.request('c');
      expect(after.future, isA<SynchronousFuture<ThumbnailEntry?>>());
      expect(await after.future, isNull);

      gate.complete(_entry(9));
    });

    test(
        're-requesting after cancelling active load starts a fresh load and '
        'invalidate completes active waiters', () async {
      final gates = <Completer<ThumbnailEntry?>>[];
      final pipeline = ThumbnailPipeline(
        maxConcurrent: 2,
        maxQueued: 10,
        load: (nodeId, {fingerprint, isCancelled}) {
          final gate = Completer<ThumbnailEntry?>();
          gates.add(gate);
          return gate.future;
        },
      );
      addTearDown(pipeline.dispose);

      final first = pipeline.request('x');
      first.cancel();
      expect(gates, hasLength(1));

      final second = pipeline.request('x');
      expect(gates, hasLength(2));
      gates[0].complete(_entry(1));
      gates[1].complete(_entry(2));
      expect(await first.future, isNull);
      expect((await second.future)?.color, _entry(2).color);

      final third = pipeline.request('y');
      expect(gates, hasLength(3));
      pipeline.invalidate('y');
      expect(await third.future, isNull);
      gates[2].complete(_entry(3));
    });
  });
}
