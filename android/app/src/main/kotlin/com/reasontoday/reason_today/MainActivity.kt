package com.reasontoday.reason_today

import android.content.Intent
import android.os.Build
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts Flutter and answers one question the speech plugin does not: can this
 * phone really transcribe [locale] without sending audio anywhere?
 */
class MainActivity : FlutterFragmentActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reason_today/on_device_speech")
            .setMethodCallHandler { call, result ->
                val locale = call.argument<String>("locale") ?: "en-IN"
                when (call.method) {
                    "support" -> support(locale, result)
                    "download" -> download(locale, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasOnDeviceRecognizer(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(this)

    private fun intentFor(locale: String) =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
        }

    private fun support(locale: String, result: MethodChannel.Result) {
        if (!hasOnDeviceRecognizer()) {
            result.success("unavailable")
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            querySupport(locale, result)
        } else {
            // Android 12 has an on-device recogniser but cannot list languages.
            result.success("unknown")
        }
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun querySupport(locale: String, result: MethodChannel.Result) {
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        var answered = false
        fun answer(value: String) {
            if (answered) return
            answered = true
            recognizer.destroy()
            result.success(value)
        }
        recognizer.checkRecognitionSupport(
            intentFor(locale),
            mainExecutor,
            object : RecognitionSupportCallback {
                override fun onSupportResult(support: RecognitionSupport) {
                    fun List<String>.has() = any { it.equals(locale, ignoreCase = true) }
                    answer(
                        when {
                            support.installedOnDeviceLanguages.has() -> "installed"
                            support.pendingOnDeviceLanguages.has() -> "downloading"
                            support.supportedOnDeviceLanguages.has() -> "downloadable"
                            else -> "unsupported"
                        },
                    )
                }

                override fun onError(error: Int) = answer("unknown")
            },
        )
    }

    private fun download(locale: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && hasOnDeviceRecognizer()) {
            val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            recognizer.triggerModelDownload(intentFor(locale))
            recognizer.destroy()
            result.success(true)
        } else {
            result.success(false)
        }
    }
}
