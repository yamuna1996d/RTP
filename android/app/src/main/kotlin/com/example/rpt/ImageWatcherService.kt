package com.example.rpt

import android.app.*
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.FileObserver
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.*
import kotlin.collections.HashSet

class ImageWatcherService : Service() {

    private var fileObserver: FileObserver? = null
    private lateinit var watchedFolder: File
    private val processedImages = HashSet<String>()
    private val TAG = "ImageWatcherService"
    private val CHANNEL_ID = "image_watcher_channel"
    private val NOTIFICATION_ID = 2001

    override fun onCreate() {
        super.onCreate()
        Log.d(TAG, "Service created")
        createNotificationChannel()
        startForeground(NOTIFICATION_ID, createNotification("Monitoring folder"))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Log.d(TAG, "Service started")
        val folderPath = intent?.getStringExtra("folderPath")
        if (folderPath.isNullOrEmpty()) {
            Log.e(TAG, "No folder path provided")
            stopSelf()
            return START_NOT_STICKY
        }

        watchedFolder = File(folderPath)
        if (!watchedFolder.exists() || !watchedFolder.isDirectory) {
            Log.e(TAG, "Invalid folder path: $folderPath")
            stopSelf()
            return START_NOT_STICKY
        }

        loadProcessedImagesList()
        startWatchingFolder()
        return START_STICKY
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Image Watcher Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Monitoring camera folder for new images"
                setShowBadge(false)
            }
            val notificationManager =
                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun createNotification(message: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Image Watcher Active")
            .setContentText(message)
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
    }

    private fun updateNotification(message: String) {
        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.notify(NOTIFICATION_ID, createNotification(message))
    }

    private fun startWatchingFolder() {
        Log.d(TAG, "Starting to watch folder: ${watchedFolder.absolutePath}")

        fileObserver = object : FileObserver(watchedFolder, CREATE or MOVED_TO) {
            override fun onEvent(event: Int, path: String?) {
                if (path == null) return
                val file = File(watchedFolder, path)
                if (!isImageFile(file)) return
                if (processedImages.contains(file.absolutePath)) return

                Log.d(TAG, "New image detected: $path")
                when (event) {
                    CREATE, MOVED_TO -> {
                        Thread.sleep(500)
                        processNewImage(file)
                    }
                }
            }
        }

        fileObserver?.startWatching()
        Log.d(TAG, "File observer started successfully")
    }

    private fun isImageFile(file: File): Boolean {
        if (!file.exists() || !file.isFile) return false
        val extension = file.extension.lowercase()
        return extension in listOf("jpg", "jpeg", "png", "gif", "bmp", "webp")
    }

    private fun processNewImage(sourceFile: File) {
        try {
            Log.d(TAG, "Processing image: ${sourceFile.name}")
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(sourceFile.absolutePath, options)
            options.inSampleSize = calculateInSampleSize(options, 0.2f)
            options.inJustDecodeBounds = false

            val bitmap = BitmapFactory.decodeFile(sourceFile.absolutePath, options) ?: return
            val savedFile = saveProcessedImage(bitmap, sourceFile.name)
            bitmap.recycle()

            if (savedFile != null) {
                processedImages.add(sourceFile.absolutePath)
                saveProcessedImagesList()
                Log.d(TAG, "Image processed successfully: ${savedFile.name}")
                sendImageProcessedBroadcast(savedFile.absolutePath)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error processing image: ${sourceFile.name}", e)
        }
    }

    private fun calculateInSampleSize(options: BitmapFactory.Options, scaleFactor: Float): Int {
        val height = options.outHeight
        val width = options.outWidth
        var inSampleSize = 1
        val targetHeight = (height * scaleFactor).toInt()
        val targetWidth = (width * scaleFactor).toInt()
        while (height / inSampleSize > targetHeight || width / inSampleSize > targetWidth) {
            inSampleSize *= 2
        }
        return inSampleSize
    }

    private fun saveProcessedImage(bitmap: Bitmap, originalName: String): File? {
        return try {
            val imageDir = getDir("processed_images", Context.MODE_PRIVATE)
            if (!imageDir.exists()) imageDir.mkdirs()
            val timestamp =
                SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
            val fileName = "IMG_${timestamp}_${originalName}"
            val file = File(imageDir, fileName)
            FileOutputStream(file).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
            }
            Log.d(TAG, "Image saved: ${file.absolutePath}")
            file
        } catch (e: IOException) {
            Log.e(TAG, "Error saving processed image", e)
            null
        }
    }

    private fun sendImageProcessedBroadcast(imagePath: String) {
        val intent = Intent("com.example.rpt.IMAGE_PROCESSED")
        intent.putExtra("imagePath", imagePath)
        sendBroadcast(intent)
    }

    private fun loadProcessedImagesList() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        val saved = prefs.getStringSet("processed_images", emptySet()) ?: emptySet()
        processedImages.addAll(saved)
    }

    private fun saveProcessedImagesList() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        prefs.edit().putStringSet("processed_images", processedImages).apply()
    }

    override fun onDestroy() {
        super.onDestroy()
        Log.d(TAG, "Service destroyed")
        fileObserver?.stopWatching()
        fileObserver = null
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
