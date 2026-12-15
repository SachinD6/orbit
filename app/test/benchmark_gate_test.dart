import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/bench/drift_seed.dart';
import 'package:orbit/db/database.dart';

import 'sqlcipher_host.dart';

// CI gate ceilings for the 200k seeded database, desktop_v1 only. Phone
// targets at 1M nodes are 50 ms folder open and 100 ms search p95 (see
// docs/BENCHMARKS.md). Folder open here is the root folder (33 children).
// The wide deep folder returns every child row, so its cost is dominated
// by row mapping and sorting; its ceiling sits well above the measured
// desktop baselines in BENCHMARKS.md (222 ms p95 on this memory database,
// 393 ms p95 on the file database at 200k). All ceilings exist to catch
// order-of-magnitude regressions, such as a lost index, on shared
// runners. They are not phone targets.
//
// Enable with ORBIT_BENCH=1, for example:
//   ORBIT_BENCH=1 flutter test test/benchmark_gate_test.dart
// Without the variable the 200k test skips so the normal suite stays fast.
const double _folderOpenCeilingMs = 250;
const double _wideFolderCeilingMs = 1000;
const double _searchCeilingMs = 500;
const int _gateNodes = 200000;
const int _gateFanOut = 32;
const int _queryCount = 50;

double _p95Ms(List<int> micros) {
  final sorted = <int>[...micros]..sort();
  final index = ((sorted.length - 1) * 95 / 100).round();
  return sorted[index] / 1000;
}

Future<List<int>> _measure(
  Future<int> Function(int) query,
  int count,
) async {
  await query(0);
  final micros = <int>[];
  var hits = 0;
  for (var i = 0; i < count; i++) {
    final stopwatch = Stopwatch()..start();
    hits += await query(i);
    stopwatch.stop();
    micros.add(stopwatch.elapsedMicroseconds);
  }
  if (hits <= 0) {
    throw StateError('benchmark query returned no rows in $count runs');
  }
  return micros;
}

void main() {
  ensureHostSqlCipherForTests();
  final benchEnabled = Platform.environment['ORBIT_BENCH'] == '1';

  test('seeder writes a deterministic wide deep folder', () async {
    final List<String> firstSamples;
    final firstDb = OrbitDatabase.memory();
    try {
      final first = await seedDriftDatabase(
        firstDb,
        nodeCount: 2000,
        fanOut: 8,
        seed: 7,
      );
      firstSamples = first.sampleNames;
      expect(first.inserted, 2000);
      expect(first.wideChildren, greaterThan(0));
      expect(
        (await firstDb.childrenOf(first.wideFolderId)).length,
        first.wideChildren,
      );
      final sample = first.sampleNames.first;
      final prefix = sample.substring(0, sample.length - 1);
      expect(await firstDb.searchByName(prefix), isNotEmpty);
    } finally {
      await firstDb.close();
    }
    final secondDb = OrbitDatabase.memory();
    try {
      final second = await seedDriftDatabase(
        secondDb,
        nodeCount: 2000,
        fanOut: 8,
        seed: 7,
      );
      expect(second.sampleNames, firstSamples);
    } finally {
      await secondDb.close();
    }
  });

  test(
    '200k drift folder open and search stay under CI ceilings',
    () async {
      final db = OrbitDatabase.memory();
      try {
        final seed = await seedDriftDatabase(
          db,
          nodeCount: _gateNodes,
          fanOut: _gateFanOut,
          seed: 42,
        );
        expect(seed.inserted, _gateNodes);

        final folderMicros = await _measure(
          (_) async => (await db.childrenOf(benchRootId)).length,
          _queryCount,
        );
        final wideMicros = await _measure(
          (_) async => (await db.childrenOf(seed.wideFolderId)).length,
          _queryCount,
        );
        final searchMicros = await _measure((i) async {
          final name = seed.sampleNames[i % seed.sampleNames.length];
          final prefix = name.substring(0, name.length - 1);
          return (await db.searchByName(prefix)).length;
        }, _queryCount);

        final folderP95 = _p95Ms(folderMicros);
        final wideP95 = _p95Ms(wideMicros);
        final searchP95 = _p95Ms(searchMicros);
        stdout.writeln(
          'benchmark_gate surface=desktop_v1 nodes=${seed.inserted}'
          ' wide_children=${seed.wideChildren}'
          ' folder_open_p95_ms=$folderP95'
          ' wide_folder_p95_ms=$wideP95'
          ' search_p95_ms=$searchP95'
          ' folder_ceiling_ms=$_folderOpenCeilingMs'
          ' wide_ceiling_ms=$_wideFolderCeilingMs'
          ' search_ceiling_ms=$_searchCeilingMs',
        );
        expect(folderP95, lessThan(_folderOpenCeilingMs));
        expect(wideP95, lessThan(_wideFolderCeilingMs));
        expect(searchP95, lessThan(_searchCeilingMs));
      } finally {
        await db.close();
      }
    },
    skip: benchEnabled
        ? null
        : 'set ORBIT_BENCH=1 to run the 200k benchmark gate; '
              'see docs/BENCHMARKS.md',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
