import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/tdlib_spike/tdlib_ffi.dart';

void main() {
  final enabled = Platform.environment['ORBIT_TDLIB_SPIKE'] == '1';
  final libraryPath = Platform.environment['ORBIT_TDLIB_SPIKE_LIB'];
  final hostLibraryExists =
      libraryPath != null && File(libraryPath).existsSync();
  final skipReason = !enabled
      ? 'set ORBIT_TDLIB_SPIKE=1 to run the host tdjson spike'
      : !hostLibraryExists
          ? 'host libtdjson.so not found at ORBIT_TDLIB_SPIKE_LIB'
          : null;

  test('host tdjson loads, answers getOption version, and destroys', () {
    final client = TdJsonClient(libraryPath: libraryPath!);
    final handle = client.create();
    expect(handle, isNot(nullptr));

    final version = client.execute('{"@type":"getOption","name":"version"}');
    expect(version, isNotNull);
    expect(version, contains('1.8.72'));

    client.destroy(handle);
  }, skip: skipReason);

  test('nulTerminatedLength reads long responses and rejects unterminated', () {
    final long = Uint8List(20001)..fillRange(0, 20000, 1);
    int at(int i) => long[i];
    expect(
      nulTerminatedLength(at, maxBytes: 1 << 20, available: long.length),
      20000,
    );
    long[15000] = 0;
    expect(
      nulTerminatedLength(at, maxBytes: 1 << 20, available: long.length),
      15000,
    );
    final unterminated = Uint8List.fromList([1, 2, 3]);
    expect(
      () => nulTerminatedLength(
        (i) => unterminated[i],
        maxBytes: 16,
        available: unterminated.length,
      ),
      throwsStateError,
    );
  });
}
