package com.kuroasae.app.kuroasae

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val extractorExecutor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.POST_NOTIFICATIONS
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001
                )
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.kuroasae.app/extractor"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "extractAudio" -> {
                    val videoId = call.argument<String>("videoId")
                    if (videoId.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing videoId", null)
                        return@setMethodCallHandler
                    }
                    extractorExecutor.execute {
                        try {
                            val data = NewPipeBridge.extractBestAudioUrl(videoId)
                            mainHandler.post { result.success(data) }
                        } catch (e: Throwable) {
                            mainHandler.post {
                                result.error(
                                    "EXTRACTION_FAILED",
                                    e.message ?: e.toString(),
                                    null
                                )
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.kuroasae.app/widget"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidget" -> {
                    val title = call.argument<String>("title") ?: "Kuroasae"
                    val artist = call.argument<String>("artist") ?: "Tap to play music"
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    KuroasaeWidgetProvider.saveState(
                        this,
                        title = title,
                        artist = artist,
                        isPlaying = isPlaying,
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
