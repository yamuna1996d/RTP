package com.example.rpt

import android.app.*
import android.content.Context
import android.content.Intent
import android.database.ContentObserver
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import androidx.core.app.NotificationCompat
import java.io.File
import java.util.*



class DslrFolderWatcherService : Service() {
    private var observer: ContentObserver? = null
    private val channelId = "dslr_folder_watcher_channel"
    private val TAG = "DslrFolderWatcherService"
    private val lastSeen = HashMap<String, Long>()

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        startForeground(1002, createNotification("Watching DSLR imports"))
        registerMediaObserver()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val chan = NotificationChannel(
                channelId,
                "DSLR Folder Watcher",
                NotificationManager.IMPORTANCE_LOW
            )
            nm.createNotificationChannel(chan)
        }
    }

    private fun createNotification(text: String): Notification {
        return NotificationCompat.Builder(this, channelId)
            .setContentTitle("DSLR Watcher")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .build()
    }

    private fun registerMediaObserver() {
        val handler = Handler(Looper.getMainLooper())
        observer = object : ContentObserver(handler) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                super.onChange(selfChange, uri)
                checkDslrFoldersForNewImages()
            }
        }
        contentResolver.registerContentObserver(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, observer!!)
        Log.d(TAG, "MediaStore observer registered")
    }

    private fun checkDslrFoldersForNewImages() {
        val folders = mapOf(
            "Sony Imaging Edge" to "/storage/emulated/0/DCIM/Imaging Edge Mobile",
            "Canon Camera Connect" to "/storage/emulated/0/DCIM/Canon Camera Connect",
            "Nikon SnapBridge" to "/storage/emulated/0/DCIM/SnapBridge",
            "Fujifilm Camera Remote" to "/storage/emulated/0/DCIM/FUJIFILM Camera Remote",
            "Panasonic Image App" to "/storage/emulated/0/DCIM/Panasonic Image App"
        )

        for ((name, path) in folders) {
            val dir = File(path)
            if (!dir.exists() || !dir.isDirectory) continue
            val images = dir.listFiles { f -> f.isFile && (f.name.endsWith(".jpg", true) || f.name.endsWith(".jpeg", true) || f.name.endsWith(".png", true)) }
            if (images.isNullOrEmpty()) continue
            val latest = images.maxByOrNull { it.lastModified() } ?: continue
            val lastTs = lastSeen[path] ?: 0L
            if (latest.lastModified() > lastTs + 1000L) { // at least 1s difference
                lastSeen[path] = latest.lastModified()
                Log.d(TAG, "Detected DSLR new image in $name: ${latest.name}")
                // start ImageWatcherService for this folder (if not already)
                val intent = Intent(this, ImageWatcherService::class.java)
                intent.putExtra("folderPath", path)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
            }
        }
    }

    override fun onDestroy() {
        observer?.let { contentResolver.unregisterContentObserver(it) }
        observer = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}