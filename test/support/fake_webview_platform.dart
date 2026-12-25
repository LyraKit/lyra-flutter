import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// A `webview_flutter` platform whose WebViews show no page: a test plays the page's part through [webView].
class FakeWebViewPlatform extends WebViewPlatform {
  /// The WebViews made, in order.
  final List<FakeWebView> webViews = [];

  /// The WebView made last.
  FakeWebView get webView => webViews.last;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) {
    webViews.add(FakeWebView(params));
    return webView;
  }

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

  /// The requests of these methods get no answer.
  final Set<String> silent = {};

  /// Whether the host page's script is missing.
  bool scriptMissing = false;

  /// What telling the WebView to load a page fails with, or null when it can.
  Object? loadError;

  /// Hands a message of the page to the widget.
  late void Function(JavaScriptMessage) _post;

  /// The widget's navigation hooks.
  late FakeNavigationDelegate _delegate;

  /// The page told to load last starts loading.
  void start() => _delegate.pageStarted(loads.last.toString());

  /// The page told to load last has loaded, or the one its server sent the WebView to ([url]).
  void finish([String? url]) => _delegate.pageFinished(url ?? loads.last.toString());

  /// The WebView asks whether it may go to [url]: iOS also for the first load, both when a server redirects or a link is
  /// followed. [mainFrame] is false for a link iOS would open in a new window.
  Future<NavigationDecision> navigate(String url, {bool mainFrame = true}) async =>
      _delegate.navigationRequest(NavigationRequest(url: url, isMainFrame: mainFrame));

  /// Loading the page or something in it failed, or the page's process ended ([type]).
  void fail({int code = -1, String description = 'failed', bool mainFrame = true, WebResourceErrorType? type}) =>
      _delegate.webResourceError(WebResourceError(errorCode: code, description: description, errorType: type, isForMainFrame: mainFrame));

  /// A server answered [status]: for [uri] (Android), or for the page without saying so (iOS).
  void httpError(int status, {Uri? uri}) => _delegate.httpError(HttpResponseError(
        request: uri == null ? null : WebResourceRequest(uri: uri),
        response: WebResourceResponse(uri: null, statusCode: status),
      ));

  /// The loaded page starts and says it is ready, its editor [height] high.
  void ready({double? height}) {
    start();
    event('ready', {'protocol': 1, 'format': 'json', 'language': 'en', 'commands': <String, Object?>{}, 'height': ?height});
  }

  /// The page answers the request [method] sent last with [result].
  void answer(String method, Object? result) {
    final id = requests.lastWhere((request) => request['method'] == method)['id'];
    _post(JavaScriptMessage(message: jsonEncode({'v': 1, 'type': 'reply', 'id': id, 'ok': true, 'result': result})));
  }

  /// The page tells the widget that [name] happened, with [data].
  void event(String name, Object? data) => _post(JavaScriptMessage(message: jsonEncode({'v': 1, 'type': 'event', 'event': name, 'data': data})));

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) async => _post = javaScriptChannelParams.onMessageReceived;

  @override
  Future<void> removeJavaScriptChannel(String javaScriptChannelName) async {}

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async => _delegate = handler as FakeNavigationDelegate;

  @override
  Future<void> loadRequest(LoadRequestParams params) async => _load(params.uri);

  @override
  Future<void> loadFlutterAsset(String key) async => _load(Uri.parse('asset:///$key'));

  /// Loads [page], or fails.
  void _load(Uri page) {
    if (loadError case final error?) throw error;
    loads.add(page);
  }

  /// The page takes the request and answers it ([results]).
  @override
  Future<void> runJavaScript(String javaScript) async {
    final literal = javaScript.substring('LyraWebView.receive('.length, javaScript.length - 1);
    final request = jsonDecode(jsonDecode(literal) as String) as Map<String, dynamic>;
    requests.add(request);
    if (silent.contains(request['method'])) return;
    _post(JavaScriptMessage(message: jsonEncode({'v': 1, 'type': 'reply', 'id': request['id'], 'ok': true, 'result': results[request['method']]})));
  }

  /// The widget's question whether the page's script is there; as on Android, text comes back in quotes.
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async => scriptMissing ? '"missing"' : '"there"';
}

/// Navigation hooks a test can call.
class FakeNavigationDelegate extends PlatformNavigationDelegate {
  /// Navigation hooks.
  FakeNavigationDelegate(super.params) : super.implementation();

  /// Called when a page starts loading.
  late PageEventCallback pageStarted;

  /// Called when a page has loaded.
  late PageEventCallback pageFinished;

  /// Called when loading something failed or the page's process ended.
  late WebResourceErrorCallback webResourceError;

  /// Called when a server answered with an error.
  late HttpResponseErrorCallback httpError;

  /// Called when the WebView wants to go somewhere.
  late NavigationRequestCallback navigationRequest;

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async => pageStarted = onPageStarted;

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async => pageFinished = onPageFinished;

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async => webResourceError = onWebResourceError;

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async => httpError = onHttpError;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async => navigationRequest = onNavigationRequest;
}

/// An empty box in the WebView's place, with a focus node as a platform view has.
class FakeWebViewWidget extends PlatformWebViewWidget {
  /// An empty box.
  FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const Focus(debugLabel: 'FakeWebView', child: SizedBox.expand());
}
