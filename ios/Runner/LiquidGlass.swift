import Flutter
import UIKit

/// The system's Liquid Glass (iOS 26+) behind the phone's tab bar
/// (`FloatingTabBar`, docs/DESIGN.md §5). Only the material is native:
/// Flutter draws the pill and the icons over it and handles the touches.
enum LiquidGlass {
  static let channelName = "io.github.sharon_xa.cinemakom/platform"
  static let viewType = "io.github.sharon_xa.cinemakom/liquid_glass"

  /// False below iOS 26, and in a build made with an SDK that lacks it:
  /// the bar then keeps its solid surface.
  static var isAvailable: Bool {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) { return true }
    #endif
    return false
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        switch call.method {
        case "hasLiquidGlass": result(isAvailable)
        default: result(FlutterMethodNotImplemented)
        }
      }
    registrar.register(LiquidGlassFactory(), withId: viewType)
  }
}

private final class LiquidGlassFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let params = args as? [String: Any]
    return LiquidGlassView(
      frame: frame,
      tint: (params?["tint"] as? NSNumber)?.uint32Value ?? 0,
      margin: (params?["margin"] as? NSNumber)?.doubleValue ?? 0
    )
  }
}

/// A capsule of glass, `margin` points in from the view's edges: Flutter
/// clips a platform view to its bounds, and the glass's shadow needs room.
private final class LiquidGlassView: NSObject, FlutterPlatformView {
  private let container: UIView

  init(frame: CGRect, tint: UInt32, margin: CGFloat) {
    container = UIView(frame: frame)
    super.init()
    container.backgroundColor = .clear
    container.isUserInteractionEnabled = false
    // The app has no light mode.
    container.overrideUserInterfaceStyle = .dark

    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        let effect = UIGlassEffect(style: .regular)
        effect.tintColor = UIColor(argb: tint)
        let glass = UIVisualEffectView(effect: effect)
        glass.cornerConfiguration = .capsule()
        glass.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glass)
        // Not required: the view starts at zero size.
        let edges = [
          glass.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: margin),
          glass.topAnchor.constraint(equalTo: container.topAnchor, constant: margin),
          glass.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -margin),
          glass.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -margin),
        ]
        edges.forEach { $0.priority = .defaultHigh }
        NSLayoutConstraint.activate(edges)
      }
    #endif
  }

  func view() -> UIView { container }
}

private extension UIColor {
  convenience init(argb: UInt32) {
    func part(_ shift: UInt32) -> CGFloat { CGFloat((argb >> shift) & 0xFF) / 255 }
    self.init(red: part(16), green: part(8), blue: part(0), alpha: part(24))
  }
}
