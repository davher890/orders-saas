import AudioToolbox
import Flutter
import UIKit
import WebKit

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
    // See lib/staff/device_native.dart.
    let channel = FlutterMethodChannel(
      name: "orders_app/device",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [unowned self] call, result in
      switch call.method {
      case "alert":
        // Sound and vibration. In silent mode, only vibration.
        AudioServicesPlayAlertSound(SystemSoundID(1007))
        result(nil)
      case "keepAwake":
        UIApplication.shared.isIdleTimerDisabled = call.arguments as? Bool ?? false
        result(nil)
      case "share":
        self.share(call.arguments as? String ?? "")
        result(nil)
      case "print":
        self.printPage(call.arguments as? String ?? "")
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func share(_ text: String) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    guard var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return }
    while let next = top.presentedViewController { top = next }
    let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    // An iPad shows it as a bubble, which needs a place to come from.
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect =
      CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
    top.present(sheet, animated: true)
  }

  /// Kept until it has loaded: nobody else holds it.
  private var printing: WKWebView?

  private func printPage(_ html: String) {
    let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 595, height: 842))
    page.navigationDelegate = self
    printing = page
    page.loadHTMLString(html, baseURL: nil)
  }
}

extension AppDelegate: WKNavigationDelegate {
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    let controller = UIPrintInteractionController.shared
    controller.printFormatter = webView.viewPrintFormatter()
    controller.present(animated: true) { [weak self] _, _, _ in self?.printing = nil }
  }
}
