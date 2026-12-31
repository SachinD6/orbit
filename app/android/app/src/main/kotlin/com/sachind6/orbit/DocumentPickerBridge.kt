package com.sachind6.orbit

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/// Storage Access Framework picker that streams the chosen document straight
/// into Orbit's staging file with a 1 MiB buffer and one fused HMAC-SHA256
/// pass. The stock file_picker plugin copies through an 8 KiB buffer with an
/// fsync and no hash or progress, which adds minutes on multi-gigabyte files.
class DocumentPickerBridge(
    activity: Activity,
    messenger: BinaryMessenger,
) {
    private val appContext = activity.applicationContext
    @Volatile
    private var host: Activity? = activity
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPick: MethodChannel.Result? = null
    private var pendingDirectory: MethodChannel.Result? = null
    private val folderRoots by lazy {
        appContext.getSharedPreferences("orbit_device_folders", Context.MODE_PRIVATE)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickFiles" -> openPicker(result)
                "pickDirectory" -> openDirectoryPicker(result)
                "scanDirectory" -> scanDirectory(call, result)
                "stageUri" -> stageUri(call, result)
                "cancelStage" -> cancelStage(call, result)
                "releaseUri" -> releaseUri(call, result)
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        host = null
        pendingPick?.let { result ->
            pendingPick = null
            result.error("closed", "Picker closed", null)
        }
        pendingDirectory?.let { result ->
            pendingDirectory = null
            result.error("closed", "Picker closed", null)
        }
        // Keep the shared companion workerExecutor alive across Activity
        // destruction because shouldDestroyEngineWithHost() == false keeps
        // TransferQueue and active staging jobs running.
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_CODE_TREE) {
            val result = pendingDirectory ?: return true
            pendingDirectory = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                result.success(null)
                return true
            }
            try {
                appContext.contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: SecurityException) {
                // Some providers do not support persistable grants.
            }
            val path = displayPathForTree(uri) ?: uri.toString()
            folderRoots.edit().putString(path, uri.toString()).apply()
            result.success(mapOf("uri" to uri.toString(), "path" to path))
            return true
        }
        if (requestCode != REQUEST_CODE) return false
        val result = pendingPick ?: return true
        pendingPick = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Map<String, Any?>>())
            return true
        }
        val uris = mutableListOf<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (index in 0 until clip.itemCount) {
                clip.getItemAt(index).uri?.let { uris.add(it) }
            }
        } else {
            data.data?.let { uris.add(it) }
        }
        if (uris.isEmpty()) {
            result.success(emptyList<Map<String, Any?>>())
            return true
        }
        try {
            workerExecutor.execute {
                val items = mutableListOf<Map<String, Any?>>()
                for (uri in uris) {
                    try {
                        appContext.contentResolver.takePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: SecurityException) {
                        // Some providers do not grant persistable access. The
                        // immediate copy still works while this process lives.
                    }
                    val (rawName, size) = queryMetadata(uri)
                    val name = displayName(rawName, uri)
                    if (size != null && size >= 0) {
                        items.add(
                            mapOf(
                                "uri" to uri.toString(),
                                "name" to name,
                                "size" to size,
                            ),
                        )
                    } else {
                        // Rare providers omit SIZE. Copy once here so the queue can
                        // still show the file and measure the real byte count.
                        val dest = File(
                            File(appContext.cacheDir, "picked").apply { mkdirs() },
                            "${UUID.randomUUID()}-${sanitize(name)}",
                        )
                        try {
                            val copied = copyWithoutHash(uri, dest)
                            items.add(
                                mapOf(
                                    "uri" to uri.toString(),
                                    "name" to name,
                                    "size" to copied,
                                    "path" to dest.absolutePath,
                                ),
                            )
                        } catch (_: Exception) {
                            dest.delete()
                            releasePermission(uri.toString())
                        }
                    }
                }
                if (items.isEmpty() && uris.isNotEmpty()) {
                    mainHandler.post {
                        result.error(
                            "unreadable_uri",
                            "Could not read the selected file from that storage provider.",
                            null,
                        )
                    }
                } else {
                    mainHandler.post { result.success(items) }
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("closed", "Picker closed", null)
        }
        return true
    }

    private fun openDirectoryPicker(result: MethodChannel.Result) {
        if (pendingDirectory != null) {
            result.error("busy", "A folder picker is already open.", null)
            return
        }
        val current = host
        if (current == null) {
            result.error("closed", "Picker is not attached.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
            putExtra("android.provider.extra.SHOW_ADVANCED", true)
            putExtra("android.content.extra.SHOW_ADVANCED", true)
        }
        pendingDirectory = result
        try {
            current.startActivityForResult(intent, REQUEST_CODE_TREE)
        } catch (error: Exception) {
            pendingDirectory = null
            result.error("picker_failed", error.message, null)
        }
    }

    private fun displayPathForTree(treeUri: Uri): String? {
        return try {
            val docId = DocumentsContract.getTreeDocumentId(treeUri)
            val separator = docId.indexOf(':')
            if (separator < 0) return null
            val volume = docId.substring(0, separator)
            val relative = docId.substring(separator + 1).trim('/')
            val root = if (volume.equals("primary", ignoreCase = true)) {
                "/storage/emulated/0"
            } else {
                "/storage/$volume"
            }
            if (relative.isEmpty()) root else "$root/$relative"
        } catch (_: Exception) {
            null
        }
    }

    private fun scanDirectory(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.success(null)
            return
        }
        val uriText = folderRoots.getString(path, null)
        if (uriText == null) {
            result.success(null)
            return
        }
        try {
            workerExecutor.execute {
                val entries = mutableListOf<Map<String, Any?>>()
                try {
                    val treeUri = Uri.parse(uriText)
                    val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
                    collectTreeFiles(
                        treeUri,
                        rootDocId,
                        path.trimEnd('/'),
                        0,
                        entries,
                    )
                    mainHandler.post { result.success(entries) }
                } catch (error: Exception) {
                    mainHandler.post {
                        result.error(
                            "scan_failed",
                            error.message ?: "Could not read the selected folder.",
                            null,
                        )
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("closed", "Picker closed", null)
        }
    }

    private fun collectTreeFiles(
        treeUri: Uri,
        parentDocId: String,
        parentPath: String,
        depth: Int,
        out: MutableList<Map<String, Any?>>,
    ) {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri,
            parentDocId,
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val cursor = try {
            appContext.contentResolver.query(childrenUri, projection, null, null, null)
        } catch (_: Exception) {
            null
        } ?: return
        cursor.use { rows ->
            while (rows.moveToNext()) {
                val docId = rows.getString(0) ?: continue
                val name = displayName(rows.getString(1), treeUri)
                val mime = rows.getString(2)
                val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                val childPath = "$parentPath/$name"
                if (isDir) {
                    if (depth < MAX_SCAN_DEPTH) {
                        collectTreeFiles(
                            treeUri,
                            docId,
                            childPath,
                            depth + 1,
                            out,
                        )
                    }
                    continue
                }
                val childUri = DocumentsContract.buildDocumentUriUsingTree(
                    treeUri,
                    docId,
                )
                var size: Long? = if (rows.isNull(3)) null else rows.getLong(3)
                if (size == null || size < 0) {
                    size = queryMetadata(childUri).second
                }
                if (size == null || size < 0) continue
                val modified = if (rows.isNull(4)) 0L else rows.getLong(4)
                out.add(
                    mapOf(
                        "uri" to childUri.toString(),
                        "path" to childPath,
                        "size" to size,
                        "modifiedMillis" to modified,
                    ),
                )
            }
        }
    }

    private fun openPicker(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "A file picker is already open.", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            putExtra(Intent.EXTRA_LOCAL_ONLY, false)
            // Surface removable SD card and external storage roots in
            // Android's document picker where devices hide them by default.
            putExtra("android.provider.extra.SHOW_ADVANCED", true)
            putExtra("android.content.extra.SHOW_ADVANCED", true)
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
        }
        try {
            val current = host
            if (current == null) {
                pendingPick = null
                result.error("closed", "Picker is not attached.", null)
                return
            }
            current.startActivityForResult(intent, REQUEST_CODE)
        } catch (error: Exception) {
            pendingPick = null
            result.error("picker_failed", error.message, null)
        }
    }

    private fun stageUri(call: MethodCall, result: MethodChannel.Result) {
        val uriText = call.argument<String>("uri")
        val destinationPath = call.argument<String>("dest")
        val jobId = call.argument<String>("jobId")
        val hashKey = call.argument<ByteArray>("hashKey")
        if (uriText == null || destinationPath == null || jobId == null ||
            hashKey == null
        ) {
            result.error("bad_args", "Missing staging arguments.", null)
            return
        }
        val uri = try {
            Uri.parse(uriText)
        } catch (_: Exception) {
            null
        }
        if (uri == null || !uri.scheme.equals(ContentResolver.SCHEME_CONTENT, ignoreCase = true)) {
            result.error("bad_uri", "Only content URIs are supported.", null)
            return
        }
        val destination = try {
            File(destinationPath).canonicalFile
        } catch (_: IOException) {
            result.error("bad_dest", "Staging path is outside app storage.", null)
            return
        }
        if (!isAllowedDestination(destination)) {
            result.error("bad_dest", "Staging path is outside app storage.", null)
            return
        }
        val cancel = AtomicBoolean(false)
        cancelFlags[jobId] = cancel
        jobUris[jobId] = uriText
        try {
            workerExecutor.execute {
                try {
                    destination.parentFile?.mkdirs()
                    if (!isAllowedDestination(destination)) {
                        throw IOException("Staging path is outside app storage.")
                    }
                    val mac = Mac.getInstance("HmacSHA256")
                    mac.init(SecretKeySpec(hashKey, "HmacSHA256"))
                    val input = openDocumentStream(uri)
                        ?: throw IOException("Cannot open the selected file.")
                    var copied = 0L
                    var lastProgress = 0L
                    input.use { stream ->
                        FileOutputStream(destination).use { output ->
                            val buffer = ByteArray(BUFFER_BYTES)
                            while (true) {
                                if (cancel.get()) {
                                    destination.delete()
                                    mainHandler.post {
                                        result.error("cancelled", "Copy cancelled.", null)
                                    }
                                    return@execute
                                }
                                val read = stream.read(buffer)
                                if (read < 0) break
                                output.write(buffer, 0, read)
                                mac.update(buffer, 0, read)
                                copied += read
                                val now = System.currentTimeMillis()
                                if (now - lastProgress >= PROGRESS_MS) {
                                    lastProgress = now
                                    val progressArgs = mapOf(
                                        "jobId" to jobId,
                                        "bytes" to copied,
                                    )
                                    mainHandler.post {
                                        channel.invokeMethod("onStageProgress", progressArgs)
                                    }
                                }
                            }
                            output.flush()
                        }
                    }
                    if (destination.length() != copied) {
                        throw IOException("Short staging write.")
                    }
                    val digest = mac.doFinal()
                    val hash = buildString(digest.size * 2) {
                        for (byte in digest) {
                            append(String.format("%02x", byte.toInt() and 0xff))
                        }
                    }
                    val payload = mapOf("bytes" to copied, "hash" to hash)
                    mainHandler.post { result.success(payload) }
                } catch (error: Exception) {
                    destination.delete()
                    mainHandler.post {
                        result.error("stage_failed", error.message ?: "Copy failed.", null)
                    }
                } finally {
                    releasePermission(uriText)
                    cancelFlags.remove(jobId)
                    jobUris.remove(jobId)
                }
            }
        } catch (_: RejectedExecutionException) {
            releasePermission(uriText)
            cancelFlags.remove(jobId)
            jobUris.remove(jobId)
            result.error("closed", "Picker closed", null)
        }
    }

    private fun cancelStage(call: MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        if (jobId != null) {
            cancelFlags[jobId]?.set(true)
            jobUris[jobId]?.let { releasePermission(it) }
        }
        result.success(true)
    }

    private fun releaseUri(call: MethodCall, result: MethodChannel.Result) {
        val uriText = call.argument<String>("uri")
        if (!uriText.isNullOrBlank()) releasePermission(uriText)
        result.success(true)
    }

    private fun isAllowedDestination(file: File): Boolean {
        val destination = try {
            file.canonicalFile
        } catch (_: IOException) {
            return false
        }
        return isInside(destination, appContext.filesDir) ||
            isInside(destination, appContext.cacheDir)
    }

    private fun isInside(file: File, root: File): Boolean {
        val canonicalRoot = try {
            root.canonicalFile
        } catch (_: IOException) {
            return false
        }
        return file.path.startsWith(canonicalRoot.path + File.separator)
    }

    private fun releasePermission(uriText: String) {
        try {
            appContext.contentResolver.releasePersistableUriPermission(
                Uri.parse(uriText),
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
        } catch (_: Exception) {
            // The picker may not have granted persistable access.
        }
    }

    private fun openDocumentStream(uri: Uri): InputStream? {
        val resolver = appContext.contentResolver
        try {
            resolver.openInputStream(uri)?.let { return it }
        } catch (_: Exception) {
            // Fall through to openAssetFileDescriptor for SD card and SAF
            // providers that do not expose a plain input stream.
        }
        return try {
            resolver.openAssetFileDescriptor(uri, "r")?.createInputStream()
        } catch (_: Exception) {
            null
        }
    }

    private fun copyWithoutHash(uri: Uri, dest: File): Long {
        val input = openDocumentStream(uri)
            ?: throw IOException("Cannot open the selected file.")
        var copied = 0L
        input.use { stream ->
            FileOutputStream(dest).use { output ->
                val buffer = ByteArray(BUFFER_BYTES)
                while (true) {
                    val read = stream.read(buffer)
                    if (read < 0) break
                    copied += read
                    if (copied > MAX_SINGLE_BYTES) {
                        throw IOException("That file is too large.")
                    }
                    output.write(buffer, 0, read)
                }
                output.flush()
            }
        }
        return copied
    }

    private fun queryMetadata(uri: Uri): Pair<String?, Long?> {
        var name: String? = null
        var size: Long? = null
        val projection = arrayOf(
            OpenableColumns.DISPLAY_NAME,
            OpenableColumns.SIZE,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_SIZE,
        )
        try {
            appContext.contentResolver.query(
                uri,
                projection,
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        .takeIf { it >= 0 && !cursor.isNull(it) }
                        ?: cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                    if (nameIndex >= 0 && !cursor.isNull(nameIndex)) {
                        name = cursor.getString(nameIndex)
                    }
                    val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                        .takeIf { it >= 0 && !cursor.isNull(it) }
                        ?: cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                    if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                        size = cursor.getLong(sizeIndex)
                    }
                }
            }
        } catch (_: Exception) {
            // Retry with OpenableColumns only for providers that reject
            // DocumentsContract columns in the projection.
            try {
                appContext.contentResolver.query(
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
            } catch (_: Exception) {
                // Handled by the caller as an unknown size.
            }
        }
        return Pair(name, size)
    }

    private fun displayName(rawName: String?, uri: Uri): String {
        val candidate = rawName?.trim()?.takeIf { it.isNotEmpty() }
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
        private const val CHANNEL_NAME = "orbit/picker"
        private const val REQUEST_CODE = 0x0A11
        private const val REQUEST_CODE_TREE = 0x0A13
        private const val MAX_SCAN_DEPTH = 3
        private const val BUFFER_BYTES = 1024 * 1024
        private const val PROGRESS_MS = 150L
        private const val MAX_WORKERS = 3
        private const val MAX_SINGLE_BYTES = 4L * 1024 * 1024 * 1024

        // Shared across recreated activities so cancel still reaches a copy
        // thread that started before the activity was destroyed, and
        // destroying MainActivity does not shut down active background jobs.
        private val workerExecutor = Executors.newFixedThreadPool(MAX_WORKERS) { runnable ->
            Thread(runnable, "orbit-picker").apply { isDaemon = true }
        }
        private val cancelFlags = ConcurrentHashMap<String, AtomicBoolean>()
        private val jobUris = ConcurrentHashMap<String, String>()
    }
}
