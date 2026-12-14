import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:orbit/bench/synthetic_index.dart';
import 'package:orbit/core_crypto/block_cipher.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_crypto/sodium_crypto.dart';
import 'package:orbit/core_index/index.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/streaming_server/block_source.dart';
import 'package:orbit/streaming_server/stream_server.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';

const String _surface = 'desktop';
const int _rangeBlockBytes = 256 * 1024;
const List<int> _blockSizes = <int>[
  256 * 1024,
  1024 * 1024,
  4 * 1024 * 1024,
];
const List<int> _compareBlockSizes = <int>[
  1024 * 1024,
  2 * 1024 * 1024,
  4 * 1024 * 1024,
];

final Uint8List _fileKey =
    Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
final Uint8List _masterKey =
    Uint8List.fromList(List<int>.generate(32, (i) => 200 - i));

Future<void> main(List<String> args) async {
  final quick = args.contains('--quick') ||
      Platform.environment['ORBIT_BENCH_QUICK'] == '1';
  stdout.writeln(
    '# orbit benchmark surface=$_surface mode=${quick ? 'quick' : 'default'}',
  );
  _benchCrypto(quick ? 4 << 20 : 64 << 20);
  _benchBackends(quick ? 4 << 20 : 64 << 20);
  _benchIndex(quick ? 20000 : 200000, quick ? 20 : 200);
  await _benchRangeServer(quick ? 10 : 50);
}

void _benchCrypto(int dataBytes) {
  final plain = _seededBytes(dataBytes, 7);
  _warmUpCrypto();
  for (final blockSize in _blockSizes) {
    final blocks = chunkPlaintext(plain, blockSize);
    final total = blocks.length;
    final stopwatch = Stopwatch()..start();
    final cipher = <Uint8List>[
      for (var i = 0; i < total; i++)
        encryptBlock(_fileKey, i, total, blocks[i]),
    ];
    stopwatch.stop();
    _metric('crypto_encrypt', <String, Object>{
      'block_bytes': blockSize,
      'data_bytes': dataBytes,
      'blocks': total,
      'ms': stopwatch.elapsedMicroseconds / 1000,
      'mbps': _mbps(dataBytes, stopwatch.elapsedMicroseconds),
    });
    stopwatch.reset();
    stopwatch.start();
    var decryptedBytes = 0;
    for (var i = 0; i < total; i++) {
      decryptedBytes += decryptBlock(_fileKey, i, total, cipher[i]).length;
    }
    stopwatch.stop();
    if (decryptedBytes != dataBytes) {
      throw StateError('decrypt returned $decryptedBytes of $dataBytes');
    }
    _metric('crypto_decrypt', <String, Object>{
      'block_bytes': blockSize,
      'data_bytes': dataBytes,
      'output_bytes': decryptedBytes,
      'blocks': total,
      'ms': stopwatch.elapsedMicroseconds / 1000,
      'mbps': _mbps(dataBytes, stopwatch.elapsedMicroseconds),
    });
  }
}

void _warmUpCrypto() {
  final block = Uint8List(1024);
  final cipher = encryptBlock(_fileKey, 0, 1, block);
  decryptBlock(_fileKey, 0, 1, cipher);
}

void _benchBackends(int dataBytes) {
  final plain = _seededBytes(dataBytes, 7);
  final backends = <BlockCipher>[const DartBlockCipher(), SodiumCrypto()];
  for (final cipher in backends) {
    _warmUpCipher(cipher);
    for (final blockSize in _compareBlockSizes) {
      final blocks = chunkPlaintext(plain, blockSize);
      final total = blocks.length;
      final stopwatch = Stopwatch()..start();
      final sealed = <Uint8List>[
        for (var i = 0; i < total; i++)
          encryptBlock(_fileKey, i, total, blocks[i], cipher: cipher),
      ];
      stopwatch.stop();
      _metric('crypto_encrypt', <String, Object>{
        'backend': cipher.name,
        'block_bytes': blockSize,
        'data_bytes': dataBytes,
        'blocks': total,
        'ms': stopwatch.elapsedMicroseconds / 1000,
        'mbps': _mbps(dataBytes, stopwatch.elapsedMicroseconds),
      });
      stopwatch.reset();
      stopwatch.start();
      var decryptedBytes = 0;
      for (var i = 0; i < total; i++) {
        decryptedBytes +=
            decryptBlock(_fileKey, i, total, sealed[i], cipher: cipher).length;
      }
      stopwatch.stop();
      if (decryptedBytes != dataBytes) {
        throw StateError('decrypt returned $decryptedBytes of $dataBytes');
      }
      _metric('crypto_decrypt', <String, Object>{
        'backend': cipher.name,
        'block_bytes': blockSize,
        'data_bytes': dataBytes,
        'output_bytes': decryptedBytes,
        'blocks': total,
        'ms': stopwatch.elapsedMicroseconds / 1000,
        'mbps': _mbps(dataBytes, stopwatch.elapsedMicroseconds),
      });
    }
  }
}

void _warmUpCipher(BlockCipher cipher) {
  final block = Uint8List(1024);
  final cipherBytes = encryptBlock(_fileKey, 0, 1, block, cipher: cipher);
  decryptBlock(_fileKey, 0, 1, cipherBytes, cipher: cipher);
}

void _benchIndex(int nodeCount, int queryCount) {
  final nodes = generateSyntheticTree(
    nodeCount: nodeCount,
    fanOut: 32,
    seed: 42,
  );
  final index = OrbitIndex();
  for (final node in nodes) {
    index.addNode(node);
  }
  final random = Random(7);
  final parentIds =
      nodes.map((node) => node.parentId).whereType<String>().toSet();
  final folderIds = <String>[
    for (final node in nodes)
      if (node.kind == NodeKind.folder && parentIds.contains(node.id)) node.id,
  ];

  final parentQueries = <String>[
    for (var i = 0; i < queryCount; i++)
      folderIds[random.nextInt(folderIds.length)],
  ];
  var childHits = 0;
  final stopwatch = Stopwatch()..start();
  for (final id in parentQueries) {
    childHits += index.childrenOf(id).length;
  }
  stopwatch.stop();
  _metric('index_children_of', <String, Object>{
    'nodes': nodes.length,
    'fanout': 32,
    'queries': queryCount,
    'hits': childHits,
    'ms': stopwatch.elapsedMicroseconds / 1000,
    'us_per_query': stopwatch.elapsedMicroseconds / queryCount,
  });

  final prefixes = <String>[
    for (var i = 0; i < queryCount; i++)
      nodes[random.nextInt(nodes.length)].name.substring(0, 2),
  ];
  var prefixHits = 0;
  stopwatch.reset();
  stopwatch.start();
  for (final prefix in prefixes) {
    prefixHits += index.searchByNamePrefix(prefix).length;
  }
  stopwatch.stop();
  _metric('index_prefix_search', <String, Object>{
    'nodes': nodes.length,
    'queries': queryCount,
    'hits': prefixHits,
    'ms': stopwatch.elapsedMicroseconds / 1000,
    'us_per_query': stopwatch.elapsedMicroseconds / queryCount,
  });
}

Future<void> _benchRangeServer(int requestCount) async {
  const blockSize = _rangeBlockBytes;
  const partBlockCount = 2;
  const rangeLength = 16 * 1024;
  final plain = _seededBytes(4 << 20, 11);
  final gateway = FakeGateway();
  var clockCounter = 0;
  final upload = await uploadFile(
    plaintext: plain,
    fileKey: _fileKey,
    wrappingKey: deriveOrbitKey(_masterKey, 'filewrap'),
    dedupSecret: deriveOrbitKey(_masterKey, 'dedup'),
    blockSize: blockSize,
    partBlockCount: partBlockCount,
    uploadId: 'bench-stream',
    nodeId: 'bench-node',
    gateway: gateway,
    clockFactory: () => HybridClock(
      physicalMillis: 1700000000000 + clockCounter,
      counter: clockCounter++,
      deviceId: 'bench',
    ),
  );
  final source = GatewayBlockSource(
    parts: upload.parts,
    version: upload.version,
    fileKey: _fileKey,
    gateway: gateway,
  );
  final server = LocalStreamServer();
  server.registerVersion(upload.version, source);
  await server.start();
  try {
    await _timeRangeRequests(
      server,
      upload.version,
      plain,
      requestCount,
      rangeLength,
    );
  } finally {
    await server.stop();
  }
}

Future<void> _timeRangeRequests(
  LocalStreamServer server,
  FileVersion version,
  Uint8List plain,
  int requestCount,
  int rangeLength,
) async {
  final client = HttpClient();
  final latencies = <int>[];
  final maxStart = plain.length - rangeLength;
  final url = server.streamUrl(version.id);
  var totalBytes = 0;
  var multiBlock = 0;
  try {
    await _fetchRange(client, url, 0, plain, rangeLength);
    for (var i = 0; i < requestCount; i++) {
      final start = maxStart <= 0 ? 0 : (i * 6151 * 1024) % maxStart;
      if ((start % _rangeBlockBytes) + rangeLength > _rangeBlockBytes) {
        multiBlock++;
      }
      final stopwatch = Stopwatch()..start();
      final bytes = await _fetchRange(
        client,
        url,
        start,
        plain,
        rangeLength,
      );
      stopwatch.stop();
      latencies.add(stopwatch.elapsedMicroseconds);
      totalBytes += bytes;
    }
  } finally {
    client.close(force: true);
  }
  final totalMicros = latencies.fold<int>(0, (sum, value) => sum + value);
  _metric('range_server', <String, Object>{
    'requests': requestCount,
    'warmup': 1,
    'range_bytes': rangeLength,
    'block_bytes': _rangeBlockBytes,
    'multi_block_requests': multiBlock,
    'total_bytes': totalBytes,
    'total_ms': totalMicros / 1000,
    'mean_ms': totalMicros / latencies.length / 1000,
    'p95_ms': _percentileMs(latencies, 95),
    'errors': 0,
  });
}

Future<int> _fetchRange(
  HttpClient client,
  String url,
  int start,
  Uint8List plain,
  int rangeLength,
) async {
  final request = await client.getUrl(Uri.parse(url));
  request.headers.set(
    HttpHeaders.rangeHeader,
    'bytes=$start-${start + rangeLength - 1}',
  );
  final response = await request.close();
  final body = await _readBody(response);
  if (response.statusCode != HttpStatus.partialContent) {
    throw StateError('range request returned ${response.statusCode}');
  }
  if (body.length != rangeLength || !_matchesRange(body, plain, start)) {
    throw StateError('range response body mismatch at $start');
  }
  return body.length;
}

Future<Uint8List> _readBody(HttpClientResponse response) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

bool _matchesRange(Uint8List body, Uint8List plain, int start) {
  if (start + body.length > plain.length) return false;
  for (var i = 0; i < body.length; i++) {
    if (body[i] != plain[start + i]) return false;
  }
  return true;
}

double _percentileMs(List<int> micros, int percentile) {
  final sorted = <int>[...micros]..sort();
  final index = ((sorted.length - 1) * percentile / 100).round();
  return sorted[index] / 1000;
}

double _mbps(int bytes, int micros) => bytes / max(micros, 1);

Uint8List _seededBytes(int length, int seed) {
  const patternLength = 64 * 1024;
  final pattern = Uint8List(patternLength);
  var state = seed * 2654435761 + 1;
  for (var i = 0; i < patternLength; i++) {
    state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
    pattern[i] = state >> 16;
  }
  final out = Uint8List(length);
  for (var offset = 0; offset < length; offset += patternLength) {
    out.setRange(offset, min(offset + patternLength, length), pattern);
  }
  return out;
}

void _metric(String name, Map<String, Object> fields) {
  final values = fields.entries
      .map((entry) => '${entry.key}=${_format(entry.value)}')
      .join(' ');
  stdout.writeln('bench $name surface=$_surface $values');
}

String _format(Object value) =>
    value is double ? value.toStringAsFixed(3) : '$value';
