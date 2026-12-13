import Flutter
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "link.moely.mobile/app_info",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
      if call.method == "getStorageSpace" {
        let fileManager = FileManager.default
        if let attrs = try? fileManager.attributesOfFileSystem(forPath: NSHomeDirectory()) {
          let totalSpace = attrs[.systemSize] as? Int64 ?? 0
          let freeSpace = attrs[.systemFreeSize] as? Int64 ?? 0
          result([
            "totalSpace": totalSpace,
            "freeSpace": freeSpace
          ])
        } else {
          result(FlutterError(code: "ERROR", message: "Failed to get disk space attributes", details: nil))
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let wallpaperChannel = FlutterMethodChannel(
      name: "link.moely.mobile/wallpaper",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    wallpaperChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
      if call.method == "setWallpaper" {
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              !path.isEmpty else {
          result(FlutterError(code: "INVALID_ARGS", message: "Missing image path", details: nil))
          return
        }
        let fileURL = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
          result(FlutterError(code: "FILE_NOT_FOUND", message: "Image file does not exist", details: nil))
          return
        }

        let saveToPhotos = {
          PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileURL)
          }) { success, error in
            DispatchQueue.main.async {
              if success {
                result(true)
              } else {
                result(FlutterError(
                  code: "SAVE_FAILED",
                  message: error?.localizedDescription ?? "Failed to save image to Photos",
                  details: nil
                ))
              }
            }
          }
        }

        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
          saveToPhotos()
        case .notDetermined:
          PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
            if newStatus == .authorized || newStatus == .limited {
              saveToPhotos()
            } else {
              DispatchQueue.main.async {
                result(FlutterError(code: "PERMISSION_DENIED", message: "未授予相册写入权限，请在系统设置中开启", details: nil))
              }
            }
          }
        default:
          result(FlutterError(code: "PERMISSION_DENIED", message: "未授予相册写入权限，请在系统设置中开启", details: nil))
        }
      } else if call.method == "scanFile" {
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
