package com.sachind6.orbit

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Native side of the in-app updater. Exposes the installed version, checks
/// the unknown-sources install permission, and hands a downloaded APK to the
/// Android package installer through a read-only FileProvider URI.
class UpdateBridge(
    activity: Activity,
    messenger: BinaryMessenger,
) {
    private val appContext = activity.applicationContext
    @Volatile
    private var host: Activity? = activity
    private val channel = MethodChannel(messenger, CHANNEL_NAME)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getVersionName" -> result.success(versionName())
                "canInstallPackages" -> result.success(canInstallPackages())
                "openInstallPermissionSettings" ->
                    result.success(openInstallPermissionSettings())
                "installApk" -> installApk(call.argument<String>("path"), result)
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        host = null
    }

    private fun versionName(): String {
        return try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.packageManager.getPackageInfo(
                    appContext.packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                appContext.packageManager.getPackageInfo(appContext.packageName, 0)
            }
            info.versionName ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun canInstallPackages(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            appContext.packageManager.canRequestPackageInstalls()
        } catch (_: Exception) {
            false
        }
    }

    private fun openInstallPermissionSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${appContext.packageName}"),
            )
            val activity = host
            if (activity != null) {
                activity.startActivity(intent)
            } else {
                appContext.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun installApk(path: String?, result: MethodChannel.Result) {
        if (path.isNullOrBlank()) {
            result.error("bad_args", "Missing APK path.", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !appContext.packageManager.canRequestPackageInstalls()
        ) {
            result.error(
                "permission_required",
                "Install unknown apps permission is required.",
                null,
            )
            return
        }
        val file = File(path)
        val updatesRoot = File(appContext.cacheDir, UPDATES_DIR)
        try {
            val canonicalRoot = updatesRoot.canonicalPath + File.separator
            val canonicalFile = file.canonicalPath
            if (!canonicalFile.startsWith(canonicalRoot) ||
                !canonicalFile.endsWith(".apk", ignoreCase = true) ||
                !file.isFile
            ) {
                result.error("bad_path", "Update file is not a downloaded APK.", null)
                return
            }
            val uri = FileProvider.getUriForFile(
                appContext,
                "${appContext.packageName}.updates",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, APK_MIME_TYPE)
                clipData = ClipData.newRawUri("apk", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val activity = host
            if (activity != null) {
                activity.startActivity(intent)
            } else {
                appContext.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.error("no_installer", "No package installer found.", null)
        } catch (error: Exception) {
            result.error("install_failed", error.message, null)
        }
    }

    companion object {
        private const val CHANNEL_NAME = "orbit/updater"
        private const val APK_MIME_TYPE = "application/vnd.android.package-archive"
        private const val UPDATES_DIR = "updates"
    }
}
