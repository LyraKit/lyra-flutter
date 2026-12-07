import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import '../bridge/lyra_channel.dart';

/// The JavaScript that hands [message] to the host page: the JSON text as a JavaScript string literal (so nothing in
/// the message is ever evaluated as code; the page parses the string strictly).
String receiveScript(String message) => 'LyraWebView.receive(${jsonEncode(message)})';

/// The channel into a `webview_flutter` WebView: runs `LyraWebView.receive("…")` in the page.
final class WebViewLyraChannel implements LyraChannel {
  /// A channel into the page [webView] shows.
  WebViewLyraChannel(this.webView);

  /// The WebView's controller.
  final WebViewController webView;

  @override
  Future<void> send(String message) => webView.runJavaScript(receiveScript(message));
}
