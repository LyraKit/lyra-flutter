import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../bridge/lyra_channel.dart';

/// The JavaScript that hands [message] to the host page: the JSON text as a JavaScript string literal (so nothing in
/// the message is ever evaluated as code; the page parses the string strictly).
String receiveScript(String message) => 'LyraWebView.receive(${jsonEncode(message)})';

/// The package's own native code (`LyraEditorPlugin` in Java and in Swift): what `webview_flutter` can't do from Dart.
const MethodChannel _native = MethodChannel('lyra_editor');

/// The channel into a `webview_flutter` WebView: runs `LyraWebView.receive("…")` in the page.
final class WebViewLyraChannel implements LyraChannel {
  /// A channel into the page [webView] shows; [onFocus] gives the WebView the app's focus, [isReadOnly] says whether
  /// the editor is read-only.
  WebViewLyraChannel(this.webView, {this.onFocus, this.isReadOnly});

  /// The WebView's controller.
  final WebViewController webView;

  /// Gives the WebView the app's focus, or null when the app does that itself before it calls `focus`.
  final Future<void> Function()? onFocus;

  /// Whether the editor is read-only, so its focus needs no on-screen keyboard; null when it never is.
  final bool Function()? isReadOnly;

  /// Whether the next message asks the page to focus the editor, so the on-screen keyboard opens after it.
  bool _focusing = false;

  @override
  Future<void> send(String message) async {
    final focusing = _focusing;
    _focusing = false;
    await webView.runJavaScript(receiveScript(message));
    // iOS opens the keyboard with the focus, Android by itself only after a tap.
    if (focusing && !(isReadOnly?.call() ?? false)) await _callNative('showKeyboard', webView.platform);
  }

  /// Gives the WebView the app's focus ([onFocus]), and its native view the platform's: without that the page has no
  /// caret and no keyboard.
  @override
  Future<void> focus() async {
    await onFocus?.call();
    await _callNative('focus', webView.platform);
    _focusing = defaultTargetPlatform == TargetPlatform.android;
  }

  /// Calls [method] of the package's native code for the native view of [platform]; nothing elsewhere than on Android and
  /// iOS.
  Future<void> _callNative(String method, Object platform) async {
    final identifier = switch (platform) {
      AndroidWebViewController(:final webViewIdentifier) => webViewIdentifier,
      WebKitWebViewController(:final webViewIdentifier) when defaultTargetPlatform == TargetPlatform.iOS => webViewIdentifier,
      _ => null,
    };
    if (identifier != null) await _native.invokeMethod<void>(method, identifier);
  }
}
