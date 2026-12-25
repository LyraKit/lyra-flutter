import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// A `webview_flutter` platform whose WebViews show no page: a test plays the page's part through [webView].
class FakeWebViewPlatform extends WebViewPlatform {
  /// The WebView made last.
  late FakeWebView webView;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) => webView = FakeWebView(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) => FakeNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => FakeWebViewWidget(params);
}

/// A WebView that keeps the addresses it was told to load and the requests sent to its page.
class FakeWebView extends PlatformWebViewController {
  /// A WebView.
  FakeWebView(super.params) : super.implementation();

  /// The addresses loaded, in order.
  final List<Uri> loads = [];

  /// The requests sent to the page, in order.
  final List<Map<String, dynamic>> requests = [];

  /// What the page answers a request with, by method; `null` for the others.
  final Map<String, Object?> results = {};

  /// Hands a message of the page to the widget.
  late void Function(JavaScriptMessage) _post;

  /// The widget's navigation hooks.
  late FakeNavigationDelegate _delegate;

  /// The loaded page starts and says it is ready.
  void ready() {
    _delegate.pageStarted(loads.last.toString());
    _post(const JavaScriptMessage(message: '{"v":1,"type":"event","event":"ready","data":{"protocol":1,"format":"json","language":"en","commands":{}}}'));
  }

  /// The page tells the widget that [name] happened, with [data].
  void event(String name, Object? data) => _post(JavaScriptMessage(message: jsonEncode({'v': 1, 'type': 'event', 'event': name, 'data': data})));

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) async => _post = javaScriptChannelParams.onMessageReceived;

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async => _delegate = handler as FakeNavigationDelegate;

  @override
  Future<void> loadRequest(LoadRequestParams params) async => loads.add(params.uri);

  @override
  Future<void> loadFlutterAsset(String key) async => loads.add(Uri.parse('asset:///$key'));

  /// The page takes the request and answers it ([results]).
  @override
  Future<void> runJavaScript(String javaScript) async {
    final literal = javaScript.substring('LyraWebView.receive('.length, javaScript.length - 1);
    final request = jsonDecode(jsonDecode(literal) as String) as Map<String, dynamic>;
    requests.add(request);
    _post(JavaScriptMessage(message: jsonEncode({'v': 1, 'type': 'reply', 'id': request['id'], 'ok': true, 'result': results[request['method']]})));
  }
}

/// Navigation hooks a test can call.
class FakeNavigationDelegate extends PlatformNavigationDelegate {
  /// Navigation hooks.
  FakeNavigationDelegate(super.params) : super.implementation();

  /// Called when a page starts loading.
  late PageEventCallback pageStarted;

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async => pageStarted = onPageStarted;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
}

/// An empty box in the WebView's place.
class FakeWebViewWidget extends PlatformWebViewWidget {
  /// An empty box.
  FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
