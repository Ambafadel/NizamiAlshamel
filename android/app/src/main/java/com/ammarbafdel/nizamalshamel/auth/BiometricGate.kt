package com.ammarbafdel.nizamalshamel.auth

import android.content.Context
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * بوابة البصمة لنظام «النظام المتكامل».
 * تُفتح الجلسة المحلية فقط؛ لا تمنح صلاحية خادمية بلا OTP حديث
 * (انظر lib/features/auth/login_page.dart).
 */
class BiometricGate {
    companion object {
        private const val CHANNEL = "nizam/biometric"

        fun register(engine: FlutterEngine, activity: FlutterFragmentActivity) {
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "authenticate" -> authenticate(activity, result)
                        else -> result.notImplemented()
                    }
                }
        }

        private fun authenticate(activity: FragmentActivity, result: MethodChannel.Result) {
            val manager = BiometricManager.from(activity)
            val authenticators = BiometricManager.Authenticators.BIOMETRIC_STRONG
            when (manager.canAuthenticate(authenticators)) {
                BiometricManager.BIOMETRIC_SUCCESS -> Unit
                else -> {
                    result.success(false)
                    return
                }
            }

            val executor = ContextCompat.getMainExecutor(activity)
            val prompt = BiometricPrompt(
                activity,
                executor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        authResult: BiometricPrompt.AuthenticationResult
                    ) {
                        result.success(true)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        result.success(false)
                    }

                    override fun onAuthenticationFailed() {
                        // لا تُغلق المحادثة عند محاولة فاشلة واحدة.
                    }
                }
            )

            val info = BiometricPrompt.PromptInfo.Builder()
                .setTitle("النظام المتكامل")
                .setSubtitle("التحقق بالبصمة لفتح الجلسة")
                .setNegativeButtonText("إلغاء")
                .setAllowedAuthenticators(authenticators)
                .build()
            prompt.authenticate(info)
        }
    }
}
