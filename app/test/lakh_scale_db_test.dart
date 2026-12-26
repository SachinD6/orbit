import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/file_kinds.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/db/database.dart';
import 'package:sqlite3/sqlite3.dart';

import 'sqlcipher_host.dart';

HybridClock _clock(
  int physical, {
  int? counter,
  String device = 'lakh-test',
}) =>
    HybridClock(
      physicalMillis: physical,
      counter: counter ?? physical,
      deviceId: device,
    );

OrbitNode _node(
  String id,
  String name,
  NodeKind kind, {
  String? parentId,
  int physical = 1000,
  int? counter,
  String device = 'lakh-test',
  bool deleted = false,
}) {
  final clock = _clock(physical, counter: counter, device: device);
  return OrbitNode(
    id: id,
    parentId: parentId,
    name: name,
    kind: kind,
    createdClock: clock,
    updatedClock: clock,
    deletedClock: deleted ? clock : null,
  );
}

FileVersion _version(
  String id,
  String nodeId, {
  required int size,
  int totalBlocks = 1,
  String dedupHash = '',
  int physical = 1000,
  int? counter,
  String device = 'lakh-test',
}) =>
    FileVersion(
      id: id,
      nodeId: nodeId,
      size: size,
      blockSize: 16,
      partBlockCount: 1,
      totalBlocks: totalBlocks,
      wrappedFileKey: Uint8List(56),
      dedupHash: dedupHash,
      createdClock: _clock(physical, counter: counter, device: device),
    );

JobRow _job(
  String id, {
  JobState state = JobState.queued,
  String payload = '{}',
  int createdAt = 100,
  int? updatedAt,
  int? priority,
  int? staging,
}) =>
    JobRow(
      id: id,
      kind: 'upload',
      state: state.index,
      payload: payload,
      attempts: 0,
      nextRunAt: 0,
      createdAt: createdAt,
      updatedAt: updatedAt ?? createdAt,
      priority: priority,
      staging: staging,
    );

String _testKeyHex() =>
    databaseKeyFor(Uint8List.fromList(List<int>.generate(32, (i) => i + 7)));

({double medianMs, double p95Ms}) _stats(List<double> samples) {
  final sorted = [...samples]..sort();
  final mid = sorted.length ~/ 2;
  final median =
      sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0;
  final p95Idx = ((sorted.length - 1) * 0.95).ceil();
  return (medianMs: median, p95Ms: sorted[p95Idx]);
}

Future<({double medianMs, double p95Ms})> _measure(
  Future<void> Function() action, {
  int warmup = 5,
  int runs = 30,
}) async {
  for (var i = 0; i < warmup; i++) {
    await action();
  }
  final samples = <double>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    await action();
    sw.stop();
    samples.add(sw.elapsedMicroseconds / 1000.0);
  }
  return _stats(samples);
}

void main() {
  ensureHostSqlCipherForTests();

  test('schema v6 SQLCipher file migrates to v7 and backfills columns/indexes',
      () async {
    final dir = await Directory.systemTemp.createTemp('orbit-v6-v7-mig-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/orbit.sqlite');
    final keyHex = _testKeyHex();

    final created = OrbitDatabase.at(file, databaseKeyHex: keyHex);
    await created.saveNodes([
      _node('folder-1', 'Photos.png', NodeKind.folder, physical: 10),
      _node('img-1', 'a.png', NodeKind.fileNode, physical: 11),
      _node('img-2', 'b.JPG', NodeKind.fileNode, physical: 12),
      _node('vid-1', 'clip.mp4', NodeKind.fileNode, physical: 13),
      _node('aud-1', 'song.mp3', NodeKind.fileNode, physical: 14),
      _node('doc-1', 'note.pdf', NodeKind.fileNode, physical: 15),
      _node('oth-1', 'blob.bin', NodeKind.fileNode, physical: 16),
      _node('oth-2', 'README', NodeKind.fileNode, physical: 17),
    ]);
    await created.batchSaveJobs([
      _job('j-prio', payload: '{"priority":7}', createdAt: 1),
      _job('j-stage', payload: '{"priority":3,"staging":true}', createdAt: 2),
      _job('j-bad', payload: '{not-json', createdAt: 3),
      _job('j-plain', payload: '{}', createdAt: 4),
    ]);
    await created.close();

    // Roll back the encrypted file to exact v6 shape.
    final raw = sqlite3.open(file.path);
    raw.execute('PRAGMA key = "x\'$keyHex\'"');
    for (final index in const [
      'nodes_live_kind_cat_updated',
      'nodes_live_kind_updated',
      'nodes_deleted_physical',
      'jobs_claim_order',
      'file_versions_dedup_hash',
      'parts_remote_file_id',
      'bundle_entries_bundle_id',
    ]) {
      raw.execute('DROP INDEX IF EXISTS $index');
    }
    raw.execute('ALTER TABLE nodes DROP COLUMN category');
    raw.execute('ALTER TABLE jobs DROP COLUMN priority');
    raw.execute('ALTER TABLE jobs DROP COLUMN staging');
    raw.execute('PRAGMA user_version = 6');
    raw.dispose();

    final migrated = OrbitDatabase.at(file, databaseKeyHex: keyHex);
    expect(migrated.schemaVersion, 7);

    final nodesById = {
      for (final node in await migrated.nodesByIds([
        'folder-1',
        'img-1',
        'img-2',
        'vid-1',
        'aud-1',
        'doc-1',
        'oth-1',
        'oth-2',
      ]))
        node.id: node,
    };
    expect(nodesById.keys, hasLength(8));

    final catCheck = {
      for (final entry in await migrated.categoryFilesPage(null, limit: 20))
        entry.row.id: entry.row.category,
    };
    expect(catCheck['img-1'], FileCategory.images.index);
    expect(catCheck['img-2'], FileCategory.images.index);
    expect(catCheck['vid-1'], FileCategory.videos.index);
    expect(catCheck['aud-1'], FileCategory.audio.index);
    expect(catCheck['doc-1'], FileCategory.documents.index);
    expect(catCheck['oth-1'], FileCategory.other.index);
    expect(catCheck['oth-2'], FileCategory.other.index);
    final folderRow = await migrated.nodeById('folder-1');
    expect(folderRow!.category, -1);

    final jPrio = await migrated.jobById('j-prio');
    expect(jPrio!.priority, 7);
    expect(jPrio.staging, 0);
    final jStage = await migrated.jobById('j-stage');
    expect(jStage!.priority, 3);
    expect(jStage.staging, 1);
    final jBad = await migrated.jobById('j-bad');
    expect(jBad!.priority, 0);
    expect(jBad.staging, 0);
    final jPlain = await migrated.jobById('j-plain');
    expect(jPlain!.priority, 0);
    expect(jPlain.staging, 0);
    await migrated.close();

    final check = sqlite3.open(file.path);
    check.execute('PRAGMA key = "x\'$keyHex\'"');
    final version =
        check.select('PRAGMA user_version').single.values.first as int;
    final indexes = {
      for (final row in check.select(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      ))
        row['name'] as String,
    };
    check.dispose();

    expect(version, 7);
    expect(
      indexes,
      containsAll([
        'nodes_live_kind_cat_updated',
        'nodes_live_kind_updated',
        'nodes_deleted_physical',
        'jobs_claim_order',
        'file_versions_dedup_hash',
        'parts_remote_file_id',
        'bundle_entries_bundle_id',
      ]),
    );
  }, skip: hostSqlCipherSkipReason);

  test(
      'categoryFilesPage supports forward, reverse, jump, tie-breaks, '
      'exclusions, and watchCategoryFilesFirstPage', () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);

    await db.saveNodes([
      _node('trash', 'Trash', NodeKind.folder, physical: 1, deleted: true),
      _node('hidden-in-trash', 'h.png', NodeKind.fileNode,
          parentId: 'trash', physical: 9000),
      _node('direct-trash', 'd.png', NodeKind.fileNode,
          physical: 8000, deleted: true),
      _node('excluded', 'ex.png', NodeKind.fileNode, physical: 7000),
      _node('n-a', 'a.png', NodeKind.fileNode,
          physical: 5000, counter: 3, device: 'dev\u001f"1'),
      _node('n-b', 'b.png', NodeKind.fileNode,
          physical: 5000, counter: 3, device: 'dev\u001f"1'),
      _node('n-c', 'c.png', NodeKind.fileNode,
          physical: 5000, counter: 2, device: 'z'),
      _node('n-d', 'd.png', NodeKind.fileNode,
          physical: 5000, counter: 2, device: 'a'),
      _node('n-e', 'e.png', NodeKind.fileNode, physical: 4000),
      _node('n-f', 'f.png', NodeKind.fileNode, physical: 3000),
      _node('vid', 'v.mp4', NodeKind.fileNode, physical: 5500),
    ]);

    const expectedOrder = ['n-a', 'n-b', 'n-c', 'n-d', 'n-e', 'n-f'];
    final p1 = await db.categoryFilesPage(
      FileFilter.images,
      limit: 2,
      excludeIds: const {'excluded'},
    );
    expect(p1.map((e) => e.row.id), ['n-a', 'n-b']);

    final p2 = await db.categoryFilesPage(
      FileFilter.images,
      limit: 2,
      afterCursor: categoryPageCursorOf(p1.last.row),
      excludeIds: const {'excluded'},
    );
    expect(p2.map((e) => e.row.id), ['n-c', 'n-d']);

    final p3 = await db.categoryFilesPage(
      FileFilter.images,
      limit: 2,
      afterCursor: categoryPageCursorOf(p2.last.row),
      excludeIds: const {'excluded'},
    );
    expect(p3.map((e) => e.row.id), ['n-e', 'n-f']);

    final p4 = await db.categoryFilesPage(
      FileFilter.images,
      limit: 2,
      afterCursor: categoryPageCursorOf(p3.last.row),
      excludeIds: const {'excluded'},
    );
    expect(p4, isEmpty);

    // Reverse from n-e returns [n-c, n-d] in newest-first order.
    final prev = await db.categoryFilesPage(
      FileFilter.images,
      limit: 2,
      beforeCursor: categoryPageCursorOf(p3.first.row),
      excludeIds: const {'excluded'},
    );
    expect(prev.map((e) => e.row.id), ['n-c', 'n-d']);

    // Reverse all the way to the front.
    final prevHead = await db.categoryFilesPage(
      FileFilter.images,
      limit: 10,
      beforeCursor: categoryPageCursorOf(p2.first.row),
      excludeIds: const {'excluded'},
    );
    expect(prevHead.map((e) => e.row.id), ['n-a', 'n-b']);

    // Jump by timestamp.
    final jumped = await db.categoryFilesPage(
      FileFilter.images,
      limit: 3,
      atOrBeforePhysicalMillis: 4500,
    );
    expect(jumped.map((e) => e.row.id), ['n-e', 'n-f']);

    // Validation checks.
    await expectLater(
      () => db.categoryFilesPage(
        FileFilter.images,
        limit: 2,
        afterCursor: categoryPageCursorOf(p1.last.row),
        beforeCursor: categoryPageCursorOf(p2.first.row),
      ),
      throwsArgumentError,
    );
    await expectLater(
      () => db.categoryFilesPage(
        FileFilter.images,
        limit: 2,
        afterCursor: 'not-valid-json',
      ),
      throwsArgumentError,
    );
    await expectLater(
      () => db.categoryFilesPage(FileFilter.images, limit: 0),
      throwsArgumentError,
    );

    // First-page watcher emits live updates.
    final first =
        await db.watchCategoryFilesFirstPage(FileFilter.images, limit: 3).first;
    expect(first.map((e) => e.row.id), ['excluded', 'n-a', 'n-b']);
    expect(
      [...p1, ...p2, ...p3].map((e) => e.row.id),
      expectedOrder,
    );
  });

  test('categoryFilesPage scans past >1000 hidden descendants', () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);
    await db.saveNodes([
      _node('trash', 'Trash', NodeKind.folder, physical: 1, deleted: true),
      _node('visible', 'keep.png', NodeKind.fileNode, physical: 1000),
      for (var i = 0; i < 1200; i++)
        _node(
          't-$i',
          't-$i.png',
          NodeKind.fileNode,
          parentId: 'trash',
          physical: 2000 + i,
        ),
    ]);
    final page = await db.categoryFilesPage(FileFilter.images, limit: 10);
    expect(page.map((e) => e.row.id), ['visible']);
  });

  test('categoryMonthBuckets groups by timezone and avoids double-subtracting',
      () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);

    final jan2026 = DateTime.utc(2026, 1, 15, 12).millisecondsSinceEpoch;
    final dec2025Boundary =
        DateTime.utc(2025, 12, 31, 23, 30).millisecondsSinceEpoch;
    final nov2025 = DateTime.utc(2025, 11, 10, 10).millisecondsSinceEpoch;
    final oct2025 = DateTime.utc(2025, 10, 5, 10).millisecondsSinceEpoch;

    await db.saveNodes([
      _node('trash', 'Trash', NodeKind.folder, physical: 1, deleted: true),
      _node('img-jan-1', 'j1.png', NodeKind.fileNode, physical: jan2026),
      _node('img-jan-hidden', 'jh.png', NodeKind.fileNode,
          physical: jan2026 + 10),
      _node('img-jan-both', 'jb.png', NodeKind.fileNode,
          parentId: 'trash', physical: jan2026 + 20),
      _node('img-boundary', 'b.png', NodeKind.fileNode,
          physical: dec2025Boundary),
      _node('img-nov-trashed-desc', 'nt.png', NodeKind.fileNode,
          parentId: 'trash', physical: nov2025),
      _node('img-oct-1', 'o1.png', NodeKind.fileNode, physical: oct2025),
      _node('vid-jan', 'v.mp4', NodeKind.fileNode, physical: jan2026),
    ]);
    await db.setHidden('img-jan-hidden', true);
    await db.setHidden('img-jan-both', true);

    final utc =
        await db.categoryMonthBuckets(FileFilter.images, tzOffsetMillis: 0);
    expect(
      utc.map((b) => '${b.year}-${b.month}:${b.count}@${b.cumulativeOffset}'),
      ['2026-1:1@0', '2025-12:1@1', '2025-10:1@2'],
    );
    expect(utc.first.maxUpdatedPhysical, jan2026 + 20);

    // +1 hour pushes dec2025Boundary into 2026-1.
    final plusOne = await db.categoryMonthBuckets(
      FileFilter.images,
      tzOffsetMillis: 3600 * 1000,
    );
    expect(
      plusOne
          .map((b) => '${b.year}-${b.month}:${b.count}@${b.cumulativeOffset}'),
      ['2026-1:2@0', '2025-10:1@2'],
    );

    expect(
      await db.categoryMonthBuckets(FileFilter.audio, tzOffsetMillis: 0),
      isEmpty,
    );
  });

  test('bounded job queue APIs handle 10,000 jobs accurately', () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);

    expect(await db.maxJobPriority(), 0);
    expect(await db.hasOtherQueuedUploadJobs('missing'), isFalse);

    final jobs = <JobRow>[];
    for (var i = 0; i < 10000; i++) {
      final state = i < 4000
          ? JobState.queued
          : i < 8000
              ? JobState.complete
              : i < 9000
                  ? JobState.paused
                  : JobState.cancelled;
      final isStaging = i % 10 == 0;
      final prio = i == 3999
          ? 50
          : i == 3998
              ? 50
              : (i % 7);
      jobs.add(
        _job(
          'j-${i.toString().padLeft(5, '0')}',
          state: state,
          payload: i == 500
              ? '{broken'
              : jsonEncode({
                  'priority': prio,
                  if (isStaging) 'staging': true,
                }),
          createdAt: 10000 + i,
          updatedAt: 20000 + i,
        ),
      );
    }
    await db.batchSaveJobs(jobs);

    expect(await db.maxJobPriority(), 50);
    final claimed = await db.claimableQueuedJobs(limit: 20);
    expect(claimed, hasLength(20));
    expect(claimed[0].id, 'j-03998');
    expect(claimed[1].id, 'j-03999');
    expect(claimed.every((j) => j.staging == 0), isTrue);

    // Small excludeIds (<= 400).
    final claimedSmallEx = await db.claimableQueuedJobs(
      limit: 2,
      excludeIds: const {'j-03998'},
    );
    expect(claimedSmallEx.first.id, 'j-03999');

    // Large excludeIds (> 400).
    final largeEx = {
      'j-03998',
      'j-03999',
      for (var i = 0; i < 450; i++) 'j-${i.toString().padLeft(5, '0')}',
    };
    final claimedLargeEx = await db.claimableQueuedJobs(
      limit: 5,
      excludeIds: largeEx,
    );
    expect(claimedLargeEx, hasLength(5));
    expect(claimedLargeEx.any((j) => largeEx.contains(j.id)), isFalse);

    expect(await db.hasOtherQueuedUploadJobs('j-03998'), isTrue);

    final incomplete = await db.incompleteJobsNow();
    expect(incomplete, hasLength(5000));
    expect(
      incomplete.every((j) =>
          j.state != JobState.complete.index &&
          j.state != JobState.cancelled.index),
      isTrue,
    );

    final pruned = await db.pruneCompleteJobs(keep: 5);
    expect(pruned, 3995);
    final remainingComplete = (await db.jobsNow())
        .where((j) => j.state == JobState.complete.index)
        .toList();
    expect(
      remainingComplete.map((j) => j.id),
      ['j-07995', 'j-07996', 'j-07997', 'j-07998', 'j-07999'],
    );
    expect(await db.pruneCompleteJobs(keep: 0), 5);
    expect(
      (await db.jobsNow()).where((j) => j.state == JobState.complete.index),
      isEmpty,
    );
  });

  test('batchSaveNodesAndVersions upserts >500 items and replaces old parts',
      () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);

    final items =
        <({OrbitNode node, FileVersion version, List<PartRef> parts})>[];
    for (var i = 0; i < 520; i++) {
      final nodeId = 'bn-$i';
      final verId = 'bv-$i';
      items.add((
        node: _node(nodeId, 'f-$i.png', NodeKind.fileNode, physical: i),
        version: _version(verId, nodeId, size: 100 + i, physical: i),
        parts: [
          PartRef(
            versionId: verId,
            partNumber: 1,
            chatId: 'c',
            messageId: i,
            remoteFileId: 'rf-$i',
            remoteUniqueId: 'ru-$i',
            offset: 0,
            size: 100 + i,
            blockCount: 1,
          ),
        ],
      ));
    }
    await db.batchSaveNodesAndVersions(items);
    expect(await db.nodesByIds([for (var i = 0; i < 520; i++) 'bn-$i']),
        hasLength(520));
    final v0 = await db.versionWithParts('bv-0');
    expect(v0!.parts.single.remoteFileId, 'rf-0');

    // Replace part list for bv-0.
    await db.batchSaveNodesAndVersions([
      (
        node: items.first.node,
        version: items.first.version,
        parts: const [
          PartRef(
            versionId: 'bv-0',
            partNumber: 1,
            chatId: 'c',
            messageId: 999,
            remoteFileId: 'rf-0-new',
            remoteUniqueId: 'ru-0-new',
            offset: 0,
            size: 100,
            blockCount: 1,
          ),
        ],
      ),
    ]);
    expect((await db.versionWithParts('bv-0'))!.parts.single.remoteFileId,
        'rf-0-new');
  });

  test(
      'SQL storageSummary matches expected live, trash, folders, largest, dups',
      () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);

    // First verify empty / no-trash fast path.
    final empty = await db.storageSummary();
    expect(empty.liveBytes, 0);
    expect(empty.trashBytes, 0);
    expect(empty.topLevelFolders, isEmpty);
    expect(empty.largestFiles, isEmpty);
    expect(empty.duplicateGroups, isEmpty);

    await db.saveNodes([
      _node('photos', 'Photos', NodeKind.folder),
      _node('nested', '2026', NodeKind.folder, parentId: 'photos'),
      _node('empty-folder', 'Empty', NodeKind.folder),
      _node('gone', 'Gone', NodeKind.folder, deleted: true),
      _node('img-a', 'a.jpg', NodeKind.fileNode, parentId: 'nested'),
      _node('img-b', 'b.jpg', NodeKind.fileNode, parentId: 'photos'),
      _node('doc', 'doc.pdf', NodeKind.fileNode),
      _node('orphan', 'orphan.mp3', NodeKind.fileNode, parentId: 'missing-dir'),
      _node('trashed', 'old.bin', NodeKind.fileNode, deleted: true),
      _node('trashed-child', 'hidden.txt', NodeKind.fileNode, parentId: 'gone'),
      for (var i = 0; i < 22; i++)
        _node('big-$i', 'big-${i.toString().padLeft(2, '0')}.mp4',
            NodeKind.fileNode),
    ]);

    await db.saveVersion(
      _version('v-a-old', 'img-a',
          size: 10, dedupHash: 'same-node', physical: 1),
      const [],
    );
    await db.saveVersion(
      _version('v-a-new', 'img-a',
          size: 120, totalBlocks: 2, dedupHash: 'dup-live', physical: 2),
      const [],
    );
    await db.saveVersion(
      _version('v-b', 'img-b',
          size: 120, totalBlocks: 2, dedupHash: 'dup-live', physical: 2),
      const [],
    );
    await db.saveVersion(
      _version('v-doc', 'doc',
          size: 300, totalBlocks: 1, dedupHash: 'shared-trash', physical: 2),
      const [],
    );
    await db.saveVersion(
      _version('v-orphan', 'orphan', size: 50, totalBlocks: 1, physical: 2),
      const [],
    );
    await db.saveVersion(
      _version('v-trashed', 'trashed',
          size: 70, totalBlocks: 1, dedupHash: 'shared-trash', physical: 2),
      const [],
    );
    await db.saveVersion(
      _version('v-trashed-child', 'trashed-child',
          size: 30, totalBlocks: 1, physical: 2),
      const [],
    );
    for (var i = 0; i < 22; i++) {
      await db.saveVersion(
        _version('v-big-$i', 'big-$i', size: 1000 + i, totalBlocks: 1),
        const [],
      );
    }

    final bigSum =
        List<int>.generate(22, (i) => 1000 + i).reduce((a, b) => a + b);
    final summary = await db.storageSummary();
    expect(summary.liveBytes, 120 + 120 + 300 + 50 + bigSum);
    expect(summary.trashBytes, 70 + 30);
    expect(
      summary.liveCiphertextBytes,
      summary.liveBytes + (2 + 2 + 1 + 1 + 22) * cipherBlockOverhead,
    );
    expect(
      summary.trashCiphertextBytes,
      summary.trashBytes + 2 * cipherBlockOverhead,
    );
    expect(summary.imagesBytes, 240);
    expect(summary.documentsBytes, 300);
    expect(summary.audioBytes, 50);
    expect(summary.videosBytes, bigSum);
    expect(summary.otherBytes, 0);
    expect(summary.folderBytes, {'Photos': 240, 'Empty': 0});
    expect(summary.rootBytes, 300 + 50 + bigSum);
    expect(summary.largestFiles, hasLength(20));
    expect(summary.largestFiles.first.id, 'big-21');
    expect(summary.largestFiles.last.id, 'big-2');
    expect(summary.duplicateGroups, hasLength(1));
    expect(summary.duplicateGroups.single.dedupHash, 'dup-live');
    expect(summary.duplicateGroups.single.wastedBytes, 120);
  });

  test(
      'trashRootNodes, subtreeIds, versionsWithPartsForNodes, '
      'externallyReferencedRemoteFileIds, and nodesByIds work cleanly',
      () async {
    final db = OrbitDatabase.memory();
    addTearDown(db.close);

    await db.saveNodes([
      _node('root-trash', 'Zeta', NodeKind.folder, deleted: true),
      _node('nested-trash', 'Alpha', NodeKind.folder,
          parentId: 'root-trash', deleted: true),
      _node('deep-live', 'deep.txt', NodeKind.fileNode,
          parentId: 'nested-trash'),
      _node('other-trash', 'beta.txt', NodeKind.fileNode, deleted: true),
      _node('cycle-a', 'ca', NodeKind.folder, parentId: 'cycle-b'),
      _node('cycle-b', 'cb', NodeKind.folder, parentId: 'cycle-a'),
      _node('keep', 'keep.txt', NodeKind.fileNode),
    ]);

    final roots = await db.trashRootNodes();
    expect(roots.map((n) => n.id), ['other-trash', 'root-trash']);
    expect(
      (await db.trashRootNodes(parentId: 'root-trash')),
      isEmpty,
    );

    expect(
      await db.subtreeIds(const {'root-trash'}),
      {'root-trash', 'nested-trash', 'deep-live'},
    );
    expect(
      await db.subtreeIds(const {'cycle-a'}),
      {'cycle-a', 'cycle-b'},
    );

    await db.saveVersion(
      _version('v1', 'deep-live', size: 10),
      const [
        PartRef(
          versionId: 'v1',
          partNumber: 2,
          chatId: 'c',
          messageId: 2,
          remoteFileId: 'rf-shared',
          remoteUniqueId: 'u2',
          offset: 10,
          size: 10,
          blockCount: 1,
        ),
        PartRef(
          versionId: 'v1',
          partNumber: 1,
          chatId: 'c',
          messageId: 1,
          remoteFileId: 'rf-only',
          remoteUniqueId: 'u1',
          offset: 0,
          size: 10,
          blockCount: 1,
        ),
      ],
    );
    await db.saveVersion(
      _version('v2', 'keep', size: 10),
      const [
        PartRef(
          versionId: 'v2',
          partNumber: 1,
          chatId: 'c',
          messageId: 3,
          remoteFileId: 'rf-shared',
          remoteUniqueId: 'u3',
          offset: 0,
          size: 10,
          blockCount: 1,
        ),
      ],
    );

    final vp = await db.versionsWithPartsForNodes(const {'deep-live'});
    expect(vp, hasLength(1));
    expect(vp.single.parts.map((p) => p.partNumber), [1, 2]);

    expect(
      await db.externallyReferencedRemoteFileIds(
        const {'rf-only', 'rf-shared'},
        const {'v1'},
      ),
      {'rf-shared'},
    );
    // Large excludedVersionIds (> 400) fallback path.
    final manyExcluded = {
      'v1',
      for (var i = 0; i < 420; i++) 'other-v-$i',
    };
    expect(
      await db.externallyReferencedRemoteFileIds(
        const {'rf-only', 'rf-shared'},
        manyExcluded,
      ),
      {'rf-shared'},
    );
  });

  test('100,000-node SQLCipher benchmark stays fast with keyset indexes',
      () async {
    final dir = await Directory.systemTemp.createTemp('orbit-lakh-bench-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/bench.sqlite');
    final db = OrbitDatabase.at(file, databaseKeyHex: _testKeyHex());
    addTearDown(db.close);

    final seedSw = Stopwatch()..start();
    const totalNodes = 100000;
    const chunkSize = 5000;
    final startMs = DateTime.utc(2025, 1, 1).millisecondsSinceEpoch;
    const spanMs = 730 * 24 * 3600 * 1000; // ~24 months
    const stepMs = spanMs ~/ totalNodes;

    String extForMod(int mod) {
      if (mod < 45) return '.jpg';
      if (mod < 60) return '.mp4';
      if (mod < 80) return '.pdf';
      if (mod < 85) return '.mp3';
      return '.bin';
    }

    for (var start = 0; start < totalNodes; start += chunkSize) {
      final end =
          start + chunkSize < totalNodes ? start + chunkSize : totalNodes;
      await db.batch((b) {
        b.insertAll(db.nodes, [
          for (var i = start; i < end; i++)
            () {
              final isFolder = i % 10 == 9;
              final ext = isFolder ? '' : extForMod(i % 100);
              final kind = isFolder ? 0 : 1;
              final ts = startMs + i * stepMs;
              return NodesCompanion.insert(
                id: 'n-$i',
                parentId: const Value(null),
                name: isFolder ? 'folder-$i' : 'file-$i$ext',
                kind: kind,
                createdPhysical: ts,
                createdCounter: i,
                createdDevice: 'bench',
                updatedPhysical: ts,
                updatedCounter: i,
                updatedDevice: 'bench',
                ext: Value(ext),
                category: Value(categoryIndexForNode(ext, kind)),
              );
            }(),
        ]);
      });
    }

    final jobRows = <JobRow>[
      for (var i = 0; i < 10000; i++)
        _job(
          'j-$i',
          state: i < 5000 ? JobState.queued : JobState.complete,
          createdAt: 10000 + i,
          updatedAt: 20000 + i,
          priority: i % 5,
          staging: i % 20 == 0 ? 1 : 0,
        ),
    ];
    await db.batchSaveJobs(jobRows);
    seedSw.stop();
    // ignore: avoid_print
    print(
      'bench lakh_scale seed: ${totalNodes}n + 10000j in '
      '${seedSw.elapsedMilliseconds}ms',
    );

    // Check query plans confirm index usage with no temp B-tree sort.
    final catPlan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT n.* FROM nodes n '
          'WHERE n.kind = 1 AND n.category = 0 AND n.deleted_physical IS NULL '
          'ORDER BY n.updated_physical DESC, n.updated_counter DESC, '
          'n.updated_device DESC, n.id ASC LIMIT 200',
        )
        .get();
    final catPlanText =
        catPlan.map((r) => r.read<String>('detail')).join(' | ');
    expect(catPlanText, contains('nodes_live_kind_cat_updated'));
    expect(catPlanText, isNot(contains('USE TEMP B-TREE FOR ORDER BY')));

    final jobPlan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT * FROM jobs '
          'WHERE state = 0 AND staging = 0 '
          'ORDER BY priority DESC, created_at ASC, id ASC LIMIT 20',
        )
        .get();
    final jobPlanText =
        jobPlan.map((r) => r.read<String>('detail')).join(' | ');
    expect(jobPlanText, contains('jobs_claim_order'));
    expect(jobPlanText, isNot(contains('USE TEMP B-TREE FOR ORDER BY')));

    final midMonthMs = DateTime.utc(2026, 1, 15).millisecondsSinceEpoch;
    final deepRow = await db.nodeById('n-50000');
    final deepCursor = categoryPageCursorOf(deepRow!);

    final firstPage = await _measure(
      () async {
        final rows = await db.categoryFilesPage(FileFilter.images, limit: 200);
        expect(rows, hasLength(200));
      },
    );
    final deepPage = await _measure(
      () async {
        final rows = await db.categoryFilesPage(
          FileFilter.images,
          limit: 200,
          afterCursor: deepCursor,
        );
        expect(rows, hasLength(200));
      },
    );
    final jumpPage = await _measure(
      () async {
        final rows = await db.categoryFilesPage(
          FileFilter.images,
          limit: 200,
          atOrBeforePhysicalMillis: midMonthMs,
        );
        expect(rows, hasLength(200));
      },
    );
    final buckets = await _measure(
      () async {
        final rows =
            await db.categoryMonthBuckets(FileFilter.images, tzOffsetMillis: 0);
        expect(rows.length, greaterThanOrEqualTo(23));
      },
    );
    final claim = await _measure(
      () async {
        final rows = await db.claimableQueuedJobs(limit: 20);
        expect(rows, hasLength(20));
      },
    );

    // ignore: avoid_print
    print(
      'bench lakh_scale first_page: median=${firstPage.medianMs.toStringAsFixed(2)}ms '
      'p95=${firstPage.p95Ms.toStringAsFixed(2)}ms',
    );
    // ignore: avoid_print
    print(
      'bench lakh_scale deep_cursor: median=${deepPage.medianMs.toStringAsFixed(2)}ms '
      'p95=${deepPage.p95Ms.toStringAsFixed(2)}ms',
    );
    // ignore: avoid_print
    print(
      'bench lakh_scale jump_month: median=${jumpPage.medianMs.toStringAsFixed(2)}ms '
      'p95=${jumpPage.p95Ms.toStringAsFixed(2)}ms',
    );
    // ignore: avoid_print
    print(
      'bench lakh_scale month_buckets: median=${buckets.medianMs.toStringAsFixed(2)}ms '
      'p95=${buckets.p95Ms.toStringAsFixed(2)}ms',
    );
    // ignore: avoid_print
    print(
      'bench lakh_scale claim_jobs: median=${claim.medianMs.toStringAsFixed(2)}ms '
      'p95=${claim.p95Ms.toStringAsFixed(2)}ms',
    );

    expect(deepPage.p95Ms, lessThan(15.0));
    expect(jumpPage.p95Ms, lessThan(15.0));
    expect(claim.p95Ms, lessThan(10.0));
  }, skip: hostSqlCipherSkipReason);
}
