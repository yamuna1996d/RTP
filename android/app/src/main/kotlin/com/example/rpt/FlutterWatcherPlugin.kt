package com.example.rpt

import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.annotation.NonNull
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class FolderWatcherPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    companion object {
        private const val TAG = "FolderWatcherPlugin"
        const val CHANNEL_NAME = "image_watcher_service"
        const val PREFS_NAME = "image_watcher_prefs"
        const val KEY_IS_WATCHING = "is_watching"
        const val KEY_WATCH_PATH = "watch_path"
    }

    override fun onAttachedToEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
        context = binding.applicationContext
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startWatching" -> {
                val folderPath: String? = call.argument("folderPath")
                Log.d(TAG, "Start watching folder: $folderPath")
                if (folderPath.isNullOrEmpty()) {
                    result.error("INVALID_ARGUMENT", "Folder path is null or empty", null)
                    return
                }

                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                prefs.edit().apply {
                    putBoolean(KEY_IS_WATCHING, true)
                    putString(KEY_WATCH_PATH, folderPath)
                    apply()
                }

                val intent = Intent(context, ImageWatcherService::class.java)
                intent.putExtra("folderPath", folderPath)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                result.success(true)
            }

            "stopWatching" -> {
                Log.d(TAG, "Stop watching")
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                prefs.edit().apply {
                    putBoolean(KEY_IS_WATCHING, false)
                    remove(KEY_WATCH_PATH)
                    apply()
                }
                context.stopService(Intent(context, ImageWatcherService::class.java))
                result.success(true)
            }

            "isWatching" -> {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val isWatching = prefs.getBoolean(KEY_IS_WATCHING, false)
                result.success(isWatching)
            }

            "getProcessedImages" -> {
                val imageDir = context.getDir("processed_images", Context.MODE_PRIVATE)
                val images = imageDir.listFiles()
                    ?.filter { it.extension.lowercase() in listOf("jpg", "jpeg", "png") }
                    ?.sortedByDescending { it.lastModified() }
                    ?.map { it.absolutePath } ?: emptyList()
                Log.d(TAG, "Found ${images.size} processed images")
                result.success(images)
            }

            "clearProcessedImages" -> {
                val imageDir = context.getDir("processed_images", Context.MODE_PRIVATE)
                var deleted = 0
                imageDir.listFiles()?.forEach { file ->
                    if (file.delete()) deleted++
                }
                Log.d(TAG, "Cleared $deleted processed images")
                result.success(deleted)
            }

            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }
}
