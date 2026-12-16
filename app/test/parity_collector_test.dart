import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/vault/parity_collector.dart';

class _DownloadGateway implements TelegramGateway {
  int calls = 0;

  @override
  Future<Uint8List> downloadRange(
    String remoteFileId,
    int offset,
    int limit,
  ) async {
    calls++;
    return Uint8List(limit)..fillRange(0, limit, 0x5a);
  }

  @override
  Future<String> createVaultChannel() => throw UnimplementedError();

  @override
  Future<int> captionLengthMax() => throw UnimplementedError();

  @override
  Future<List<PartRef>> listPartRefs(String uploadId) =>
      throw UnimplementedError();

  @override
  Future<PartRef> sendPart(
    String uploadId,
    int partNumber,
    int partCount,
    List<int> bytes,
  ) =>
      throw UnimplementedError();
}

List<PartRef> _parts(int count, int size) => [
      for (var index = 0; index < count; index++)
        PartRef(
          versionId: 'v',
          partNumber: index + 1,
          chatId: 'chat',
          messageId: index + 1,
          remoteFileId: 'remote-${index + 1}',
          remoteUniqueId: 'unique-${index + 1}',
          offset: index * size,
          size: size,
          blockCount: 1,
        ),
    ];

ParityCollection _collection(Directory root) => ParityCollection(
      root: root,
      versionId: 'version-collected',
      partCount: 12,
      shardSize: 64,
      totalSize: 12 * 64,
    );

Uint8List _part(int number) => Uint8List(64)..fillRange(0, 64, number);

void main() {
  test('captured out-of-order parts within the window cut downloads', () async {
    final root = Directory.systemTemp.createTempSync('orbit-parity-collector-');
    addTearDown(() => root.deleteSync(recursive: true));
    final collection = _collection(root);
    final gateway = _DownloadGateway();

    // Parts 2, 3, 4 wait for part 1; once part 1 lands the first stripe is
    // encoded. Part 5 stays buffered for the next stripe.
    for (final number in [2, 3, 4, 1, 5]) {
      collection.addPart(number, _part(number));
    }
    final result = await collection.finish(
      gateway: gateway,
      sortedParts: _parts(12, 64),
    );

    expect(result.shardPaths, hasLength(6));
    expect(result.shardSize, 64);
    expect(result.totalSize, 12 * 64);
    expect(gateway.calls, 7);
    for (final relative in result.shardPaths) {
      final file = File('${root.path}/$relative');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), 64);
    }
  });

  test('a lagging part abandons capture instead of buffering the whole file',
      () async {
    final root = Directory.systemTemp.createTempSync('orbit-parity-overflow-');
    addTearDown(() => root.deleteSync(recursive: true));
    final collection = _collection(root);
    final gateway = _DownloadGateway();

    // Part 1 never arrives while the other worker races ahead to part 6.
    // The collector drops its four buffered parts and stops capturing, so
    // finish downloads every part once instead of holding gigabytes.
    for (final number in [2, 3, 4, 5, 6]) {
      collection.addPart(number, _part(number));
    }
    for (var number = 1; number <= 12; number++) {
      expect(collection.addPart(number, _part(number)), isNull);
    }
    final result = await collection.finish(
      gateway: gateway,
      sortedParts: _parts(12, 64),
    );

    expect(result.shardPaths, hasLength(6));
    expect(gateway.calls, 12);
  });
}
