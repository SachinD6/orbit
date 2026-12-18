import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core_models/models.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/local_gateway.dart';
import 'package:path/path.dart' as p;

Directory _tempRoot() {
  final directory = Directory.systemTemp.createTempSync('orbit-local-gateway-');
  addTearDown(() => directory.deleteSync(recursive: true));
  return directory;
}

Directory _partsDirectory(Directory root) =>
    Directory(p.join(root.path, 'gateway', 'parts'));

void main() {
  test('parts survive a re-open and message ids keep increasing', () async {
    final root = _tempRoot();
    final first = await LocalGateway.open(root);
    expect(await first.createVaultChannel(), 'local');
    expect(await first.captionLengthMax(), 1024);

    final ref = await first.sendPart('upload-1', 1, 2, [1, 2, 3]);
    expect(ref.chatId, 'local');
    expect(ref.partNumber, 1);

    final second = await LocalGateway.open(root);
    final refs = await second.listPartRefs('upload-1');
    expect(refs, hasLength(1));
    expect(refs.single.remoteFileId, ref.remoteFileId);
    expect(await second.downloadRange(ref.remoteFileId, 1, 2), [2, 3]);

    final next = await second.sendPart('upload-1', 2, 2, [9, 9]);
    expect(next.messageId, greaterThan(ref.messageId));
  });

  test('duplicate send returns the first ref and stores one part file',
      () async {
    final root = _tempRoot();
    final gateway = await LocalGateway.open(root);
    final first = await gateway.sendPart('upload-1', 1, 1, [1, 2, 3]);
    final again = await gateway.sendPart('upload-1', 1, 1, [9, 9, 9, 9]);

    expect(again.remoteFileId, first.remoteFileId);
    expect(again.messageId, first.messageId);
    expect(_partsDirectory(root).listSync().whereType<File>(), hasLength(1));
    expect(await gateway.downloadRange(first.remoteFileId, 0, 3), [1, 2, 3]);
  });

  test('range reads are byte exact at every edge', () async {
    final root = _tempRoot();
    final gateway = await LocalGateway.open(root);
    final bytes = List<int>.generate(300, (index) => index % 256);
    final ref = await gateway.sendPart('upload-1', 1, 1, bytes);

    expect(await gateway.downloadRange(ref.remoteFileId, 0, 300), bytes);
    expect(
      await gateway.downloadRange(ref.remoteFileId, 10, 25),
      bytes.sublist(10, 35),
    );
    expect(await gateway.downloadRange(ref.remoteFileId, 300, 0), isEmpty);
    expect(await gateway.downloadRange(ref.remoteFileId, 299, 1), [bytes[299]]);
  });

  test('short and missing reads throw GatewayFailure', () async {
    final root = _tempRoot();
    final gateway = await LocalGateway.open(root);
    final ref = await gateway.sendPart('upload-1', 1, 1, [1, 2, 3]);

    await expectLater(
      gateway.downloadRange(ref.remoteFileId, 2, 2),
      throwsA(isA<GatewayFailure>()),
    );
    await expectLater(
      gateway.downloadRange(ref.remoteFileId, 4, 0),
      throwsA(isA<GatewayFailure>()),
    );
    await expectLater(
      gateway.downloadRange('missing', 0, 1),
      throwsA(isA<GatewayFailure>()),
    );
    await expectLater(
      gateway.downloadRange(ref.remoteFileId, -1, 1),
      throwsA(isA<GatewayFailure>()),
    );
  });

  test('listPartRefs returns part number order', () async {
    final root = _tempRoot();
    final gateway = await LocalGateway.open(root);
    await gateway.sendPart('upload-1', 3, 3, [3]);
    await gateway.sendPart('upload-1', 1, 3, [1]);
    await gateway.sendPart('upload-1', 2, 3, [2]);

    final refs = await gateway.listPartRefs('upload-1');
    expect(refs.map((ref) => ref.partNumber), [1, 2, 3]);
    expect(await gateway.listPartRefs('other-upload'), isEmpty);
  });

  test('a temp index left by a crash is ignored on open', () async {
    final root = _tempRoot();
    final gateway = await LocalGateway.open(root);
    final ref = await gateway.sendPart('upload-1', 1, 2, [5, 6, 7]);
    File(p.join(root.path, 'gateway', 'index.json.tmp'))
        .writeAsStringSync('{"format": 1, broken');

    final reopened = await LocalGateway.open(root);
    final refs = await reopened.listPartRefs('upload-1');
    expect(refs.single.remoteFileId, ref.remoteFileId);
    final next = await reopened.sendPart('upload-1', 2, 2, [8]);
    expect(next.messageId, greaterThan(ref.messageId));
    expect(await reopened.downloadRange(ref.remoteFileId, 0, 3), [5, 6, 7]);
  });

  test('deletePartRefs removes stored parts and persists across reopen',
      () async {
    final root = _tempRoot();
    final gateway = await LocalGateway.open(root);
    final first = await gateway.sendPart('upload-1', 1, 2, [1, 2, 3]);
    final second = await gateway.sendPart('upload-1', 2, 2, [4, 5]);
    final other = await gateway.sendPart('upload-2', 1, 1, [6]);

    await gateway.deletePartRefs([first]);
    expect(gateway, isA<PartDeletionGateway>());
    expect(await gateway.listPartRefs('upload-1'), hasLength(1));
    expect(
        await gateway
            .listPartRefs('upload-1')
            .then((r) => r.single.remoteFileId),
        second.remoteFileId);
    await expectLater(
      gateway.downloadRange(first.remoteFileId, 0, 3),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await gateway.downloadRange(other.remoteFileId, 0, 1), [6]);
    expect(_partsDirectory(root).listSync().whereType<File>(), hasLength(2));

    final reopened = await LocalGateway.open(root);
    expect(await reopened.listPartRefs('upload-1'), hasLength(1));
    expect(await reopened.downloadRange(second.remoteFileId, 0, 2), [4, 5]);
    expect(await reopened.downloadRange(other.remoteFileId, 0, 1), [6]);
    expect(_partsDirectory(root).listSync().whereType<File>(), hasLength(2));

    await reopened.deletePartRefs(const []);
    await expectLater(
      reopened.deletePartRefs([
        const PartRef(
          versionId: '',
          partNumber: 1,
          chatId: localChatId,
          messageId: 1,
          remoteFileId: '..',
          remoteUniqueId: '',
          offset: 0,
          size: 1,
          blockCount: 0,
        ),
      ]),
      throwsA(isA<GatewayFailure>()),
    );
  });

  test('a failed index write removes the new part', () async {
    final root = _tempRoot();
    final gatewayDirectory = Directory(p.join(root.path, 'gateway'));
    final created = Process.runSync('chmod', ['500', gatewayDirectory.path]);
    if (created.exitCode != 0) return;
    try {
      final probe = File(p.join(gatewayDirectory.path, 'probe'));
      try {
        probe.writeAsStringSync('x');
        probe.deleteSync();
        return; // Permissions are not enforced (for example as root).
      } on FileSystemException {
        // Writes are blocked, so the index update below must fail.
      }

      final gateway = await LocalGateway.open(root);
      await expectLater(
        gateway.sendPart('upload-1', 1, 1, Uint8List.fromList([1, 2, 3])),
        throwsA(isA<GatewayFailure>()),
      );
      expect(_partsDirectory(root).listSync(), isEmpty);
    } finally {
      Process.runSync('chmod', ['700', gatewayDirectory.path]);
    }
  });
}
