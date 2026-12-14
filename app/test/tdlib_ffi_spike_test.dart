import 'dart:ffi';
import 'dart:io';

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
}
