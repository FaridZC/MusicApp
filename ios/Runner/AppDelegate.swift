import Flutter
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppIcon") {
      AppIconChannel.register(messenger: registrar.messenger())
    }
  }
}

/// Ícono de la app (Ajustes > Ícono de la app): íconos alternativos de iOS
/// ("AppIcon-<id>" en Assets.xcassets). iOS muestra su propio aviso al
/// cambiarlo.
enum AppIconChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "musicapp/icon", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let app = UIApplication.shared
      switch call.method {
      case "current":
        let name = app.alternateIconName
        result(name.map { String($0.dropFirst("AppIcon-".count)) } ?? "violeta")
      case "set":
        guard app.supportsAlternateIcons, let id = call.arguments as? String else {
          result(FlutterError(code: "unsupported", message: "No se puede cambiar el ícono", details: nil))
          return
        }
        let name: String? = id == "violeta" ? nil : "AppIcon-\(id)"
        if app.alternateIconName == name {
          result(nil)
          return
        }
        app.setAlternateIconName(name) { error in
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
            } else {
              result(nil)
            }
          }
        }
      case "apply":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
