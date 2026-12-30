import AVFoundation
import Flutter
import MediaPlayer
import UIKit

/// The iOS side of `lib/core/platform/device_controls.dart`, on the platform
/// channel `LiquidGlass` registers.
enum DeviceControls {
  static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "mediaVolume":
      result(Double(AVAudioSession.sharedInstance().outputVolume))
    case "setMediaVolume":
      let level = (args?["level"] as? NSNumber)?.floatValue ?? 0
      setVolume(min(max(level, 0), 1), result: result)
    case "deviceName":
      result(deviceName)
    case "shareTextFile":
      share(args?["path"] as? String, subject: args?["subject"] as? String, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static var window: UIWindow? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    return windows.first { $0.isKeyWindow } ?? windows.first
  }

  // MARK: - Volume

  /// iOS only lets an app set the volume through this view's slider. While
  /// it's in the window, the system's own slider stays away.
  private static let volumeView: MPVolumeView = {
    let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
    view.alpha = 0.001
    view.isUserInteractionEnabled = false
    return view
  }()

  /// The level asked for last: an older one still waiting for the slider
  /// doesn't undo it.
  private static var wanted: Float = 0

  private static func setVolume(_ level: Float, result: @escaping FlutterResult) {
    wanted = level
    guard let window else { return result(failure("no window")) }
    if volumeView.window !== window { window.addSubview(volumeView) }
    apply(triesLeft: 8, result: result)
  }

  /// The slider only works a moment after the view is in the window.
  private static func apply(triesLeft: Int, result: @escaping FlutterResult) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
      if let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first {
        slider.value = wanted
        slider.sendActions(for: .valueChanged)
        result(nil)
      } else if triesLeft > 0 {
        apply(triesLeft: triesLeft - 1, result: result)
      } else {
        result(failure("no volume slider"))
      }
    }
  }

  // MARK: - Device

  /// `iPhone18,1 · iOS 27.2`.
  private static var deviceName: String {
    var info = utsname()
    uname(&info)
    let machine = withUnsafeBytes(of: &info.machine) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    let device = UIDevice.current
    return "\(machine) · \(device.systemName) \(device.systemVersion)"
  }

  // MARK: - Share sheet

  private static func share(
    _ path: String?, subject: String?, result: @escaping FlutterResult
  ) {
    guard let path, FileManager.default.fileExists(atPath: path) else {
      return result(failure("no file to share"))
    }
    guard var top = window?.rootViewController else { return result(failure("no window")) }
    while let next = top.presentedViewController { top = next }
    let sheet = UIActivityViewController(
      activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
    if let subject { sheet.setValue(subject, forKey: "subject") }
    // An iPad shows it as a popover, which needs a place to come from.
    if let popover = sheet.popoverPresentationController {
      popover.sourceView = top.view
      popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
      popover.permittedArrowDirections = []
    }
    top.present(sheet, animated: true) { result(nil) }
  }

  private static func failure(_ why: String) -> FlutterError {
    FlutterError(code: "device_controls", message: why, details: nil)
  }
}
