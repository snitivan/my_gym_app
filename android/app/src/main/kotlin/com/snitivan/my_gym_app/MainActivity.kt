package com.snitivan.my_gym_app

import android.content.Intent
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "my_gym_app/rest_timer"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "schedule" -> {
                    val end = call.argument<Number>("endMillis")?.toLong() ?: 0L
                    val intent = Intent(this, RestTimerService::class.java)
                        .putExtra(RestTimerService.EXTRA_END, end)
                    ContextCompat.startForegroundService(this, intent)
                    result.success(true)
                }
                "cancel" -> {
                    stopService(Intent(this, RestTimerService::class.java))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
