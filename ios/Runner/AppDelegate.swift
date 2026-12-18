import Flutter
import UIKit
import GoogleMaps


@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // Let the app delegate answer notification events and pass them to every
    // plugin. Without this, Firebase Messaging and local notifications compete
    // and a tap on a push opened nothing.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    
    // Load API key from Config.plist
    if let path = Bundle.main.path(forResource: "Config", ofType: "plist"),
    let config = NSDictionary(contentsOfFile: path),
    let apiKey = config["GOOGLE_MAPS_API_KEY"] as? String {
      GMSServices.provideAPIKey(apiKey)
    } else {
      fatalError("GOOGLE_MAPS_API_KEY missing")
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
