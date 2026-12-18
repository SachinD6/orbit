import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/telegram_gateway/gateway.dart';
import 'package:orbit/telegram_gateway/tdlib_auth.dart';
import 'package:orbit/telegram_gateway/tdlib_transport.dart';

class _QueuedTransport implements TdlibTransport {
  final Queue<String> incoming = Queue<String>();
  final List<Map<String, dynamic>> sent = [];
  final List<double> timeouts = [];

  @override
  void send(String request) {
    final decoded = jsonDecode(request) as Map<String, dynamic>;
    sent.add(decoded);
    incoming.add(jsonEncode({'@type': 'ok', '@extra': decoded['@extra']}));
  }

  @override
  String? receive({double timeoutSeconds = 1.0}) {
    timeouts.add(timeoutSeconds);
    return incoming.isEmpty ? null : incoming.removeFirst();
  }

  @override
  String? execute(String request) => null;

  @override
  void close() {}
}

void main() {
  test('router drains queued updates and responses without blocking', () async {
    final transport = _QueuedTransport();
    for (var i = 0; i < 40; i++) {
      transport.incoming.add(jsonEncode({'@type': 'update$i'}));
    }
    final router = UpdateRouter.fromTransport(transport);
    final received = <String>[];
    final subscription = router.updates.listen(
      (message) => received.add(message['@type'] as String),
    );

    final response = await router
        .sendRequest({'@type': 'getOption', 'name': 'version'}).timeout(
            const Duration(seconds: 2));
    expect(response['@type'], 'ok');

    for (var i = 0; i < 100 && received.length < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(received, [for (var i = 0; i < 40; i++) 'update$i']);
    // Non-blocking receive: the poller must never wait inside receive.
    expect(transport.timeouts.toSet(), {0.0});

    await subscription.cancel();
    await router.close();
  });

  test('router times out unanswered requests, cleans up, and keeps working',
      () async {
    final sent = <Map<String, Object?>>[];
    final router = UpdateRouter(
      const Stream<Map<String, dynamic>>.empty(),
      sender: sent.add,
      requestTimeout: const Duration(milliseconds: 40),
    );
    addTearDown(router.close);

    final timedOut = router.sendRequest({'@type': 'slow'});
    final expiredExtra = sent.single['@extra'];
    await expectLater(
      timedOut,
      throwsA(
        isA<GatewayFailure>().having(
          (error) => error.message,
          'message',
          contains('timed out'),
        ),
      ),
    );

    // Late errors or responses for the expired request must not crash.
    router.handleDecoded({
      '@type': 'error',
      'code': 500,
      'message': 'late failure',
      '@extra': expiredExtra,
    });
    router.handleDecoded({'@type': 'ok', '@extra': expiredExtra});

    final next = router.sendRequest({'@type': 'fast'});
    router.handleDecoded({'@type': 'ok', '@extra': sent.last['@extra']});
    expect((await next)['@type'], 'ok');
  });

  test('router removes pending request when sender throws', () async {
    final router = UpdateRouter(
      const Stream<Map<String, dynamic>>.empty(),
      sender: (_) => throw StateError('send failed'),
      requestTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(router.close);

    await expectLater(
      router.sendRequest({'@type': 'send'}),
      throwsA(isA<GatewayFailure>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
  });

  test('decoded updates coalesce file progress and keep latest', () async {
    final transport = _QueuedTransport();
    for (final downloaded in [1, 2, 3]) {
      transport.incoming.add(jsonEncode(_fileUpdate(9, downloaded)));
    }
    transport.incoming.add(
      jsonEncode({
        '@type': 'updateNewMessage',
        'message': {'id': 1},
      }),
    );
    final events = <Map<String, dynamic>>[];
    final subscription = tdlibDecodedUpdates(
      transport,
      pollInterval: const Duration(milliseconds: 5),
    ).listen(events.add);
    addTearDown(subscription.cancel);

    for (var i = 0; i < 100 && events.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(events, hasLength(2));
    expect(events[0]['@type'], 'updateFile');
    final file = events[0]['file'] as Map<String, dynamic>;
    final local = file['local'] as Map<String, dynamic>;
    expect(local['downloaded_size'], 3);
    expect(events[1]['@type'], 'updateNewMessage');
  });

  test('decoded updates do not coalesce request responses with an extra',
      () async {
    final transport = _QueuedTransport();
    for (final extra in ['a', 'b']) {
      final file = _fileUpdate(9, 1)['file'] as Map<String, dynamic>;
      transport.incoming.add(
        jsonEncode({'@type': 'file', ...file, '@extra': extra}),
      );
    }
    final events = <Map<String, dynamic>>[];
    final subscription = tdlibDecodedUpdates(
      transport,
      pollInterval: const Duration(milliseconds: 5),
    ).listen(events.add);
    addTearDown(subscription.cancel);

    for (var i = 0; i < 100 && events.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(events.map((event) => event['@extra']), ['a', 'b']);
  });

  test('decoded updates bound queued events while listener is paused',
      () async {
    final transport = _QueuedTransport();
    const total = 60;
    for (var i = 0; i < total; i++) {
      transport.incoming.add(
        jsonEncode({
          '@type': 'updateNewMessage',
          'message': {'id': i},
        }),
      );
    }
    final received = <int>[];
    late StreamSubscription<Map<String, dynamic>> subscription;
    var pausedOnce = false;
    subscription = tdlibDecodedUpdates(
      transport,
      pollInterval: const Duration(milliseconds: 2),
      maxQueuedEvents: 4,
    ).listen((event) {
      received.add(((event['message'] as Map)['id']) as int);
      if (!pausedOnce) {
        pausedOnce = true;
        subscription.pause();
      }
    });
    addTearDown(subscription.cancel);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    final remainingAfterPause = transport.incoming.length;
    expect(received.length, lessThan(total));
    expect(remainingAfterPause, greaterThanOrEqualTo(total - 8));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transport.incoming.length, remainingAfterPause);

    subscription.resume();
    for (var i = 0; i < 500 && received.length < total; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(received, [for (var i = 0; i < total; i++) i]);
  });
}

Map<String, dynamic> _fileUpdate(int id, int downloaded) {
  return {
    '@type': 'updateFile',
    'file': {
      '@type': 'file',
      'id': id,
      'local': {
        '@type': 'localFile',
        'downloaded_size': downloaded,
        'downloaded_prefix_size': downloaded,
      },
    },
  };
}
