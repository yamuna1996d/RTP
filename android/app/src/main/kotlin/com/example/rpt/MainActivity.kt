package com.example.rpt

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.example.rpt/image_service"
    private val EVENT_CHANNEL = "com.example.rpt/image_events"
    private var eventSink: EventChannel.EventSink? = null

    private val imageReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == "com.example.rpt.IMAGE_PROCESSED") {
                val imageData = mapOf(
                    "originalPath" to intent.getStringExtra("originalPath"),
                    "processedPath" to intent.getStringExtra("processedPath"),
                    "fileName" to intent.getStringExtra("fileName"),
                    "timestamp" to intent.getLongExtra("timestamp", 0L),
                    "sourceApp" to intent.getStringExtra("sourceApp")
                )
                eventSink?.success(imageData)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // MethodChannel for service control
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    startImageWatcherService()
                    result.success(true)
                }
                "stopService" -> {
                    stopImageWatcherService()
                    result.success(true)
                }
                "checkServiceRunning" -> {
                    result.success(isServiceRunning())
                }
                "getPendingImages" -> {
                    // Return pending images from SharedPreferences
                    val images = getPendingImagesFromPrefs()
                    result.success(images)
                }
                else -> result.notImplemented()
            }
        }

        // EventChannel for image updates
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val filter = IntentFilter("com.example.rpt.IMAGE_PROCESSED")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        registerReceiver(imageReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
                    } else {
                        registerReceiver(imageReceiver, filter)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    try {
                        unregisterReceiver(imageReceiver)
                    } catch (e: Exception) {
                        // Already unregistered
                    }
                }
            }
        )
    }

    private fun startImageWatcherService() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        val serviceIntent = Intent(this, ImageWatcherService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(serviceIntent)
        } else {
            startService(serviceIntent)
        }
        prefs.edit().putBoolean("service_running", true).apply()
    }

    private fun stopImageWatcherService() {
        val serviceIntent = Intent(this, ImageWatcherService::class.java)
        stopService(serviceIntent)
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        prefs.edit().putBoolean("service_running", false).apply()
    }

    private fun isServiceRunning(): Boolean {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        return prefs.getBoolean("service_running", false)
    }

    private fun getPendingImagesFromPrefs(): List<Map<String, Any>> {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        val count = prefs.getInt("pending_count", 0)
        val images = mutableListOf<Map<String, Any>>()

        for (i in 0 until count) {
            val originalPath = prefs.getString("pending_${i}_original", "") ?: ""
            val processedPath = prefs.getString("pending_${i}_processed", "") ?: ""
            val fileName = prefs.getString("pending_${i}_name", "") ?: ""
            val timestamp = prefs.getLong("pending_${i}_time", 0L)
            val sourceApp = prefs.getString("pending_${i}_app", "DSLR Camera") ?: "DSLR Camera"

            if (originalPath.isNotEmpty()) {
                images.add(
                    mapOf(
                        "originalPath" to originalPath,
                        "processedPath" to processedPath,
                        "fileName" to fileName,
                        "timestamp" to timestamp,
                        "sourceApp" to sourceApp
                    )
                )
            }
        }

        return images
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            unregisterReceiver(imageReceiver)
        } catch (e: Exception) {
            // Already unregistered
        }
    }
}