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
    let phoneChannel = FlutterMethodChannel(
      name: "intertaxi/phone",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    phoneChannel.setMethodCallHandler { call, result in
      guard call.method == "dial" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let number = call.arguments as? String, !number.isEmpty,
        let url = URL(string: "tel:\(number)")
      else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
    }
  }
}
