import Flutter
import UIKit
import Photos
import BackgroundTasks

public class ImageWatcherPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {

    private var eventSink: FlutterEventSink?
    private var photoLibraryObserver: PhotoLibraryObserver?
    private let userDefaults = UserDefaults.standard

    private static let backgroundTaskIdentifier = "com.example.rpt.imagewatch"

    // DSLR Albums to watch
    private let dslrAlbumNames = [
        "Canon", "Camera Connect",
        "Nikon", "SnapBridge",
        "Sony", "Imaging Edge Mobile", "PlayMemories",
        "Fujifilm", "Olympus", "Panasonic", "Ricoh", "Leica"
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

    // MARK: - Background Tasks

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
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
            print("✅ Background task scheduled")
        } catch {
            print("❌ Could not schedule background task: \(error)")
        }
    }

    @available(iOS 13.0, *)
    private func handleBackgroundTask(task: BGAppRefreshTask) {
        print("🔄 Background refresh executing...")
        scheduleBackgroundTask()

        task.expirationHandler = {
            print("⚠️ Background task expired")
            task.setTaskCompleted(success: false)
        }

        checkForNewPhotosInBackground { success in
            task.setTaskCompleted(success: success)
        }
    }

    private func checkForNewPhotosInBackground(completion: @escaping (Bool) -> Void) {
        guard let observer = photoLibraryObserver else {
            completion(false)
            return
        }
        observer.checkForNewPhotos()
        completion(true)
    }

    // MARK: - Flutter Methods

    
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
        case "forceRescan":
            forceRescan(result: result)
        case "resetLastProcessed":
            resetLastProcessed(result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    private func forceRescan(result: @escaping FlutterResult) {
        print("🔄 Force rescan requested")
        guard let observer = photoLibraryObserver else {
            print("⚠️ No observer available")
            result(false)
            return
        }
        
        observer.checkForNewPhotos()
        result(true)
    }

    private func resetLastProcessed(result: @escaping FlutterResult) {
        print("🔄 Resetting last processed date")
        guard let observer = photoLibraryObserver else {
            result(false)
            return
        }
        
        observer.resetLastProcessedDate()
        observer.checkForNewPhotos()
        result(true)
    }

    private func getPendingImages(result: @escaping FlutterResult) {
        print("📱 getPendingImages called from Flutter")
        
        // Check if observer exists
        guard let observer = photoLibraryObserver else {
            print("⚠️ No observer found, returning empty array")
            result([])
            return
        }

        // Get recent images from observer
        let recentImages = observer.getRecentImages()
        print("📸 Observer returned \(recentImages.count) images")
        
        if recentImages.isEmpty {
            print("ℹ️ No images found. Album names being watched:")
            for albumName in dslrAlbumNames {
                print("  - \(albumName)")
            }
            result([])
            return
        }
        
        let mapped = recentImages.map { info in
            print("  📷 \(info.fileName) from \(info.albumName)")
            return [
                "originalPath": info.path,
                "fileName": info.fileName,
                "timestamp": Int64(info.timestamp.timeIntervalSince1970 * 1000),
                "albumName": info.albumName
            ]
        }

        print("✅ Returning \(mapped.count) images to Flutter")
        result(mapped)
    }
    private func startWatching(result: @escaping FlutterResult) {
        print("🚀 startWatching called")
        print("🔍 Looking for albums containing: \(dslrAlbumNames)")
        
        checkPhotoLibraryPermission { [weak self] granted in
            guard let self = self else { return }
            if granted {
                print("✅ Photo library permission granted")
                self.photoLibraryObserver = PhotoLibraryObserver(albumNames: self.dslrAlbumNames) { [weak self] info in
                    self?.handleNewImage(info)
                }
                self.photoLibraryObserver?.startObserving()
                self.userDefaults.set(true, forKey: "service_running")

                if #available(iOS 13.0, *) {
                    self.scheduleBackgroundTask()
                }
                
                print("✅ Photo library observer started")
                result(true)
            } else {
                print("❌ Photo library permission denied")
                result(FlutterError(code: "PERMISSION_DENIED",
                                    message: "Photo library access denied",
                                    details: nil))
            }
        }
    }

    private func stopWatching(result: @escaping FlutterResult) {
        photoLibraryObserver?.stopObserving()
        photoLibraryObserver = nil
        userDefaults.set(false, forKey: "service_running")

        if #available(iOS 13.0, *) {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: ImageWatcherPlugin.backgroundTaskIdentifier)
        }

        result(true)
    }
    
//    private func getPendingImages(result: @escaping FlutterResult) {
//        // Example: Get the 10 most recent DSLR images the observer found.
//        guard let observer = photoLibraryObserver else {
//            result([])
//            return
//        }
//
//        let recentImages = observer.getRecentImages()
//        let mapped = recentImages.map { info in
//            return [
//                "originalPath": info.path,
//                "fileName": info.fileName,
//                "timestamp": Int64(info.timestamp.timeIntervalSince1970 * 1000),
//                "albumName": info.albumName
//            ]
//        }
//
//        result(mapped)
//    }


    private func isServiceRunning() -> Bool {
        userDefaults.bool(forKey: "service_running")
    }

    private func handleNewImage(_ imageInfo: ImageInfo) {
        if UIApplication.shared.applicationState != .active {
            sendLocalNotification(for: imageInfo)
        }
        eventSink?([
            "originalPath": imageInfo.path,
            "fileName": imageInfo.fileName,
            "timestamp": Int64(imageInfo.timestamp.timeIntervalSince1970 * 1000),
            "albumName": imageInfo.albumName
        ])
    }

    private func sendLocalNotification(for imageInfo: ImageInfo) {
        let content = UNMutableNotificationContent()
        content.title = "📷 New DSLR Photo"
        content.body = "\(imageInfo.fileName) added in \(imageInfo.albumName)"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    private func checkPhotoLibraryPermission(completion: @escaping (Bool) -> Void) {
        if #available(iOS 14, *) {
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            switch status {
            case .authorized, .limited:
                completion(true)
            case .notDetermined:
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                    completion(newStatus == .authorized || newStatus == .limited)
                }
            default:
                completion(false)
            }
        } else {
            PHPhotoLibrary.requestAuthorization { status in
                completion(status == .authorized)
            }
        }
    }

    // MARK: - Flutter Stream Handler
    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
}
