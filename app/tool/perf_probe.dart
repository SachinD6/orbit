import 'dart:io';
import 'dart:typed_data';

import 'package:orbit/bench/drift_seed.dart';
import 'package:orbit/db/database.dart';

/// Focused desktop index probe for the Library and search paths.
///
/// Seeds a fresh file-backed SQLCipher database with the deterministic
/// 200,000 node tree, then reports median and p95 latency with hit counts.
/// Run from `app/`: `dart run tool/perf_probe.dart`.
Future<double> _timed(
  String label,
  Future<int> Function() run,
  int runs,
) async {
  await run();
  final micros = <int>[];
  var total = 0;
  for (var i = 0; i < runs; i++) {
    final watch = Stopwatch()..start();
    total += await run();
    watch.stop();
    micros.add(watch.elapsedMicroseconds);
  }
  micros.sort();
  final median = micros[micros.length ~/ 2] / 1000;
  final p95Index = ((micros.length - 1) * 0.95).floor();
  final p95 = micros[p95Index] / 1000;
  stdout.writeln(
    'bench perf_probe surface=desktop_v1 metric=$label '
    'median_ms=${median.toStringAsFixed(3)} '
    'p95_ms=${p95.toStringAsFixed(3)} runs=$runs total_hits=$total',
  );
  return median;
}

Future<void> main() async {
  if (!ensureBenchSqlCipher()) {
    stderr.writeln('Host SQLCipher is not available; probe skipped.');
    return;
  }
  final directory = Directory.systemTemp.createTempSync('orbit-perf-probe-');
  final database = OrbitDatabase.at(
    File('${directory.path}/bench.sqlite'),
    databaseKeyHex: databaseKeyFor(
      Uint8List.fromList(List<int>.generate(32, (i) => 200 - i)),
    ),
  );
  try {
    final seed = await seedDriftDatabase(
      database,
      nodeCount: 200000,
      fanOut: 32,
      seed: 42,
    );
    stdout.writeln(
      'bench perf_probe surface=desktop_v1 nodes=${seed.inserted} '
      'wide_children=${seed.wideChildren} '
      'seed_ms=${seed.elapsedMs.toStringAsFixed(1)}',
    );
    await _timed('librarySummary', () async {
      final summary = await database.librarySummary();
      return summary.files + summary.folders + summary.images;
    }, 10);
    await _timed(
      'recent_first_emission',
      () async => (await database.watchRecentFiles().first).length,
      10,
    );
    final sample = seed.sampleNames.first;
    final selectivePrefix = sample.substring(0, sample.length - 1);
    await _timed(
      'search_selective',
      () async => (await database.searchByName(selectivePrefix)).length,
      20,
    );
    await _timed(
      'search_broad_unbounded',
      () async => (await database.searchByName('br')).length,
      5,
    );
    await _timed(
      'search_broad_limit200',
      () async => (await database.searchByName('br', limit: 200)).length,
      10,
    );
    final firstPage = await database.childrenPage(
      seed.wideFolderId,
      limit: 100,
      afterKindNameId: null,
    );
    await _timed(
      'childrenPage_first100_wide',
      () async => (await database.childrenPageWithMeta(
        seed.wideFolderId,
        limit: 100,
        afterKindNameId: null,
      ))
          .length,
      20,
    );
    final cursor = childrenPageCursorOf(firstPage.last);
    await _timed(
      'childrenPage_deep100_wide',
      () async => (await database.childrenPageWithMeta(
        seed.wideFolderId,
        limit: 100,
        afterKindNameId: cursor,
      ))
          .length,
      20,
    );
  } finally {
    await database.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}
