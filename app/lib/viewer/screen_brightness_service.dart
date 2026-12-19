import 'dart:io' show Platform;

import 'package:flutter/services.dart';

const String screenBrightnessChannelName = 'orbit/screen_brightness';

/// Per-window screen brightness override used by the video brightness gesture.
abstract class ScreenBrightnessService {
  /// Current brightness in the 0..1 range, or null when unavailable.
  Future<double?> currentBrightness();

  /// Sets the window override; null restores the system default.
  Future<void> setBrightness(double? value);
}

class MethodChannelScreenBrightnessService implements ScreenBrightnessService {
  MethodChannelScreenBrightnessService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(screenBrightnessChannelName);

  final MethodChannel _channel;

  @override
  Future<double?> currentBrightness() async {
    final value = await _channel.invokeMethod<double>('getBrightness');
    if (value == null || !value.isFinite) return null;
    return value.clamp(0.0, 1.0).toDouble();
  }

  @override
  Future<void> setBrightness(double? value) async {
    await _channel.invokeMethod<bool>('setBrightness', <String, Object?>{
      'value': value,
    });
  }
}

class NoopScreenBrightnessService implements ScreenBrightnessService {
  const NoopScreenBrightnessService();

  @override
  Future<double?> currentBrightness() async => null;

  @override
  Future<void> setBrightness(double? value) async {}
}

ScreenBrightnessService createScreenBrightnessService() {
  if (!Platform.isAndroid) return const NoopScreenBrightnessService();
  return MethodChannelScreenBrightnessService();
}
