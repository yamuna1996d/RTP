import Flutter
import UIKit
import Photos

public class FolderWatcherPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var eventSink: FlutterEventSink?
    private var folderObserver: FolderObserver?
    private static var isWatching = false

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "folder_watcher", binaryMessenger: registrar.messenger())
        let eventChannel = FlutterEventChannel(name: "folder_watcher_events", binaryMessenger: registrar.messenger())

        let instance = FolderWatcherPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)
        eventChannel.setStreamHandler(instance)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startWatching":
            if let args = call.arguments as? [String: Any],
            let folderPath = args["folderPath"] as? String,
            let quality = args["quality"] as? Int {
                startWatching(folderPath: folderPath, quality: quality, result: result)
            } else {
                result(FlutterError(code: "INVALID_ARGUMENT", message: "Arguments required", details: nil))
            }

        case "stopWatching":
            stopWatching(result: result)

        case "isWatching":
            result(FolderWatcherPlugin.isWatching)

        case "getTempDirectory":
            result(NSTemporaryDirectory())

        case "getCompressedImages":
            getCompressedImages(result: result)

        case "clearTempStorage":
            clearTempStorage(result: result)

        case "requestPermissions":
            requestPhotoLibraryPermission(result: result)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startWatching(folderPath: String, quality: Int, result: @escaping FlutterResult) {
        PHPhotoLibrary.requestAuthorization { status in
            if status == .authorized {
                DispatchQueue.main.async {
                    self.folderObserver = FolderObserver(quality: quality) { [weak self] imageData in
                        self?.eventSink?(imageData)
                    }
                    self.folderObserver?.startObserving()
                    FolderWatcherPlugin.isWatching = true
                    result(true)
                }
            } else {
                result(FlutterError(code: "PERMISSION_DENIED", message: "Photo library access denied", details: nil))
            }
        }
    }

    private func stopWatching(result: @escaping FlutterResult) {
        folderObserver?.stopObserving()
        folderObserver = nil
        FolderWatcherPlugin.isWatching = false
        result(true)
    }

    private func getCompressedImages(result: @escaping FlutterResult) {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("compressed_images")

        guard FileManager.default.fileExists(atPath: tempDir.path) else {
            result([])
            return
        }

        do {
            let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: [.fileSizeKey, .creationDateKey])

            let images = files.compactMap { url -> [String: Any]? in
                guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                let size = attributes[.size] as? Int64,
                let date = attributes[.creationDate] as? Date else {
                    return nil
                }

                return [
                    "originalPath": url.lastPathComponent,
                    "compressedPath": url.path,
                    "originalSize": 0,
                    "compressedSize": Int(size),
                    "timestamp": Int(date.timeIntervalSince1970 * 1000)
                ]
            }

            result(images)
        } catch {
            result([])
        }
    }

    private func clearTempStorage(result: @escaping FlutterResult) {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("compressed_images")

        if FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }

        result(true)
    }

    private func requestPhotoLibraryPermission(result: @escaping FlutterResult) {
        PHPhotoLibrary.requestAuthorization { status in
            result(status == .authorized)
        }
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
}