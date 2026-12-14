import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_crypto/block_crypto.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/core_transfer/transfer.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';

final _fileKey = Uint8List.fromList(List<int>.generate(32, (i) => i * 3 + 2));
final _masterKey = Uint8List.fromList(List<int>.generate(32, (i) => 200 - i));
final _wrappingKey = deriveOrbitKey(_masterKey, 'filewrap');
final _dedupSecret = deriveOrbitKey(_masterKey, 'dedup');
var _counter = 0;

HybridClock _clock() {
  _counter++;
  return HybridClock(
    physicalMillis: 1700000000000 + _counter,
    counter: _counter,
    deviceId: 'test-device',
  );
}

Uint8List _plain(int length) {
  final random = Random(1234);
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

Future<UploadResult> _upload(
  FakeGateway gateway,
  Uint8List plain, {
  String uploadId = 'up-1',
}) {
  return uploadFile(
    plaintext: plain,
    fileKey: _fileKey,
    wrappingKey: _wrappingKey,
    dedupSecret: _dedupSecret,
    blockSize: 16,
    partBlockCount: 2,
    uploadId: uploadId,
    nodeId: 'node-1',
    gateway: gateway,
    clockFactory: _clock,
  );
}

void main() {
  test('upload through fake gateway and reassemble byte exact', () async {
    final gateway = FakeGateway();
    final plain = _plain(100);
    final result = await _upload(gateway, plain);
    expect(result.version.size, 100);
    expect(result.version.totalBlocks, 7);
    expect(result.parts.length, 4);
    expect(await gateway.captionLengthMax(), 1024);
    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: gateway,
    );
    expect(back, plain);
    final slice = await downloadRangeFromParts(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: gateway,
      start: 10,
      length: 20,
    );
    expect(slice, plain.sublist(10, 30));
  });

  test('wrapped key unwraps to file key and dedup matches across keys',
      () async {
    final gateway = FakeGateway();
    final plain = _plain(64);
    final first = await _upload(gateway, plain, uploadId: 'up-dedup-1');
    expect(unwrapFileKey(_wrappingKey, first.version.wrappedFileKey), _fileKey);
    final otherKey = Uint8List.fromList(List<int>.generate(32, (i) => 90 + i));
    final second = await uploadFile(
      plaintext: plain,
      fileKey: otherKey,
      wrappingKey: _wrappingKey,
      dedupSecret: _dedupSecret,
      blockSize: 16,
      partBlockCount: 2,
      uploadId: 'up-dedup-2',
      nodeId: 'node-2',
      gateway: gateway,
      clockFactory: _clock,
    );
    expect(second.version.dedupHash, first.version.dedupHash);
    expect(second.version.wrappedFileKey, isNot(first.version.wrappedFileKey));
  });

  test('empty file round trips', () async {
    final gateway = FakeGateway();
    final result = await _upload(gateway, Uint8List(0));
    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: gateway,
    );
    expect(back, isEmpty);
  });

  test('kill after sends then resume with same uploadId, no duplicates',
      () async {
    final gateway = FakeGateway()..failAfterSends = 1;
    final plain = _plain(100);
    await expectLater(
      _upload(gateway, plain),
      throwsA(isA<GatewayFailure>()),
    );
    expect(gateway.storedPartCount, 1);

    gateway.failAfterSends = null;
    final result = await _upload(gateway, plain);
    expect(result.parts.length, 4);
    expect(gateway.storedPartCount, 4);
    final listed = await gateway.listPartRefs('up-1');
    expect(listed.length, 4);
    final back = await reassemble(
      parts: result.parts,
      version: result.version,
      fileKey: _fileKey,
      gateway: gateway,
    );
    expect(back, plain);
  });

  test('duplicate send returns existing ref without storing twice', () async {
    final gateway = FakeGateway();
    final first = await gateway.sendPart('up-x', 1, 2, [1, 2, 3]);
    final again = await gateway.sendPart('up-x', 1, 2, [1, 2, 3]);
    expect(again.remoteFileId, first.remoteFileId);
    expect(gateway.storedPartCount, 1);
  });

  test('flood wait surfaces with waitSeconds 7', () async {
    final gateway = FakeGateway()..floodNextSend = true;
    await expectLater(
      _upload(gateway, _plain(40)),
      throwsA(
        isA<FloodWaitException>().having(
          (e) => e.waitSeconds,
          'waitSeconds',
          7,
        ),
      ),
    );
    // One shot only. The retry succeeds.
    final result = await _upload(gateway, _plain(40));
    expect(result.parts, isNotEmpty);
  });
}
