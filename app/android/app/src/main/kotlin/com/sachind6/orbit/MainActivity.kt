package com.sachind6.orbit

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.Collections
import java.util.UUID
import java.util.WeakHashMap

class MainActivity : FlutterActivity() {
    private var shareChannel: MethodChannel? = null
    private var pickerBridge: DocumentPickerBridge? = null
    private var updateBridge: UpdateBridge? = null
    private var shareChannelReady = false
    private val pendingShares = mutableListOf<Map<String, String>>()
    private val handledIntents: MutableSet<Intent> =
        Collections.newSetFromMap(WeakHashMap<Intent, Boolean>())
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Thread { cleanupStaleCache() }.start()
        handleShareIntent(intent)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        val cached = cache.get(ENGINE_ID)
        if (cached != null) return cached
        val engine = FlutterEngine(context.applicationContext)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
        )
        cache.put(ENGINE_ID, engine)
        return engine
    }

    // Keep the Dart isolate and transfer queue alive when the activity is
    // finished or swiped away. The foreground service keeps the process
    // alive while uploads run; the same cached engine is reattached on reopen.
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (pickerBridge?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        pickerBridge?.dispose()
        pickerBridge = null
        updateBridge?.dispose()
        updateBridge = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pickerBridge?.dispose()
        pickerBridge = DocumentPickerBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        updateBridge?.dispose()
        updateBridge = UpdateBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        )
        shareChannel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getPendingShares") {
                shareChannelReady = true
                val drained = pendingShares.toList()
                pendingShares.clear()
                result.success(drained)
            } else if (call.method == "openUrl") {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.success(false)
                } else {
                    result.success(openAllowlistedUrl(url))
                }
            } else {
                result.notImplemented()
            }
        }
    }

    private fun openAllowlistedUrl(url: String): Boolean {
        val uri = try {
            Uri.parse(url)
        } catch (_: Exception) {
            return false
        }
        if (!uri.scheme.equals("https", ignoreCase = true)) return false
        val host = uri.host?.lowercase() ?: return false
        if (host !in ALLOWED_OPEN_URL_HOSTS) return false
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun cleanupStaleCache() {
        try {
            val cutoff = System.currentTimeMillis() - STALE_CACHE_MILLIS
            for (name in STALE_CACHE_DIRS) {
                val files = File(cacheDir, name).listFiles() ?: continue
                for (file in files) {
                    if (file.isFile && file.lastModified() < cutoff) {
                        file.delete()
                    }
                }
            }
            // Legacy PDF previews were written directly into the cache dir.
            val rootFiles = cacheDir.listFiles() ?: return
            for (file in rootFiles) {
                if (file.isFile &&
                    file.name.endsWith(".pdf", ignoreCase = true) &&
                    file.lastModified() < cutoff
                ) {
                    file.delete()
                }
            }
        } catch (_: Exception) {
            // Cache cleanup is best effort and must never block startup.
        }
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent == null) return
        if (!handledIntents.add(intent)) return
        val uris = streamUris(intent)
        if (uris.isEmpty()) return
        Thread {
            val payload = copySharedFiles(uris)
            mainHandler.post { deliver(payload) }
        }.start()
    }

    private fun deliver(payload: List<Map<String, String>>) {
        if (payload.isEmpty()) return
        val channel = shareChannel
        if (channel == null || !shareChannelReady) {
            pendingShares.addAll(payload)
            return
        }
        channel.invokeMethod(
            "onSharedFiles",
            payload,
            object : MethodChannel.Result {
                override fun success(result: Any?) = Unit

                override fun error(
                    errorCode: String,
                    errorMessage: String?,
                    errorDetails: Any?,
                ) {
                    pendingShares.addAll(payload)
                }

                override fun notImplemented() {
                    pendingShares.addAll(payload)
                }
            },
        )
    }

    private fun streamUris(intent: Intent): List<Uri> {
        return when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(singleStreamUri(intent))
            Intent.ACTION_SEND_MULTIPLE -> multipleStreamUris(intent)
            else -> emptyList()
        }
    }

    private fun singleStreamUri(intent: Intent): Uri? {
        return if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        }
    }

    private fun multipleStreamUris(intent: Intent): List<Uri> {
        val uris: ArrayList<Uri>? = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }
        return uris?.toList() ?: emptyList()
    }

    private fun copySharedFiles(uris: List<Uri>): List<Map<String, String>> {
        val dir = File(cacheDir, "shared")
        if (!dir.exists()) dir.mkdirs()
        var acceptedBytes = 0L
        val results = mutableListOf<Map<String, String>>()
        for (uri in uris) {
            val (displayName, knownSize) = queryMetadata(uri)
            if (knownSize != null && knownSize >= 0 &&
                knownSize > MAX_TOTAL_BYTES - acceptedBytes
            ) {
                continue
            }
            val name = displayNameFor(displayName, uri)
            val dest = File(dir, "${UUID.randomUUID()}-${sanitize(name)}")
            var copied = 0L
            var failed = false
            try {
                val input = contentResolver.openInputStream(uri)
                if (input == null) {
                    failed = true
                } else {
                    input.use { stream ->
                        FileOutputStream(dest).use { out ->
                            val buffer = ByteArray(64 * 1024)
                            while (true) {
                                val read = stream.read(buffer)
                                if (read < 0) break
                                if (read > MAX_TOTAL_BYTES - acceptedBytes - copied) {
                                    failed = true
                                    break
                                }
                                out.write(buffer, 0, read)
                                copied += read
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                failed = true
            }
            if (failed || !dest.exists()) {
                dest.delete()
                continue
            }
            acceptedBytes += copied
            results.add(mapOf("path" to dest.absolutePath, "name" to name))
        }
        return results
    }

    private fun queryMetadata(uri: Uri): Pair<String?, Long?> {
        var name: String? = null
        var size: Long? = null
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIndex >= 0 && !cursor.isNull(nameIndex)) {
                        name = cursor.getString(nameIndex)
                    }
                    val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                        size = cursor.getLong(sizeIndex)
                    }
                }
            }
        } catch (e: Exception) {
            // Fall back to the uri name and the copy-time byte guard.
        }
        return Pair(name, size)
    }

    private fun displayNameFor(displayName: String?, uri: Uri): String {
        val candidate = displayName?.trim()?.takeIf { it.isNotEmpty() }
            ?: uri.lastPathSegment?.trim()?.takeIf { it.isNotEmpty() }
            ?: "shared-file"
        return candidate.replace('\\', '/').substringAfterLast('/').ifBlank {
            "shared-file"
        }
    }

    private fun sanitize(name: String): String {
        val cleaned = name.map { char ->
            if (char == '/' || char == '\\' || char.code < 0x20) '_' else char
        }.joinToString("")
        val trimmed = cleaned.trim().trim('.', ' ')
        return (trimmed.ifBlank { "shared-file" }).take(120)
    }

    companion object {
        private const val CHANNEL_NAME = "orbit/share_inbox"
        private const val ENGINE_ID = "orbit-main-engine"
        private val MAX_TOTAL_BYTES = 4L * 1024 * 1024 * 1024
        private const val STALE_CACHE_MILLIS = 24L * 60L * 60L * 1000L
        private val STALE_CACHE_DIRS = listOf("shared", "picked")
        private val ALLOWED_OPEN_URL_HOSTS = setOf("my.telegram.org")
    }
}
