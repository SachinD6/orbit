import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orbit/bench/drift_seed.dart';
import 'package:orbit/db/database.dart';

// Phone gate for the 1M node targets in docs/BENCHMARKS.md. Run on a device
// or emulator with:
//   flutter test integration_test/phone_benchmark_test.dart -d <device-id>
// Smoke run with fewer nodes:
//   flutter test integration_test/phone_benchmark_test.dart -d <device-id> \
//     --dart-define=ORBIT_BENCH_NODES=100000
// Label emulator runs with --dart-define=ORBIT_BENCH_SURFACE=emulator_...;
// never report emulator numbers as phone numbers.
const int _nodeCount = int.fromEnvironment(
  'ORBIT_BENCH_NODES',
  defaultValue: 1000000,
);
const String _surface = String.fromEnvironment(
  'ORBIT_BENCH_SURFACE',
  defaultValue: 'android_device',
);
const int _fullGateNodes = 1000000;
const int _queries = 50;
const double _folderTargetMs = 50;
const double _wideFolderTargetMs = 50;
const double _searchTargetMs = 100;

double _p95Ms(List<int> micros) {
  final sorted = <int>[...micros]..sort();
  final index = ((sorted.length - 1) * 95 / 100).round();
  return sorted[index] / 1000;
}

Future<(List<int>, int)> _measure(
  String label,
  Future<int> Function(int) query,
) async {
  await query(0);
  final micros = <int>[];
  var hits = 0;
  for (var i = 0; i < _queries; i++) {
    final stopwatch = Stopwatch()..start();
    hits += await query(i);
    stopwatch.stop();
    micros.add(stopwatch.elapsedMicroseconds);
  }
  if (hits <= 0) {
    throw StateError('$label returned no rows in $_queries runs');
  }
  return (micros, hits);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'phone benchmark gate at $_nodeCount nodes',
    (tester) async {
      if (_nodeCount < 4) {
        fail('ORBIT_BENCH_NODES must be at least 4, got $_nodeCount');
      }
      final directory = await Directory.systemTemp.createTemp(
        'orbit-phone-bench-',
      );
      final file = File('${directory.path}/orbit_phone_bench.sqlite');
      final keyHex = databaseKeyFor(List<int>.generate(32, (i) => 200 - i));
      OrbitDatabase? openDb;
      try {
        final db = OrbitDatabase.at(file, databaseKeyHex: keyHex);
        openDb = db;
        final seed = await seedDriftDatabase(
          db,
          nodeCount: _nodeCount,
          fanOut: 32,
          seed: 42,
        );
        expect(
          seed.inserted,
          _nodeCount,
          reason: 'seeder inserted ${seed.inserted} of $_nodeCount nodes',
        );

        final folderTiming = await _measure(
          'root folder paged open',
          (_) async => (await db.childrenPageWithMeta(
            benchRootId,
            limit: 100,
            afterKindNameId: null,
          ))
              .length,
        );
        final wideTiming = await _measure(
          'wide folder first page',
          (_) async => (await db.childrenPageWithMeta(
            seed.wideFolderId,
            limit: 100,
            afterKindNameId: null,
          ))
              .length,
        );
        final searchTiming = await _measure(
          'selective search',
          (i) async {
            final name = seed.sampleNames[i % seed.sampleNames.length];
            final prefix = name.substring(0, name.length - 1);
            return (await db.searchByName(prefix, limit: 200)).length;
          },
        );
        final recentTiming = await _measure(
          'recent first emission',
          (_) async => (await db.watchRecentFiles().first).length,
        );

        final folderP95 = _p95Ms(folderTiming.$1);
        final wideP95 = _p95Ms(wideTiming.$1);
        final searchP95 = _p95Ms(searchTiming.$1);
        final recentP95 = _p95Ms(recentTiming.$1);
        final fullGate = seed.inserted == _fullGateNodes;
        final targetsMet = folderP95 < _folderTargetMs &&
            wideP95 < _wideFolderTargetMs &&
            searchP95 < _searchTargetMs;

        stdout.writeln(
          'bench phone_gate surface=$_surface nodes=${seed.inserted}'
          ' folder_open_p95_ms=${folderP95.toStringAsFixed(3)}'
          ' wide_folder_p95_ms=${wideP95.toStringAsFixed(3)}'
          ' search_p95_ms=${searchP95.toStringAsFixed(3)}'
          ' recent_first_ms=${recentP95.toStringAsFixed(3)}'
          ' targets=50/50/100'
          ' wide_children=${seed.wideChildren}'
          ' full_gate=$fullGate'
          ' phone_targets_met=$targetsMet'
          ' recent_informational=true'
          ' warmup=1'
          ' queries=$_queries'
          ' hits=${folderTiming.$2}/${wideTiming.$2}/${searchTiming.$2}'
          ' recent_hits=${recentTiming.$2}'
          ' seed_ms=${seed.elapsedMs.toStringAsFixed(1)}',
        );

        expect(
          folderP95,
          lessThan(_folderTargetMs),
          reason:
              'root folder paged open p95 ${folderP95.toStringAsFixed(3)} ms'
              ' must be under $_folderTargetMs ms on $_surface '
              'at ${seed.inserted} nodes',
        );
        expect(
          wideP95,
          lessThan(_wideFolderTargetMs),
          reason: 'wide folder first page p95 ${wideP95.toStringAsFixed(3)} ms'
              ' must be under $_wideFolderTargetMs ms on $_surface '
              'at ${seed.inserted} nodes',
        );
        expect(
          searchP95,
          lessThan(_searchTargetMs),
          reason: 'selective search p95 ${searchP95.toStringAsFixed(3)} ms'
              ' must be under $_searchTargetMs ms on $_surface '
              'at ${seed.inserted} nodes',
        );
      } finally {
        try {
          await openDb?.close();
        } finally {
          if (directory.existsSync()) {
            directory.deleteSync(recursive: true);
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
