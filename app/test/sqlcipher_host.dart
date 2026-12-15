import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

/// Loads a host SQLCipher library for `flutter test` on Linux, where Flutter
/// plugins are not built and the sqlite3 package falls back to the system
/// plain libsqlite3. Search order is `$ORBIT_SQLCIPHER_LIB`, then
/// `build/sqlcipher_host/libsqlcipher.so`, then system library paths.
///
/// Build the bundled copy from the amalgamation the
/// `sqlcipher_flutter_libs` Linux build uses (see its CMakeLists for the URL
/// and hash):
/// `gcc -shared -fPIC -O2 -DSQLITE_HAS_CODEC
/// -DSQLITE_EXTRA_INIT=sqlcipher_extra_init
/// -DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown -DSQLITE_ENABLE_FTS5
/// -DSQLITE_THREADSAFE=1 sqlcipher.c -lcrypto -lpthread -lm
/// -o build/sqlcipher_host/libsqlcipher.so`
///
/// Must run before the first sqlite3 call in the test isolate, because the
/// sqlite3 package caches the loaded library. Memory databases keep working
/// on the cipher engine without a key.
bool _installed = false;

String? _hostLibraryPath() {
  final fromEnv = Platform.environment['ORBIT_SQLCIPHER_LIB'];
  if (fromEnv != null && File(fromEnv).existsSync()) return fromEnv;
  const candidates = [
    'build/sqlcipher_host/libsqlcipher.so',
    '/usr/lib/libsqlcipher.so',
    '/usr/local/lib/libsqlcipher.so',
    '/usr/lib/x86_64-linux-gnu/libsqlcipher.so',
    '/usr/lib/x86_64-linux-gnu/libsqlcipher.so.0',
    '/usr/lib/aarch64-linux-gnu/libsqlcipher.so',
    '/usr/lib/aarch64-linux-gnu/libsqlcipher.so.0',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

bool get hostSqlCipherAvailable => _hostLibraryPath() != null;

String? get hostSqlCipherSkipReason => hostSqlCipherAvailable
    ? null
    : 'host SQLCipher library not found; see test/sqlcipher_host.dart';

bool ensureHostSqlCipherForTests() {
  if (_installed) return true;
  final path = _hostLibraryPath();
  if (path == null) return false;
  try {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open(path),
    );
    _installed = true;
    return true;
  } on Object {
    return false;
  }
}
