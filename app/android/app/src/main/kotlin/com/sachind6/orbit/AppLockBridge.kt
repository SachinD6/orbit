package com.sachind6.orbit

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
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
    @Volatile
    private var host: Activity? = activity
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingResult: MethodChannel.Result? = null
    private var cancellationSignal: CancellationSignal? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isDeviceSecure" -> result.success(isDeviceSecure())
                "authenticate" -> authenticate(call, result)
                "setSecureFlag" -> setSecureFlag(call, result)
                "getSecureFlag" -> result.success(desiredSecureFlag)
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
                builder.setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                )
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
        val current = host
        if (current == null) {
            result.success(true)
            return
        }
        result.success(applySecureFlag(current, enabled))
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

        @Volatile
        private var desiredSecureFlag = false
    }
}
