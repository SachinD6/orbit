import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/sharing/share_inbox.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('orbit/share_inbox');
  late Directory temp;
  late Directory shared;
  late List<ShareInbox> inboxes;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('orbit-share-test-');
    shared = Directory(p.join(temp.path, 'shared'))..createSync();
    inboxes = [];
    addTearDown(() {
      for (final inbox in inboxes) {
        unawaited(inbox.dispose());
      }
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
  });

  ShareInbox newInbox() {
    final inbox = ShareInbox(
      channel: channel,
      sharedDirectory: () async => shared,
    );
    inboxes.add(inbox);
    return inbox;
  }

  File sharedFile(String name, [String contents = 'x']) {
    return File(p.join(shared.path, name))
      ..createSync(recursive: true)
      ..writeAsStringSync(contents);
  }

  Future<String> resolvedPath(File file) async {
    return p.normalize(await file.resolveSymbolicLinks());
  }

  void mockPending(List<Map<String, String>> files) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getPendingShares') return files;
      return null;
    });
  }

  Future<void> sendLive(Object? arguments) async {
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(MethodCall('onSharedFiles', arguments)),
      (_) {},
    );
  }

  test('drains pending shares on start before a listener attaches', () async {
    final file = sharedFile('abc-photo.jpg');
    mockPending([
      {'path': file.path, 'name': 'photo.jpg'},
    ]);
    final inbox = newInbox();

    await inbox.start();

    await expectLater(
      inbox.stream,
      emits(
        SharedFile(path: await resolvedPath(file), name: 'photo.jpg'),
      ),
    );
  });

  test('emits a live onSharedFiles event to a listener', () async {
    final file = sharedFile('abc-report.pdf');
    mockPending(const []);
    final inbox = newInbox();
    await inbox.start();

    final received = <SharedFile>[];
    final subscription = inbox.stream.listen(received.add);
    addTearDown(subscription.cancel);

    await sendLive([
      {'path': file.path, 'name': 'nested/report.pdf'},
    ]);
    for (var i = 0; i < 50 && received.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(received, [
      SharedFile(path: await resolvedPath(file), name: 'report.pdf'),
    ]);
  });

  test('rejects missing and outside paths but keeps valid shares', () async {
    final valid = sharedFile('abc-clip.mp4');
    final second = sharedFile('def-note.txt');
    final outside = File(p.join(temp.path, 'outside.txt'))
      ..writeAsStringSync('secret');
    final traversal = p.join(shared.path, '..', 'outside.txt');
    final link = Link(p.join(shared.path, 'link.txt'))
      ..createSync(outside.path);
    addTearDown(() {
      if (link.existsSync()) link.deleteSync();
    });
    mockPending([
      {'path': traversal, 'name': 'outside.txt'},
      {'path': link.path, 'name': 'link.txt'},
      {'path': outside.path, 'name': 'outside.txt'},
      {
        'path': p.join(shared.path, 'missing.txt'),
        'name': 'missing.txt',
      },
      {'path': valid.path, 'name': 'clip.mp4'},
      {'path': second.path, 'name': 'note.txt'},
    ]);
    final inbox = newInbox();

    await inbox.start();

    await expectLater(
      inbox.stream,
      emitsInOrder([
        SharedFile(path: await resolvedPath(valid), name: 'clip.mp4'),
        SharedFile(path: await resolvedPath(second), name: 'note.txt'),
      ]),
    );
  });

  test('start completes when no native handler is present', () async {
    final inbox = newInbox();

    await inbox.start();
  });

  test('a missing shared directory yields no files instead of throwing',
      () async {
    final missing = Directory(p.join(temp.path, 'cleared-cache'));
    mockPending([
      {'path': p.join(missing.path, 'gone.txt'), 'name': 'gone.txt'},
    ]);
    final inbox = ShareInbox(
      channel: channel,
      sharedDirectory: () async => missing,
    );
    inboxes.add(inbox);
    final received = <SharedFile>[];
    final errors = <Object>[];
    final sub = inbox.stream.listen(received.add, onError: errors.add);
    addTearDown(sub.cancel);

    await inbox.start();
    await sendLive([
      {'path': p.join(missing.path, 'live.txt'), 'name': 'live.txt'},
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(received, isEmpty);
    expect(errors, isEmpty);
  });
}
