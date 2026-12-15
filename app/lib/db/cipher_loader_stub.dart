import 'dart:ffi';

/// Stand-in for sqlcipher_flutter_libs, selected by database.dart when
/// dart.library.ui is unavailable, as in a standalone `dart run` tool.
/// The Android loader path that calls this only runs under Flutter on
/// Android, where the real library is imported instead.
DynamicLibrary openCipherOnAndroid() {
  throw UnsupportedError(
    'SQLCipher Android loader is unavailable outside Flutter',
  );
}
