import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let night = NSColor(srgbRed: 0x15 / 255.0, green: 0x10 / 255.0, blue: 0x0C / 255.0, alpha: 1.0)
    self.appearance = NSAppearance(named: .darkAqua)
    self.backgroundColor = night
    flutterViewController.backgroundColor = night
    self.contentViewController = flutterViewController
    self.minSize = NSSize(width: 400, height: 500)
    self.setContentSize(NSSize(width: 1280, height: 720))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    // The macOS side of lib/core/platform/device_controls.dart.
    FlutterMethodChannel(
      name: "io.github.sharon_xa.cinemakom/platform",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, result in
      switch call.method {
      case "deviceName": result(MainFlutterWindow.deviceName)
      default: result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  /// `Mac16,1 · macOS 27.3.0`.
  private static var deviceName: String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var model = [UInt8](repeating: 0, count: size)
    sysctlbyname("hw.model", &model, &size, nil, 0)
    let v = ProcessInfo.processInfo.operatingSystemVersion
    let name = String(decoding: model.prefix { $0 != 0 }, as: UTF8.self)
    return "\(name) · macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
  }
}
