import UIKit
import Flutter
import Photos

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {

    let controller: FlutterViewController = window?.rootViewController as! FlutterViewController

    // Register your plugin before GeneratedPluginRegistrant
    ImageWatcherPlugin.register(with: self.registrar(forPlugin: "ImageWatcherPlugin")!)

    // Register generated plugins
    GeneratedPluginRegistrant.register(with: self)

    // Create a method channel for requesting photo permission
    let permissionChannel = FlutterMethodChannel(name: "com.example.rpt/native",
                                                 binaryMessenger: controller.binaryMessenger)

    // Handle Flutter method calls
    permissionChannel.setMethodCallHandler { (call, result) in
      if call.method == "requestPhotosPermission" {
        PHPhotoLibrary.requestAuthorization { status in
          DispatchQueue.main.async {
            switch status {
            case .authorized:
              result("authorized")
            case .limited:
              result("limited")
            case .denied:
              result("denied")
            case .restricted:
              result("restricted")
            case .notDetermined:
              result("notDetermined")
            @unknown default:
              result("unknown")
            }
          }
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
