import Flutter
import UIKit
import Photos
import BackgroundTasks

public class ImageWatcherPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {

    private var eventSink: FlutterEventSink?
    private var photoLibraryObserver: PhotoLibraryObserver?
    private let userDefaults = UserDefaults.standard

    // Background task identifier
    private static let backgroundTaskIdentifier = "com.example.rpt.imagewatch"

    private let dslrCameraApps = [
        "jp.co.canon.ic.cameraconnect",
        "com.nikon.snapbridge",
        "com.sony.imagingEdge.mobile",
        "com.sony.playmemories.mobile",
        "com.fujifilm.app.remote",
        "com.olympus.oishare",
        "com.panasonic.avc.imageshare",
        "com.ricoh.imageshare",
        "com.leica.fotos",
    ]

    public static func register(with registrar: FlutterPluginRegistrar) {
        let methodChannel = FlutterMethodChannel(
            name: "com.example.rpt/image_service",
            binaryMessenger: registrar.messenger()
        )

        let eventChannel = FlutterEventChannel(
            name: "com.example.rpt/image_events",
            binaryMessenger: registrar.messenger()
        )

        let instance = ImageWatcherPlugin()
        registrar.addMethodCallDelegate(instance, channel: methodChannel)
        eventChannel.setStreamHandler(instance)

        // Register background task
        if #available(iOS 13.0, *) {
            instance.registerBackgroundTasks()
        }
    }

    // MARK: - Background Tasks (iOS 13+)

    @available(iOS 13.0, *)
    private func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: ImageWatcherPlugin.backgroundTaskIdentifier,
            using: nil
        ) { task in
            self.handleBackgroundTask(task: task as! BGAppRefreshTask)
        }
    }

    @available(iOS 13.0, *)
    private func scheduleBackgroundTask() {
        let request = BGAppRefreshTaskRequest(identifier: ImageWatcherPlugin.backgroundTaskIdentifier)

        // Schedule to run every 15 minutes (iOS may delay this)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)

        do {
            try BGTaskScheduler.shared.submit(request)
            print("Background task scheduled successfully")
        } catch {
            print("Could not schedule background task: \(error)")
        }
    }

    @available(iOS 13.0, *)
    private func handleBackgroundTask(task: BGAppRefreshTask) {
        print("Background task executing...")

        // Schedule the next background task
        scheduleBackgroundTask()

        // Create background task expiration handler
        task.expirationHandler = {
            print("Background task expired")
            task.setTaskCompleted(success: false)
        }

        // Check for new photos
        checkForNewPhotosInBackground { success in
            task.setTaskCompleted(success: success)
        }
    }

    private func checkForNewPhotosInBackground(completion: @escaping (Bool) -> Void) {
        guard photoLibraryObserver != nil else {
            completion(false)
            return
        }

        let lastCheckDate = userDefaults.object(forKey: "last_background_check") as? Date ?? Date.distantPast

        // Check for photos added since last check
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.predicate = NSPredicate(format: "creationDate > %@", lastCheckDate as NSDate)

        let newAssets = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        if newAssets.count > 0 {
            print("Found \(newAssets.count) new photos in background")
            photoLibraryObserver?.processAssets(newAssets)
        }

        userDefaults.set(Date(), forKey: "last_background_check")
        completion(true)
    }

    // MARK: - Service Control

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startService":
            startWatching(result: result)
        case "stopService":
            stopWatching(result: result)
        case "checkServiceRunning":
            result(isServiceRunning())
        case "getPendingImages":
            getPendingImages(result: result)
        case "enableBackgroundMonitoring":
            enableBackgroundMonitoring(result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startWatching(result: @escaping FlutterResult) {
        checkPhotoLibraryPermission { [weak self] granted in
            guard let self = self else { return }

            if granted {
                self.photoLibraryObserver = PhotoLibraryObserver { [weak self] imageInfo in
                    self?.handleNewImage(imageInfo)
                }
                self.photoLibraryObserver?.startObserving()
                self.userDefaults.set(true, forKey: "service_running")

                // Enable background monitoring
                if #available(iOS 13.0, *) {
                    self.scheduleBackgroundTask()
                }

                result(true)
            } else {
                result(FlutterError(
                    code: "PERMISSION_DENIED",
                    message: "Photo library access denied",
                    details: nil
                ))
            }
        }
    }

    private func stopWatching(result: @escaping FlutterResult) {
        photoLibraryObserver?.stopObserving()
        photoLibraryObserver = nil
        userDefaults.set(false, forKey: "service_running")

        // Cancel background tasks
        if #available(iOS 13.0, *) {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: ImageWatcherPlugin.backgroundTaskIdentifier)
        }

        result(true)
    }

    private func isServiceRunning() -> Bool {
        return userDefaults.bool(forKey: "service_running")
    }

    private func enableBackgroundMonitoring(result: @escaping FlutterResult) {
        if #available(iOS 13.0, *) {
            scheduleBackgroundTask()
            result(true)
        } else {
            result(FlutterError(
                code: "UNSUPPORTED",
                message: "Background monitoring requires iOS 13+",
                details: nil
            ))
        }
    }

    private func getPendingImages(result: @escaping FlutterResult) {
        let count = userDefaults.integer(forKey: "pending_count")
        var images: [[String: Any]] = []

        for i in 0..<count {
            if let originalPath = userDefaults.string(forKey: "pending_\(i)_original"),
            let processedPath = userDefaults.string(forKey: "pending_\(i)_processed"),
            let fileName = userDefaults.string(forKey: "pending_\(i)_name"),
            let sourceApp = userDefaults.string(forKey: "pending_\(i)_app") {
                let timestamp = userDefaults.double(forKey: "pending_\(i)_time")

                images.append([
                    "originalPath": originalPath,
                    "processedPath": processedPath,
                    "fileName": fileName,
                    "timestamp": Int64(timestamp * 1000),
                    "sourceApp": sourceApp
                ])
            }
        }

        result(images)
    }

    // MARK: - Image Handling

    private func handleNewImage(_ imageInfo: ImageInfo) {
        saveToProcessedList(imageInfo)
        addToPendingList(imageInfo)

        // Send local notification if app is in background
        if UIApplication.shared.applicationState != .active {
            sendLocalNotification(for: imageInfo)
        }

        // Send to Flutter if available
        if let eventSink = eventSink {
            eventSink([
                "originalPath": imageInfo.originalPath,
                "processedPath": imageInfo.processedPath,
                "fileName": imageInfo.fileName,
                "timestamp": Int64(imageInfo.timestamp.timeIntervalSince1970 * 1000),
                "sourceApp": imageInfo.sourceApp
            ])
        }
    }

    private func sendLocalNotification(for imageInfo: ImageInfo) {
        let content = UNMutableNotificationContent()
        content.title = "New DSLR Photo"
        content.body = "Detected: \(imageInfo.fileName) from \(imageInfo.sourceApp)"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("Error showing notification: \(error)")
            }
        }
    }

    private func saveToProcessedList(_ imageInfo: ImageInfo) {
        var processed = userDefaults.stringArray(forKey: "processed_images") ?? []
        if !processed.contains(imageInfo.originalPath) {
            processed.append(imageInfo.originalPath)
            userDefaults.set(processed, forKey: "processed_images")
        }
    }

    private func addToPendingList(_ imageInfo: ImageInfo) {
        var count = userDefaults.integer(forKey: "pending_count")

        userDefaults.set(imageInfo.originalPath, forKey: "pending_\(count)_original")
        userDefaults.set(imageInfo.processedPath, forKey: "pending_\(count)_processed")
        userDefaults.set(imageInfo.fileName, forKey: "pending_\(count)_name")
        userDefaults.set(imageInfo.timestamp.timeIntervalSince1970, forKey: "pending_\(count)_time")
        userDefaults.set(imageInfo.sourceApp, forKey: "pending_\(count)_app")

        count += 1
        userDefaults.set(count, forKey: "pending_count")
    }

    private func checkPhotoLibraryPermission(completion: @escaping (Bool) -> Void) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)

        switch status {
        case .authorized, .limited:
            completion(true)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                DispatchQueue.main.async {
                    completion(newStatus == .authorized || newStatus == .limited)
                }
            }
        case .denied, .restricted:
            completion(false)
        @unknown default:
            completion(false)
        }
    }

    // MARK: - FlutterStreamHandler

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
}

// MARK: - Photo Library Observer

class PhotoLibraryObserver: NSObject, PHPhotoLibraryChangeObserver {

    private var lastProcessedDate: Date
    private let onNewImage: (ImageInfo) -> Void
    private var processedAssetIds = Set<String>()

    init(onNewImage: @escaping (ImageInfo) -> Void) {
        self.onNewImage = onNewImage
        self.lastProcessedDate = Date()
        super.init()

        if let saved = UserDefaults.standard.stringArray(forKey: "processed_asset_ids") {
            processedAssetIds = Set(saved)
        }
    }

    func startObserving() {
        PHPhotoLibrary.shared().register(self)

        // Process recent images (last 24 hours)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        fetchRecentImages(since: yesterday)
    }

    func stopObserving() {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.predicate = NSPredicate(format: "creationDate > %@", lastProcessedDate as NSDate)

        let newAssets = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.processAssets(newAssets)
        }
    }

    private func fetchRecentImages(since date: Date) {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.predicate = NSPredicate(format: "creationDate > %@", date as NSDate)

        let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        processAssets(assets)
    }

    func processAssets(_ assets: PHFetchResult<PHAsset>) {
        assets.enumerateObjects { [weak self] asset, _, _ in
            guard let self = self else { return }

            if self.processedAssetIds.contains(asset.localIdentifier) {
                return
            }

            if self.isDSLRImage(asset) {
                self.processAsset(asset)
            }
        }
    }

    private func isDSLRImage(_ asset: PHAsset) -> Bool {
        // High resolution check
        let width = asset.pixelWidth
        let height = asset.pixelHeight
        let megapixels = (width * height) / 1_000_000

        if megapixels > 12 {
            return true
        }

        // File size check
        if let resource = PHAssetResource.assetResources(for: asset).first {
            if let fileSize = resource.value(forKey: "fileSize") as? Int {
                if fileSize > 3_000_000 {
                    return true
                }
            }
        }

        // Filename pattern check
        let resources = PHAssetResource.assetResources(for: asset)
        for resource in resources {
            let filename = resource.originalFilename.lowercased()

            if filename.hasPrefix("dsc") ||
            filename.hasPrefix("img_") ||
            filename.hasPrefix("_") ||
            filename.contains("canon") ||
            filename.contains("nikon") ||
            filename.contains("sony") {
                return true
            }
        }

        return false
    }

    private func processAsset(_ asset: PHAsset) {
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        let resources = PHAssetResource.assetResources(for: asset)
        let originalFilename = resources.first?.originalFilename ?? "image.jpg"
        let sourceApp = detectSourceApp(from: asset, filename: originalFilename)

        PHImageManager.default().requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { [weak self] image, info in
            guard let self = self, let image = image else { return }

            if let savedPath = self.saveImage(image, originalName: originalFilename) {
                let imageInfo = ImageInfo(
                    originalPath: savedPath,
                    processedPath: savedPath,
                    fileName: originalFilename,
                    timestamp: asset.creationDate ?? Date(),
                    sourceApp: sourceApp
                )

                self.processedAssetIds.insert(asset.localIdentifier)
                self.saveProcessedAssetIds()
                self.lastProcessedDate = Date()

                DispatchQueue.main.async {
                    self.onNewImage(imageInfo)
                }
            }
        }
    }

    private func detectSourceApp(from asset: PHAsset, filename: String) -> String {
        let filenameLower = filename.lowercased()

        if filenameLower.contains("canon") || filenameLower.hasPrefix("img_") {
            return "Canon Camera"
        } else if filenameLower.contains("nikon") || filenameLower.hasPrefix("dsc") {
            return "Nikon Camera"
        } else if filenameLower.contains("sony") {
            return "Sony Imaging Edge"
        } else if filenameLower.contains("fuji") {
            return "Fujifilm Camera"
        } else if filenameLower.contains("olympus") {
            return "Olympus Camera"
        } else if filenameLower.contains("panasonic") {
            return "Panasonic Camera"
        }

        return "DSLR Camera"
    }

    private func saveImage(_ image: UIImage, originalName: String) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }

        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let imagesDir = documentsPath.appendingPathComponent("processed_images")

        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let timestamp = dateFormatter.string(from: Date())

        let filename = "IMG_\(timestamp)_\(originalName)"
        let filePath = imagesDir.appendingPathComponent(filename)

        do {
            try data.write(to: filePath)
            return filePath.path
        } catch {
            print("Error saving image: \(error)")
            return nil
        }
    }

    private func saveProcessedAssetIds() {
        UserDefaults.standard.set(Array(processedAssetIds), forKey: "processed_asset_ids")
    }
}

struct ImageInfo {
    let originalPath: String
    let processedPath: String
    let fileName: String
    let timestamp: Date
    let sourceApp: String
}