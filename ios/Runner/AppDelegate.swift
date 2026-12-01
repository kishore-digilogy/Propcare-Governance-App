import Flutter
import GoogleMaps
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var trackingManager: LocationTrackingManager?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let mapsKey = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String,
       !mapsKey.isEmpty,
       !mapsKey.hasPrefix("$(") {
      GMSServices.provideAPIKey(mapsKey)
    } else {
      NSLog("⚠️ Google Maps API key missing. Set GOOGLE_MAPS_API_KEY in ios/Flutter/Secrets.xcconfig (from .env).")
    }
    GeneratedPluginRegistrant.register(with: self)
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // Under UIScene, window/rootViewController may not be ready yet — retry from become-active.
    setupTrackingChannelIfNeeded()
    return launched
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    setupTrackingChannelIfNeeded()
    super.applicationDidBecomeActive(application)
  }

  /// Sets up the native tracking bridge once the Flutter engine messenger is available.
  /// Prefer plugin registrar; fall back to any connected FlutterViewController (scene window).
  private func setupTrackingChannelIfNeeded() {
    guard trackingManager == nil else { return }

    if let registrar = registrar(forPlugin: "PropCareTracking") {
      trackingManager = LocationTrackingManager(messenger: registrar.messenger())
      return
    }

    if let messenger = flutterMessengerFromConnectedScenes() {
      trackingManager = LocationTrackingManager(messenger: messenger)
      return
    }

    // Last-resort fallback for older launch paths; may be nil under UIScene at cold start.
    if let controller = window?.rootViewController as? FlutterViewController {
      trackingManager = LocationTrackingManager(messenger: controller.binaryMessenger)
    }
  }

  private func flutterMessengerFromConnectedScenes() -> FlutterBinaryMessenger? {
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows {
        if let controller = window.rootViewController as? FlutterViewController {
          return controller.binaryMessenger
        }
      }
    }
    return nil
  }
}
