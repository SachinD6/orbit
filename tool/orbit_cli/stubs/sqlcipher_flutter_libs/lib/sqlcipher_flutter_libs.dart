import 'dart:ffi';

/// Stub for the Flutter `sqlcipher_flutter_libs` package.
///
/// `database.dart` in the app now imports this package unconditionally,
/// which pulls `package:flutter/services.dart` and `dart:ui` into any Dart
/// VM import. orbit_cli overrides the dependency with this stub so the app
/// database code can load on the VM. The function is only invoked on
/// Android, where this CLI never runs. Desktop code paths in the app guard
/// the call with `Platform.isAndroid` and use the system sqlite3 library
/// through the sqlite3 package defaults.
DynamicLibrary openCipherOnAndroid() => DynamicLibrary.open('libsqlcipher.so');
