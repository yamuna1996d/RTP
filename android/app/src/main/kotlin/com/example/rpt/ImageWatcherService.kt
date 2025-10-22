package com.example.rpt

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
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

    private val fileObservers = mutableListOf<FileObserver>()
    private val processedImages = HashSet<String>()
    private val pendingImages = mutableListOf<ImageInfo>()
    private val TAG = "ImageWatcherService"
    private val CHANNEL_ID = "image_watcher_channel"
    private val NOTIFICATION_ID = 2001

    // DSLR camera app package names
    private val DSLR_CAMERA_APPS = setOf(
        "jp.co.canon.ic.cameraconnect",          // Canon Camera Connect
        "com.nikon.snapbridge.cmru",             // Nikon SnapBridge
        "com.sony.imagingEdge.mobile",           // Sony Imaging Edge Mobile
        "com.sony.playmemories.mobile",          // Sony PlayMemories Mobile
        "com.fujifilm.app.fujifilmcameraremote", // Fujifilm Camera Remote
        "com.olympus.camerakit",                 // Olympus Image Share
        "com.panasonic.avc.cng.imageapp",        // Panasonic Image App
        "com.pentax.pktether",                   // Pentax Image Transmitter
        "com.leica.fotosmobile",                 // Leica FOTOS
        "com.hasselblad.phocus_mobile"           // Hasselblad Phocus Mobile
    )

    // Common DSLR folder paths
    private val DSLR_FOLDER_PATTERNS = listOf(
        "/DCIM/Canon",
        "/DCIM/Nikon",
        "/DCIM/SnapBridge",
        "/DCIM/Sony",
        "/DCIM/Imaging Edge Mobile",
        "/DCIM/100CANON",
        "/DCIM/Camera Connect",
        "/DCIM/100NIKON",
        "/DCIM/100MSDCF",
        "/Pictures/Canon",
        "/Pictures/Nikon",
        "/Pictures/Sony",
        "/Downloads/Canon",
        "/Downloads/Nikon",
        "/Downloads/Sony"
    )

    data class ImageInfo(
        val originalPath: String,
        val processedPath: String,
        val fileName: String,
        val timestamp: Long,
        val sourceApp: String
    )

    override fun onCreate() {
        super.onCreate()
        Log.d(TAG, "Service created")
        createNotificationChannel()
        startForeground(NOTIFICATION_ID, createNotification("Monitoring DSLR folders"))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Log.d(TAG, "Service started")

        when (intent?.action) {
            "GET_PENDING_IMAGES" -> {
                sendPendingImagesToFlutter()
                return START_STICKY
            }
        }

        loadProcessedImagesList()
        loadPendingImages()

        // Auto-detect and monitor DSLR folders
        val dslrFolders = detectDSLRFolders()
        if (dslrFolders.isEmpty()) {
            Log.w(TAG, "No DSLR folders found")
            updateNotification(dslrFolders)
        } else {
            startWatchingFolders(dslrFolders)
            updateNotification(dslrFolders)
        }

        return START_STICKY
    }

    private fun detectDSLRFolders(): List<File> {
        val folders = mutableListOf<File>()
        val baseStoragePaths = listOf(
            "/storage/emulated/0",
            System.getenv("EXTERNAL_STORAGE") ?: "/storage/emulated/0"
        )

        // Check if any DSLR camera app is installed
        val installedDSLRApps = getInstalledDSLRApps()
        Log.d(TAG, "Found ${installedDSLRApps.size} DSLR apps: $installedDSLRApps")

        // Scan for DSLR folders
        for (basePath in baseStoragePaths) {
            for (pattern in DSLR_FOLDER_PATTERNS) {
                val folder = File(basePath + pattern)
                if (folder.exists() && folder.isDirectory) {
                    folders.add(folder)
                    Log.d(TAG, "Found DSLR folder: ${folder.absolutePath}")
                }
            }
        }

        return folders
    }

    private fun getInstalledDSLRApps(): Set<String> {
        val installed = mutableSetOf<String>()
        val pm = packageManager

        for (pkg in DSLR_CAMERA_APPS) {
            try {
                pm.getPackageInfo(pkg, PackageManager.GET_ACTIVITIES)
                installed.add(pkg)
            } catch (e: PackageManager.NameNotFoundException) {
                // App not installed
            }
        }

        return installed
    }

    private fun detectSourceApp(filePath: String): String {
        return when {
            filePath.contains("Canon", ignoreCase = true) -> "Canon Camera"
            filePath.contains("Nikon", ignoreCase = true) -> "Nikon Camera"
            filePath.contains("Sony", ignoreCase = true) -> "Sony Imaging Edge"
            filePath.contains("Fuji", ignoreCase = true) -> "Fujifilm Camera"
            filePath.contains("Olympus", ignoreCase = true) -> "Olympus Camera"
            filePath.contains("Panasonic", ignoreCase = true) -> "Panasonic Camera"
            else -> "DSLR Camera"
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Image Watcher Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Monitoring DSLR camera folders for new images"
                setShowBadge(false)
            }
            val notificationManager =
                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun createNotification(message: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("DSLR Image Watcher Active")
            .setContentText(message)
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
    }

    private fun updateNotification(folders: List<File>) {
        val folderNames = folders.joinToString(separator = ", ") { it.name }
        val message = if (folders.isEmpty()) {
            "No DSLR folders detected"
        } else {
            "Watching folders: $folderNames"
        }

        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.notify(NOTIFICATION_ID, createNotification(message))
    }


    private fun startWatchingFolders(folders: List<File>) {
        // Stop existing observers
        fileObservers.forEach { it.stopWatching() }
        fileObservers.clear()

        // Start watching each folder
        for (folder in folders) {
            Log.d(TAG, "Starting to watch folder: ${folder.absolutePath}")

            val observer = object : FileObserver(folder, CREATE or MOVED_TO or CLOSE_WRITE) {
                override fun onEvent(event: Int, path: String?) {
                    if (path == null) return
                    val file = File(folder, path)
                    if (!isImageFile(file)) return
                    if (processedImages.contains(file.absolutePath)) return

                    Log.d(TAG, "New DSLR image detected: $path")
                    when (event) {
                        CREATE, MOVED_TO, CLOSE_WRITE -> {
                            // Wait for file to be fully written
                            Thread.sleep(1000)
                            processNewImage(file)
                        }
                    }
                }
            }

            observer.startWatching()
            fileObservers.add(observer)
            Log.d(TAG, "File observer started for: ${folder.absolutePath}")
        }
    }

    private fun isImageFile(file: File): Boolean {
        if (!file.exists() || !file.isFile) return false
        val extension = file.extension.lowercase()
        // Include RAW formats for DSLR cameras
        return extension in listOf("jpg", "jpeg", "png", "gif", "bmp", "webp",
            "cr2", "nef", "arw", "dng", "orf", "rw2", "raw")
    }

    private fun processNewImage(sourceFile: File) {
        try {
            Log.d(TAG, "Processing DSLR image: ${sourceFile.name}")

            // Only process JPEG/PNG for thumbnails, skip RAW files
            val extension = sourceFile.extension.lowercase()
            if (extension !in listOf("jpg", "jpeg", "png")) {
                // Still track RAW files but don't create thumbnails
                val imageInfo = ImageInfo(
                    originalPath = sourceFile.absolutePath,
                    processedPath = sourceFile.absolutePath,
                    fileName = sourceFile.name,
                    timestamp = System.currentTimeMillis(),
                    sourceApp = detectSourceApp(sourceFile.absolutePath)
                )

                processedImages.add(sourceFile.absolutePath)
                pendingImages.add(imageInfo)
                saveProcessedImagesList()
                savePendingImages()
                sendImageProcessedBroadcast(imageInfo)
                return
            }

            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(sourceFile.absolutePath, options)
            options.inSampleSize = calculateInSampleSize(options, 0.2f)
            options.inJustDecodeBounds = false

            val bitmap = BitmapFactory.decodeFile(sourceFile.absolutePath, options) ?: return
            val savedFile = saveProcessedImage(bitmap, sourceFile.name)
            bitmap.recycle()

            if (savedFile != null) {
                val imageInfo = ImageInfo(
                    originalPath = sourceFile.absolutePath,
                    processedPath = savedFile.absolutePath,
                    fileName = sourceFile.name,
                    timestamp = System.currentTimeMillis(),
                    sourceApp = detectSourceApp(sourceFile.absolutePath)
                )

                processedImages.add(sourceFile.absolutePath)
                pendingImages.add(imageInfo)
                saveProcessedImagesList()
                savePendingImages()
                Log.d(TAG, "DSLR image processed successfully: ${savedFile.name}")
                sendImageProcessedBroadcast(imageInfo)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error processing DSLR image: ${sourceFile.name}", e)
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

    private fun sendImageProcessedBroadcast(imageInfo: ImageInfo) {
        val intent = Intent("com.example.rpt.IMAGE_PROCESSED")
        intent.putExtra("originalPath", imageInfo.originalPath)
        intent.putExtra("processedPath", imageInfo.processedPath)
        intent.putExtra("fileName", imageInfo.fileName)
        intent.putExtra("timestamp", imageInfo.timestamp)
        intent.putExtra("sourceApp", imageInfo.sourceApp)
        sendBroadcast(intent)
        Log.d(TAG, "Broadcast sent for: ${imageInfo.fileName}")
    }

    private fun sendPendingImagesToFlutter() {
        Log.d(TAG, "Sending ${pendingImages.size} pending images to Flutter")
        for (imageInfo in pendingImages) {
            sendImageProcessedBroadcast(imageInfo)
        }
        // Clear pending after sending
        pendingImages.clear()
        savePendingImages()
    }

    private fun loadProcessedImagesList() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        val saved = prefs.getStringSet("processed_images", emptySet()) ?: emptySet()
        processedImages.addAll(saved)
        Log.d(TAG, "Loaded ${processedImages.size} processed images")
    }

    private fun saveProcessedImagesList() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        prefs.edit().putStringSet("processed_images", processedImages).apply()
    }

    private fun loadPendingImages() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        val count = prefs.getInt("pending_count", 0)

        for (i in 0 until count) {
            val originalPath = prefs.getString("pending_${i}_original", "") ?: ""
            val processedPath = prefs.getString("pending_${i}_processed", "") ?: ""
            val fileName = prefs.getString("pending_${i}_name", "") ?: ""
            val timestamp = prefs.getLong("pending_${i}_time", 0L)
            val sourceApp = prefs.getString("pending_${i}_app", "DSLR Camera") ?: "DSLR Camera"

            if (originalPath.isNotEmpty()) {
                pendingImages.add(ImageInfo(originalPath, processedPath, fileName, timestamp, sourceApp))
            }
        }
        Log.d(TAG, "Loaded ${pendingImages.size} pending images")
    }

    private fun savePendingImages() {
        val prefs = getSharedPreferences("image_watcher_data", Context.MODE_PRIVATE)
        val editor = prefs.edit()

        editor.putInt("pending_count", pendingImages.size)
        pendingImages.forEachIndexed { index, imageInfo ->
            editor.putString("pending_${index}_original", imageInfo.originalPath)
            editor.putString("pending_${index}_processed", imageInfo.processedPath)
            editor.putString("pending_${index}_name", imageInfo.fileName)
            editor.putLong("pending_${index}_time", imageInfo.timestamp)
            editor.putString("pending_${index}_app", imageInfo.sourceApp)
        }

        editor.apply()
    }

    override fun onDestroy() {
        super.onDestroy()
        Log.d(TAG, "Service destroyed")
        fileObservers.forEach { it.stopWatching() }
        fileObservers.clear()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}