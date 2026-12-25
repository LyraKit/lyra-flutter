import Flutter
import UIKit
import webview_flutter_wkwebview

/// Makes a WebView of `webview_flutter` the first responder: a page has the caret and the keyboard only while its view
/// is, and the plugin offers no way to ask for that from Dart.
public final class LyraEditorPlugin: NSObject, FlutterPlugin {
  /// The plugin's connection to the app, for finding its WebViews.
  private let registrar: FlutterPluginRegistrar

  /// A plugin on `registrar`.
  private init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
  }

  /// Answers the Dart side (`WebViewLyraChannel`) on its channel.
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "lyra_editor", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(LyraEditorPlugin(registrar: registrar), channel: channel)
  }

  /// Answers `focus`, with the WebView's identifier: makes that view the first responder and moves VoiceOver there.
  /// False when there is no such WebView, or it can't be.
  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "focus" else {
      result(FlutterMethodNotImplemented)
      return
    }
    // The newer method, which takes the registrar, is not in every version the package works with.
    guard let identifier = call.arguments as? NSNumber,
      let registry = registrar.viewController as? FlutterPluginRegistry,
      let view = FWFWebViewFlutterWKWebViewExternalAPI.webView(
        forIdentifier: identifier.int64Value, withPluginRegistry: registry)
    else {
      result(false)
      return
    }
    let focused = view.becomeFirstResponder()
    UIAccessibility.post(notification: .layoutChanged, argument: view)
    result(focused)
  }
}
