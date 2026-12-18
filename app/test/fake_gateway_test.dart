import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/telegram_gateway/fake_gateway.dart';
import 'package:orbit/telegram_gateway/gateway.dart';

void main() {
  test('deletePartRefs removes stored parts and tracks deleted refs', () async {
    final gateway = FakeGateway();
    expect(gateway, isA<PartDeletionGateway>());
    final first = await gateway.sendPart('upload-1', 1, 2, [1, 2]);
    final second = await gateway.sendPart('upload-1', 2, 2, [3, 4]);
    final other = await gateway.sendPart('upload-2', 1, 1, [5]);

    await gateway.deletePartRefs([first]);

    expect(gateway.deletedRefs, [first]);
    expect(gateway.storedPartCount, 2);
    expect(await gateway.listPartRefs('upload-1'), [second]);
    expect(await gateway.listPartRefs('upload-2'), [other]);
    await expectLater(
      gateway.downloadRange(first.remoteFileId, 0, 2),
      throwsA(isA<GatewayFailure>()),
    );
    expect(await gateway.downloadRange(second.remoteFileId, 0, 2), [3, 4]);

    await gateway.deletePartRefs([other]);
    expect(gateway.deletedRefs, [first, other]);
    expect(gateway.storedPartCount, 1);
    expect(await gateway.listPartRefs('upload-2'), isEmpty);

    await gateway.deletePartRefs(const []);
    expect(gateway.deletedRefs, [first, other]);
  });
}
