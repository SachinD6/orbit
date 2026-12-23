package com.sachind6.orbit

import android.app.Activity
import android.app.KeyguardManager
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Native side of the in-app lock: biometric / device credential prompt and
/// FLAG_SECURE for screenshots and the recents preview.
class AppLockBridge(
    activity: Activity,
    messenger: BinaryMessenger,
) {
    private val appContext = activity.applicationContext
    private val prefs: SharedPreferences =
        appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    @Volatile
    private var host: Activity? = activity
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingResult: MethodChannel.Result? = null
    private var cancellationSignal: CancellationSignal? = null

    init {
        desiredSecureFlag = prefs.getBoolean(PREF_SECURE_FLAG, desiredSecureFlag)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isDeviceSecure" -> result.success(isDeviceSecure())
                "authenticate" -> authenticate(call, result)
                "setSecureFlag" -> setSecureFlag(call, result)
                "getSecureFlag" -> result.success(desiredSecureFlag)
                "copySensitive" -> copySensitive(call, result)
                else -> result.notImplemented()
            }
        }
        applySecureFlag(activity, desiredSecureFlag)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        cancellationSignal?.cancel()
        cancellationSignal = null
        completePending(false)
        host = null
    }

    fun onResume() {
        val current = host ?: return
        applySecureFlag(current, desiredSecureFlag)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != CONFIRM_CREDENTIAL_REQUEST_CODE) return false
        completePending(resultCode == Activity.RESULT_OK)
        return true
    }

    private fun isDeviceSecure(): Boolean {
        return try {
            val keyguard =
                appContext.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            if (keyguard == null) {
                false
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                keyguard.isDeviceSecure
            } else {
                @Suppress("DEPRECATION")
                keyguard.isKeyguardSecure
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun authenticate(call: MethodCall, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.success(false)
            return
        }
        val current = host
        if (current == null || !isDeviceSecure()) {
            result.success(false)
            return
        }
        val title = call.argument<String>("title")?.takeIf { it.isNotBlank() }
            ?: "Unlock Orbit"
        val subtitle = call.argument<String>("subtitle")?.takeIf { it.isNotBlank() }
        val description = call.argument<String>("description")?.takeIf { it.isNotBlank() }
        pendingResult = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            authenticateWithBiometricPrompt(current, title, subtitle, description)
        ) {
            return
        }
        startConfirmCredential(current, title, description ?: subtitle)
    }

    private fun authenticateWithBiometricPrompt(
        activity: Activity,
        title: String,
        subtitle: String?,
        description: String?,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        ) {
            return false
        }
        return try {
            val builder = BiometricPrompt.Builder(activity).setTitle(title)
            if (subtitle != null) builder.setSubtitle(subtitle)
            if (description != null) builder.setDescription(description)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val authenticators = if (canAuthenticateStrong(activity)) {
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                } else {
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                }
                builder.setAllowedAuthenticators(authenticators)
            } else {
                @Suppress("DEPRECATION")
                builder.setDeviceCredentialAllowed(true)
            }
            val prompt = builder.build()
            val signal = CancellationSignal()
            cancellationSignal = signal
            prompt.authenticate(
                signal,
                activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        authenticationResult: BiometricPrompt.AuthenticationResult?,
                    ) {
                        completePending(true)
                    }

                    override fun onAuthenticationError(
                        errorCode: Int,
                        errString: CharSequence?,
                    ) {
                        completePending(false)
                    }
                },
            )
            true
        } catch (_: Exception) {
            cancellationSignal = null
            false
        }
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun canAuthenticateStrong(activity: Activity): Boolean {
        return try {
            val manager = activity.getSystemService(BiometricManager::class.java)
            val strong = BiometricManager.Authenticators.BIOMETRIC_STRONG
            manager?.canAuthenticate(strong) == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    private fun startConfirmCredential(
        activity: Activity,
        title: String,
        description: String?,
    ) {
        val intent = try {
            val keyguard =
                appContext.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            keyguard?.createConfirmDeviceCredentialIntent(title, description)
        } catch (_: Exception) {
            null
        }
        if (intent == null) {
            completePending(false)
            return
        }
        try {
            activity.startActivityForResult(intent, CONFIRM_CREDENTIAL_REQUEST_CODE)
        } catch (_: Exception) {
            completePending(false)
        }
    }

    private fun completePending(success: Boolean) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { completePending(success) }
            return
        }
        val result = pendingResult ?: return
        pendingResult = null
        cancellationSignal = null
        try {
            result.success(success)
        } catch (_: Exception) {
            // The Flutter engine may already be detached.
        }
    }

    private fun setSecureFlag(call: MethodCall, result: MethodChannel.Result) {
        val enabled = call.argument<Boolean>("enabled")
        if (enabled == null) {
            result.success(false)
            return
        }
        desiredSecureFlag = enabled
        prefs.edit().putBoolean(PREF_SECURE_FLAG, enabled).apply()
        val current = host
        if (current == null) {
            result.success(true)
            return
        }
        result.success(applySecureFlag(current, enabled))
    }

    private fun copySensitive(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")
        if (text.isNullOrEmpty()) {
            result.error("bad_args", "Missing text.", null)
            return
        }
        try {
            val clipboard =
                appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            if (clipboard == null) {
                result.error("clipboard_failed", "Clipboard unavailable.", null)
                return
            }
            val clip = ClipData.newPlainText("orbit-secret", text)
            val extras = PersistableBundle().apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                } else {
                    putBoolean(LEGACY_EXTRA_IS_SENSITIVE, true)
                }
            }
            clip.description.extras = extras
            clipboard.setPrimaryClip(clip)
            scheduleClipboardClear(appContext, text)
            result.success(true)
        } catch (_: Exception) {
            result.error("clipboard_failed", "Could not copy to clipboard.", null)
        }
    }

    private fun applySecureFlag(activity: Activity, enabled: Boolean): Boolean {
        return try {
            if (enabled) {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        private const val CHANNEL_NAME = "orbit/app_lock"
        private const val CONFIRM_CREDENTIAL_REQUEST_CODE = 0x0A12
        private const val PREFS_NAME = "orbit_lock_ui"
        private const val PREF_SECURE_FLAG = "secure_flag"
        private const val LEGACY_EXTRA_IS_SENSITIVE =
            "android.content.extra.IS_SENSITIVE"
        private const val CLIPBOARD_CLEAR_DELAY_MS = 60_000L

        @Volatile
        private var desiredSecureFlag = false

        private val clipClearHandler = Handler(Looper.getMainLooper())
        private var pendingClipClear: Runnable? = null

        private fun scheduleClipboardClear(context: Context, expectedText: String) {
            val appCtx = context.applicationContext
            pendingClipClear?.let { clipClearHandler.removeCallbacks(it) }
            val task = Runnable {
                clearClipboardIfMatches(appCtx, expectedText)
                pendingClipClear = null
            }
            pendingClipClear = task
            clipClearHandler.postDelayed(task, CLIPBOARD_CLEAR_DELAY_MS)
        }

        private fun clearClipboardIfMatches(context: Context, expectedText: String) {
            try {
                val clipboard =
                    context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                        ?: return
                val clip = clipboard.primaryClip ?: return
                if (clip.itemCount <= 0) return
                val current = clip.getItemAt(0).text?.toString() ?: return
                if (current != expectedText) return
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    clipboard.clearPrimaryClip()
                } else {
                    clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
                }
            } catch (_: Exception) {
                // Clipboard cleanup is best effort.
            }
        }
    }
}
