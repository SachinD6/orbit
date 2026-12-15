import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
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
        .sendRequest({'@type': 'getOption', 'name': 'version'})
        .timeout(const Duration(seconds: 2));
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
}
