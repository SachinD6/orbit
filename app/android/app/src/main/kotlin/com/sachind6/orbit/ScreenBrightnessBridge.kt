package com.sachind6.orbit

import android.app.Activity
import android.provider.Settings
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Native side of the video brightness gesture: per-window brightness override.
class ScreenBrightnessBridge(
    activity: Activity,
    messenger: BinaryMessenger,
) {
    @Volatile
    private var host: Activity? = activity
    private val channel = MethodChannel(messenger, CHANNEL_NAME)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getBrightness" -> getBrightness(result)
                "setBrightness" -> setBrightness(call, result)
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        host = null
    }

    private fun getBrightness(result: MethodChannel.Result) {
        val current = host
        if (current == null) {
            result.success(DEFAULT_BRIGHTNESS.toDouble())
            return
        }
        val value = try {
            val raw = Settings.System.getInt(
                current.contentResolver,
                Settings.System.SCREEN_BRIGHTNESS,
            )
            (raw / 255.0).coerceIn(0.0, 1.0)
        } catch (_: Exception) {
            DEFAULT_BRIGHTNESS.toDouble()
        }
        result.success(value)
    }

    private fun setBrightness(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val current = host
        if (current == null) {
            result.success(false)
            return
        }
        try {
            val raw = call.argument<Any>("value")
            val target = when (raw) {
                null -> WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                is Number -> {
                    val value = raw.toDouble()
                    if (!value.isFinite()) {
                        result.success(false)
                        return
                    }
                    value.coerceIn(MIN_BRIGHTNESS.toDouble(), 1.0).toFloat()
                }
                else -> {
                    result.success(false)
                    return
                }
            }
            val window = current.window
            val attributes = window.attributes
            attributes.screenBrightness = target
            window.setAttributes(attributes)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    companion object {
        private const val CHANNEL_NAME = "orbit/screen_brightness"
        private const val DEFAULT_BRIGHTNESS = 0.5f
        private const val MIN_BRIGHTNESS = 0.01f
    }
}
