package com.sachind6.orbit

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadFactory
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.roundToInt

/// Native side of media thumbnails: one video frame or embedded audio
/// artwork pulled over Orbit's loopback stream, returned as a bounded JPEG.
class ThumbnailBridge(
    messenger: BinaryMessenger,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    @Volatile
    private var disposed = false
    private val executor = ThreadPoolExecutor(
        MAX_WORKERS,
        MAX_WORKERS,
        30L,
        TimeUnit.SECONDS,
        ArrayBlockingQueue(MAX_QUEUE),
        ThreadFactory { runnable ->
            Thread(runnable, "orbit-thumbnail").apply { isDaemon = true }
        },
    )

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "videoThumbnail" -> handleExtract(call, result, video = true)
                "audioArtwork" -> handleExtract(call, result, video = false)
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        executor.shutdownNow()
    }

    private fun handleExtract(
        call: MethodCall,
        result: MethodChannel.Result,
        video: Boolean,
    ) {
        if (disposed) {
            result.success(null)
            return
        }
        val url = validateUrl(call.argument<String>("url"))
        if (url == null) {
            result.error(
                "bad_url",
                "Thumbnail source must be a loopback stream URL.",
                null,
            )
            return
        }
        val completed = AtomicBoolean(false)
        val timeout = Runnable {
            if (completed.compareAndSet(false, true)) {
                result.success(null)
            }
        }
        mainHandler.postDelayed(timeout, TIMEOUT_MS)
        try {
            executor.execute {
                var payload: Map<String, Any>? = null
                try {
                    payload = if (video) extractVideo(url) else extractArtwork(url)
                } catch (_: Exception) {
                    payload = null
                } catch (_: OutOfMemoryError) {
                    payload = null
                } finally {
                    mainHandler.post {
                        mainHandler.removeCallbacks(timeout)
                        if (completed.compareAndSet(false, true)) {
                            result.success(payload)
                        }
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            mainHandler.removeCallbacks(timeout)
            if (completed.compareAndSet(false, true)) {
                result.success(null)
            }
        }
    }

    private fun validateUrl(raw: String?): String? {
        if (raw.isNullOrBlank() || raw.length > MAX_URL_LENGTH) return null
        for (char in raw) {
            if (char.code <= 0x20 || char.code == 0x7f) return null
        }
        val uri = try {
            Uri.parse(raw)
        } catch (_: Exception) {
            return null
        }
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme != "http" && scheme != "https") return null
        if (!uri.userInfo.isNullOrEmpty()) return null
        val host = uri.host?.lowercase() ?: return null
        val normalized = host.removePrefix("[").removeSuffix("]")
        return if (normalized in ALLOWED_HOSTS) raw else null
    }

    private fun extractVideo(url: String): Map<String, Any>? {
        val retriever = MediaMetadataRetriever()
        var source: Bitmap? = null
        try {
            retriever.setDataSource(url, emptyMap<String, String>())
            val durationMs = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_DURATION,
            )?.toLongOrNull() ?: 0L
            val targetUs = targetPositionUs(durationMs)
            var frame = if (targetUs > 0L) {
                retriever.getFrameAtTime(
                    targetUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                )
            } else {
                null
            }
            if (frame == null) {
                frame = retriever.getFrameAtTime(
                    0L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                )
            }
            if (frame == null) {
                frame = retriever.getFrameAtTime()
            }
            source = frame
            if (frame == null) return null
            val scaled = scaleBitmap(frame)
            try {
                return encodeThumbnail(scaled)
            } finally {
                if (scaled !== frame && !scaled.isRecycled) scaled.recycle()
            }
        } catch (_: Exception) {
            return null
        } catch (_: OutOfMemoryError) {
            return null
        } finally {
            source?.let { bitmap ->
                if (!bitmap.isRecycled) bitmap.recycle()
            }
            try {
                retriever.release()
            } catch (_: Exception) {
                // Some codec error paths release the retriever already.
            }
        }
    }

    private fun targetPositionUs(durationMs: Long): Long {
        if (durationMs <= 0L) return 0L
        val tenPercent = durationMs / 10
        val targetMs = minOf(
            1000L,
            if (tenPercent > 0L) tenPercent else 1L,
        )
        val clamped = targetMs.coerceAtMost(max(0L, durationMs - 1L))
        return clamped * 1000L
    }

    private fun extractArtwork(url: String): Map<String, Any>? {
        val retriever = MediaMetadataRetriever()
        var source: Bitmap? = null
        try {
            retriever.setDataSource(url, emptyMap<String, String>())
            val artwork = retriever.embeddedPicture ?: return null
            if (artwork.isEmpty() || artwork.size > MAX_ARTWORK_BYTES) return null
            val decoded = decodeBoundedBitmap(artwork) ?: return null
            source = decoded
            val scaled = scaleBitmap(decoded)
            try {
                return encodeThumbnail(scaled)
            } finally {
                if (scaled !== decoded && !scaled.isRecycled) scaled.recycle()
            }
        } catch (_: Exception) {
            return null
        } catch (_: OutOfMemoryError) {
            return null
        } finally {
            source?.let { bitmap ->
                if (!bitmap.isRecycled) bitmap.recycle()
            }
            try {
                retriever.release()
            } catch (_: Exception) {
                // Some codec error paths release the retriever already.
            }
        }
    }

    private fun decodeBoundedBitmap(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        if (bounds.outWidth > MAX_ARTWORK_DIMENSION ||
            bounds.outHeight > MAX_ARTWORK_DIMENSION
        ) {
            return null
        }
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / sample >
            MAX_DECODE_DIMENSION
        ) {
            sample *= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }

    private fun scaleBitmap(bitmap: Bitmap): Bitmap {
        val width = bitmap.width
        val height = bitmap.height
        if (width <= 0 || height <= 0) return bitmap
        val longest = max(width, height)
        if (longest <= MAX_DIMENSION) return bitmap
        val scale = MAX_DIMENSION.toDouble() / longest.toDouble()
        val targetWidth = max(1, (width * scale).roundToInt())
        val targetHeight = max(1, (height * scale).roundToInt())
        return Bitmap.createScaledBitmap(bitmap, targetWidth, targetHeight, true)
    }

    private fun encodeThumbnail(bitmap: Bitmap): Map<String, Any>? {
        val width = bitmap.width
        val height = bitmap.height
        if (width <= 0 || height <= 0) return null
        val stream = ByteArrayOutputStream()
        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, stream)) {
            return null
        }
        val jpeg = stream.toByteArray()
        if (jpeg.isEmpty() || jpeg.size > MAX_JPEG_BYTES) return null
        val color = averageColor(bitmap) ?: return null
        return mapOf(
            "jpeg" to jpeg,
            "color" to intArrayOf(color[0], color[1], color[2]),
        )
    }

    private fun averageColor(bitmap: Bitmap): IntArray? {
        val width = bitmap.width
        val height = bitmap.height
        val total = width * height
        if (width <= 0 || height <= 0 || total <= 0) return null
        val pixels = IntArray(total)
        bitmap.getPixels(pixels, 0, width, 0, 0, width, height)
        var red = 0L
        var green = 0L
        var blue = 0L
        var count = 0
        var index = 0
        while (index < total) {
            val pixel = pixels[index]
            red += (pixel shr 16) and 0xff
            green += (pixel shr 8) and 0xff
            blue += pixel and 0xff
            count++
            index += 16
        }
        if (count == 0) return null
        return intArrayOf(
            (red / count).toInt(),
            (green / count).toInt(),
            (blue / count).toInt(),
        )
    }

    companion object {
        private const val CHANNEL_NAME = "orbit/thumbnails"
        private const val MAX_URL_LENGTH = 2048
        private const val TIMEOUT_MS = 8000L
        private const val MAX_WORKERS = 2
        private const val MAX_QUEUE = 4
        private const val MAX_DIMENSION = 256
        private const val JPEG_QUALITY = 75
        private const val MAX_JPEG_BYTES = 512 * 1024
        private const val MAX_ARTWORK_BYTES = 4 * 1024 * 1024
        private const val MAX_ARTWORK_DIMENSION = 8192
        private const val MAX_DECODE_DIMENSION = 512
        private val ALLOWED_HOSTS = setOf("127.0.0.1", "localhost", "::1")
    }
}
