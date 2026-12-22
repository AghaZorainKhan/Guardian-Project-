import Flutter
import UIKit
import MessageUI
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, MFMessageComposeViewControllerDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "guardian/messages",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "compose" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self, MFMessageComposeViewController.canSendText(),
            let data = call.arguments as? [String: String],
            let phone = data["number"], let body = data["body"],
            let scene = UIApplication.shared.connectedScenes.first(where: {
              $0.activationState == .foregroundActive
            }) as? UIWindowScene,
            let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController,
            root.presentedViewController == nil else {
        result(FlutterError(code: "unavailable", message: "Messages unavailable", details: nil))
        return
      }
      let draft = MFMessageComposeViewController()
      draft.messageComposeDelegate = self
      draft.recipients = [phone]
      draft.body = body
      root.present(draft, animated: true) { result(nil) }
    }
  }

  func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                    didFinishWith result: MessageComposeResult) {
    controller.dismiss(animated: true)
  }
}
