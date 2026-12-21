import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var platformConfigChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.sumeetv.slugwatcher/platform_config",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "isGoogleSignInConfigured" {
        result(self?.isGoogleSignInConfigured() ?? false)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    platformConfigChannel = channel
  }

  private func isGoogleSignInConfigured() -> Bool {
    guard
      let clientId = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
      !clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      clientId.hasSuffix(".apps.googleusercontent.com")
    else {
      return false
    }

    guard
      let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
    else {
      return false
    }

    return urlTypes.contains { entry in
      guard let schemes = entry["CFBundleURLSchemes"] as? [String] else {
        return false
      }
      return schemes.contains { $0.hasPrefix("com.googleusercontent.apps.") }
    }
  }
}
