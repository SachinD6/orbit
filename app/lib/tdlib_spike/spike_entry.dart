import 'dart:async';
import 'dart:ffi';

import 'package:flutter/widgets.dart';

import 'tdlib_ffi.dart';

/// Compile-time switch. Build with
/// `--dart-define=TDLIB_SPIKE_LOGS=true` to emit the proof lines.
const bool kTdlibSpikeLogs = bool.fromEnvironment('TDLIB_SPIKE_LOGS');

/// Debug entrypoint for the TDLib FFI spike. It is a separate Dart target and
/// is not wired into the Orbit UI or main.dart.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  unawaited(runTdlibSpike());
}

Future<void> runTdlibSpike() async {
  try {
    final client = TdJsonClient();
    final handle = client.create();
    if (kTdlibSpikeLogs) {
      debugPrint(
        '__ORBIT_TDLIB_SPIKE__ create='
        '${handle == nullptr ? 'null' : 'non-null'}',
      );
    }
    if (handle == nullptr) return;

    final update = client.sendTdlibParameters(handle);
    if (kTdlibSpikeLogs) {
      debugPrint('__ORBIT_TDLIB_SPIKE__ update=${update ?? 'none'}');
    }
    client.destroy(handle);
  } catch (error) {
    if (kTdlibSpikeLogs) {
      debugPrint('__ORBIT_TDLIB_SPIKE__ error=$error');
    }
  }
}
