import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../bridge/lyra_handlers.dart';
import '../controller/lyra_editor_controller.dart';
import '../model/lyra_events.dart';
import '../model/lyra_images.dart';
import '../model/lyra_options.dart';
import '../protocol/lyra_bridge_error.dart';
import 'lyra_host_page.dart';
import 'webview_lyra_channel.dart';

/// The name of the JavaScript channel the host page posts its messages to.
const String lyraChannelName = 'LyraNative';

/// A Lyra editor: the WebView bridge's host page in a WebView, driven through [controller].
///
/// Give it the host page ([hostPage]) and, optionally, a [controller] to read and set the document and run commands
/// from a native toolbar. [readOnly], [theme], [language] and [licenseKey] can change after the first build: they are
/// sent to the editor without reloading it. The WebView never leaves the host page: links open through [onOpenLink].
class LyraEditor extends StatefulWidget {
  /// An editor showing [hostPage].
  const LyraEditor({
    super.key,
    required this.hostPage,
    this.controller,
    this.initialData,
    this.format = LyraFormat.json,
    this.readOnly = false,
    this.theme = LyraTheme.auto,
    this.language,
    this.licenseKey,
    this.label,
    this.showToolbar = true,
    this.growWithContent = false,
    this.onReady,
    this.onChanged,
    this.onFocusChanged,
    this.onHeightChanged,
    this.onCaret,
    this.onError,
    this.onPickImage,
    this.onUpload,
    this.onResolveAsset,
    this.onOpenLink,
  });

  /// Where the host page is.
  final LyraHostPage hostPage;

  /// Drives the editor; without one the widget makes its own. An editor that gets another controller keeps its page and
  /// the user's edits, and [onReady] is not called again, unless [initialData] became another document too (not the one
  /// the user made): then it starts anew with that. To show another document, better give the editor another [key].
  final LyraEditorController? controller;

  /// The document to start with: a JSON document (`Map`) or HTML (`String`) in [format]. Set once the editor is
  /// ready, before requests made earlier through the controller.
  final Object? initialData;

  /// The format of [initialData], of change events and of `getData`. Changing it reloads the page (keeping the
  /// document; as for [label], [showToolbar] and [growWithContent], not on an iOS asset page, which can't take it).
  final LyraFormat format;

  /// Whether the editor is read-only.
  final bool readOnly;

  /// The editor's colour theme.
  final LyraTheme theme;

  /// The editor's language (`en`, `nl`…), or null for English.
  final String? language;

  /// The Lyra licence key (`LYRA-1.…`), or null for none. An asset page has no host and needs none; a page served by URL
  /// needs a key that lists the URL's host. The page checks the key itself.
  final String? licenseKey;

  /// The editing area's accessible name, also the WebView's name in the app's semantics tree. Changing it reloads
  /// the page.
  final String? label;

  /// Whether the page shows its own toolbar; false when the app draws its own. Changing it reloads the page.
  final bool showToolbar;

  /// Whether the widget takes the editor's height (for a page in the app's own scroll view; [onCaret] then reports
  /// the caret, to keep it in view above the keyboard). Until the page tells its height, the widget is 200 high where its
  /// parent sets no limit. Changing it reloads the page.
  final bool growWithContent;

  /// The editor is ready.
  final void Function(LyraReadyInfo info)? onReady;

  /// The document changed (debounced: treat each change as "the document is now this").
  final void Function(LyraChange change)? onChanged;

  /// The editor gained or lost focus.
  final void Function(bool focused)? onFocusChanged;

  /// The editor's height changed, in CSS pixels (also `controller.contentHeight`).
  final void Function(double height)? onHeightChanged;

  /// The caret moved (with [growWithContent] only).
  final void Function(LyraCaret caret)? onCaret;

  /// A message could not be read or answered, a setting could not be sent, the host page could not be loaded (to try
  /// again, show an editor with another [key]), or iOS ended the page's process to free memory (the widget then loads
  /// the page again with the last known document, at most three times a minute).
  final void Function(LyraBridgeError error)? onError;

  /// Insert image: the app's photo picker (see `LyraHandlers.onPickImage`).
  final FutureOr<List<LyraImage>?> Function(LyraPickOptions options)? onPickImage;

  /// Stores a picture and returns its asset id (see `LyraHandlers.onUpload`).
  final FutureOr<LyraStoredAsset> Function(LyraUpload upload)? onUpload;

  /// The URL for a stored picture (see `LyraHandlers.onResolveAsset`).
  final FutureOr<String?> Function(String assetId)? onResolveAsset;

  /// A link in the document was followed: the WebView stays on the host page, and the app may open [uri] itself.
  final void Function(Uri uri)? onOpenLink;

  /// The page settings this widget loads the host page with.
  LyraPageSettings get pageSettings => LyraPageSettings(
        language: language,
        theme: theme,
        readOnly: readOnly,
        format: format,
        toolbar: showToolbar,
        label: label,
        growWithContent: growWithContent,
      );

  @override
  State<LyraEditor> createState() => _LyraEditorState();
}

/// How far the host page is.
enum _PageState {
  /// Told to load, not ready yet.
  loading,

  /// Its editor is ready.
  ready,

  /// It could not be loaded; the WebView may show an error page of its own.
  failed,
}

/// The script that says whether the host page's own script is missing: the page asks for it, but it never ran.
const String _scriptCheck =
    "document.readyState === 'complete' && document.querySelector('script[src*=\"lyra-webview-host.js\"]') && !window.LyraWebView ? 'missing' : 'there'";

/// The codes iOS gives a load that was cancelled (NSURLErrorCancelled) or interrupted by the app (WebKit's 102), which
/// is no failure. Android's codes are other numbers, and it reports no cancelled loads.
const Set<int> _cancelledCodes = {-999, 102};

/// The height of an editor that grows with its content before the page tells its own, where nothing else limits it: a
/// WebView can't be laid out endlessly high, and must be shown to be laid out at all.
const double _heightUntilKnown = 200;

/// Whether [a] and [b] are the same JSON value, however deep.
bool _sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map<Object?, Object?> && b is Map<Object?, Object?>) {
    return a.length == b.length && a.entries.every((entry) => b.containsKey(entry.key) && _sameJson(entry.value, b[entry.key]));
  }
  if (a is List<Object?> && b is List<Object?>) {
    return a.length == b.length && a.indexed.every((item) => _sameJson(item.$2, b[item.$1]));
  }
  return a == b;
}

/// The state of a [LyraEditor]: the WebView, its channel and the controller's connection.
class _LyraEditorState extends State<LyraEditor> {
  /// The WebView's controller.
  late final WebViewController _webView;

  /// The channel into the page.
  late final WebViewLyraChannel _channel;

  /// The controller the widget made, when the app gave none.
  LyraEditorController? _ownController;

  /// The document as last known, set on a page that starts again instead of [LyraEditor.initialData]; null before the
  /// editor had one.
  LyraData? _known;

  /// Whether the page has a later document than [_known], which it did not send: too large, or a page told not to.
  bool _knownBehind = false;

  /// Whether the document is being read before a reload.
  bool _reading = false;

  /// How far the host page is.
  _PageState _page = _PageState.loading;

  /// Whether the page shown still belongs to the controller the widget had before: what it says is dropped until the
  /// next page starts.
  bool _stale = false;

  /// Runs from the start, to tell when [_restarts] were.
  final Stopwatch _clock = Stopwatch()..start();

  /// When the page was loaded again because its process ended, in the last minute.
  final List<Duration> _restarts = [];

  /// The focus node around the WebView; the platform view's own node is below it.
  final FocusNode _focus = FocusNode(debugLabel: 'LyraEditor', canRequestFocus: false, skipTraversal: true);

  /// The page the WebView was told to load (its query included), or the one its server sent it to, for telling the host
  /// page from other navigation; null for an iOS asset page, whose address the WebView makes.
  Uri? _loaded;

  /// Whether the page is still on its way, so its server may send the WebView to another address.
  bool _arriving = false;

  /// The settings the page got in its address: none (the defaults) on an iOS asset page, and when its server sent the
  /// WebView to an address without them.
  LyraPageSettings _inAddress = const LyraPageSettings();

  /// The controller in use.
  LyraEditorController get _controller => widget.controller ?? (_ownController ??= LyraEditorController());

  @override
  void initState() {
    super.initState();
    _webView = WebViewController();
    _channel = WebViewLyraChannel(_webView, onFocus: _focusWebView, isReadOnly: () => widget.readOnly);
    _controller.connect(_channel, _handlers());
    _controller.addListener(_onControllerChanged);
    unawaited(_setUp());
  }

  /// Whether the controller drives this widget's page: false once the widget is gone or another editor took it.
  bool get _connected => mounted && _controller.isConnectedTo(_channel);

  /// Configures the WebView and loads the host page; stops when the widget goes away meanwhile.
  Future<void> _setUp() async {
    try {
      await _webView.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (!mounted) return;
      await _webView.addJavaScriptChannel(lyraChannelName, onMessageReceived: (message) {
        if (_connected && !_stale) _controller.receive(message.message, from: _channel);
      });
      if (!mounted) return;
      await _webView.setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _onPageStarted(),
        onPageFinished: _onPageFinished,
        onNavigationRequest: _onNavigationRequest,
        onWebResourceError: _onWebResourceError,
        onHttpError: _onHttpError,
      ));
    } catch (error) {
      _loadFailed('$error');
      return;
    }
    if (mounted) await _load();
  }

  /// Loads the host page with the widget's settings in its address (on iOS, an asset page can't carry them: the
  /// widget sends theme, read-only and language once the page is ready).
  Future<void> _load() async {
    final settings = widget.pageSettings;
    final page = widget.hostPage;
    // A page that failed keeps failing requests; now they may wait for the new one.
    if (_page == _PageState.failed && _connected) _controller.connect(_channel, _handlers());
    _page = _PageState.loading;
    _arriving = true;
    _inAddress = settings;
    try {
      if (page.url != null) {
        _loaded = settings.apply(page.url!);
        return await _webView.loadRequest(_loaded!);
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        // Android serves Flutter assets at file:///android_asset/flutter_assets/, and keeps a query on such a URL.
        _loaded = settings.apply(Uri.parse('file:///android_asset/flutter_assets/${page.key}'));
        return await _webView.loadRequest(_loaded!);
      }
      _loaded = null;
      _inAddress = const LyraPageSettings();
      return await _webView.loadFlutterAsset(page.key!);
    } catch (error) {
      _loadFailed('$error');
    }
  }

  /// A page starts: connect it, unless it is the WebView's own error page, or another editor has the controller by now.
  void _onPageStarted() {
    if (!_connected || _page == _PageState.failed) return;
    _page = _PageState.loading;
    _stale = false;
    _controller.connect(_channel, _handlers());
  }

  /// The page at [url] has loaded: from now on the WebView stays there. Another address is a load it left for this one.
  void _onPageFinished(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && _isHostPage(uri)) _arriving = false;
    unawaited(_checkScript());
  }

  /// Something was not loaded, or the page's process ended (iOS says both here). Only the page itself counts, and only
  /// while it loads: a picture that is not found is the document's business.
  void _onWebResourceError(WebResourceError error) {
    if (error.errorType == WebResourceErrorType.webContentProcessTerminated) return _onProcessEnded();
    if (error.isForMainFrame == false || _cancelledCodes.contains(error.errorCode)) return;
    _loadFailed(error.description.isEmpty ? 'error ${error.errorCode}' : error.description);
  }

  /// A server answered with an error. Android tells it of everything the page asks for, with the address; iOS only of the
  /// page, without one.
  void _onHttpError(HttpResponseError error) {
    final uri = error.request?.uri;
    if (uri == null || _isHostPage(uri)) _loadFailed('HTTP ${error.response?.statusCode}');
  }

  /// The page has loaded: without its script it would stay blank and never say so.
  Future<void> _checkScript() async {
    if (!_connected || _page != _PageState.loading) return;
    try {
      final answer = await _webView.runJavaScriptReturningResult(_scriptCheck);
      if ('$answer'.contains('missing')) _loadFailed('its script lyra-webview-host.js is missing or did not run');
    } catch (_) {
      // The page is gone already, or shows something that runs no scripts: nothing to tell from that.
    }
  }

  /// The host page could not be loaded, because of [why]: tell the app once, and let no request wait for it.
  void _loadFailed(String why) {
    if (!_connected || _page != _PageState.loading) return;
    _page = _PageState.failed;
    final error = LyraBridgeError(LyraErrorCode.failed, 'The host page could not be loaded: $why');
    _controller.fail(_channel, error);
    _report(error);
  }

  /// iOS ended the process that showed the page, and the page with it: load it again (it gets the last known document
  /// when it is ready), and tell the app. A page that keeps ending is left after a few times.
  void _onProcessEnded() {
    if (!_connected) return;
    final now = _clock.elapsed;
    _restarts.removeWhere((at) => now - at > const Duration(minutes: 1));
    if (_restarts.length < 3) {
      _restarts.add(now);
      _controller.connect(_channel, _handlers());
      unawaited(_load());
      _report(const LyraBridgeError(LyraErrorCode.failed, "The editor's web process ended; the page is loaded again with the last known document"));
      return;
    }
    _page = _PageState.failed;
    const error = LyraBridgeError(LyraErrorCode.failed, "The editor's web process keeps ending; the page is not loaded again");
    _controller.fail(_channel, error);
    _report(error);
  }

  /// Gives the WebView Flutter's focus, so a text field of the app loses it and the keyboard.
  Future<void> _focusWebView() async {
    final view = _focus.descendants.firstOrNull;
    if (view == null) {
      FocusManager.instance.primaryFocus?.unfocus();
    } else {
      view.requestFocus();
    }
    // Flutter moves the focus, and tells the platform, in a microtask.
    await Future<void>.value();
  }

  /// Lets the WebView load only the host page, wherever its server has it; anything else (a followed link) goes to
  /// [LyraEditor.onOpenLink]. iOS says of a link that asks for a new window that it is not for the main frame; the host
  /// page itself allows no frames, so nothing else is.
  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    // iOS gives an empty address when there is none.
    if (!mounted || uri == null || !uri.hasScheme) return NavigationDecision.prevent;
    if (_isHostPage(uri)) return NavigationDecision.navigate;
    final loaded = _loaded;
    if (_arriving && loaded != null && request.isMainFrame) {
      if (!uri.query.split('&').toSet().containsAll(loaded.query.split('&'))) _inAddress = const LyraPageSettings();
      _loaded = uri;
      return NavigationDecision.navigate;
    }
    widget.onOpenLink?.call(uri);
    return NavigationDecision.prevent;
  }

  /// Whether [uri] is the host page the widget loaded, with the same settings (its fragment aside): a link to the same
  /// page with another query would reload the editor. The WebView writes an address without a path with a `/`.
  bool _isHostPage(Uri uri) {
    final loaded = _loaded;
    if (loaded != null) {
      String path(Uri uri) => uri.path.isEmpty ? '/' : uri.path;
      return uri.scheme == loaded.scheme && uri.host == loaded.host && uri.port == loaded.port && path(uri) == path(loaded) && uri.query == loaded.query;
    }
    // An asset page loaded with loadFlutterAsset: a file URL ending in the asset's key.
    return uri.scheme == 'file' && uri.path.endsWith('/${widget.hostPage.key}');
  }

  /// The handlers the controller calls, from the widget's current callbacks.
  LyraHandlers _handlers() => LyraHandlers(
        onReady: _onReady,
        onDocument: (document) {
          _known = document;
          _knownBehind = false;
        },
        onChanged: (change) {
          if (change.data == null) _knownBehind = true;
          widget.onChanged?.call(change);
        },
        onFocusChanged: (focused) => widget.onFocusChanged?.call(focused),
        onHeightChanged: (height) => widget.onHeightChanged?.call(height),
        onCaret: (caret) => widget.onCaret?.call(caret),
        onError: (error) {
          if (error.code == LyraErrorCode.tooLarge) _knownBehind = true;
          _report(error);
        },
        onPickImage: widget.onPickImage,
        onUpload: widget.onUpload,
        onResolveAsset: widget.onResolveAsset,
      );

  /// The page is ready: the licence key and the document (the last known one, else the initial one) go first, then
  /// the settings its address did not have (it could not carry them, or they changed since), then the app hears it.
  void _onReady(LyraReadyInfo info) {
    _page = _PageState.ready;
    _arriving = false;
    if (widget.licenseKey != null) _send(_controller.setLicenseKey(widget.licenseKey));
    final document = _known ?? LyraData(widget.initialData, widget.format);
    if (document.data case final data?) _send(_controller.setData(data, format: document.format));
    if (widget.theme != _inAddress.theme) _send(_controller.setTheme(widget.theme));
    if (widget.readOnly != _inAddress.readOnly) _send(_controller.setReadOnly(widget.readOnly));
    // Null is the editor's default language, English.
    final language = widget.language ?? 'en';
    if (widget.language != _inAddress.language && language != info.language) _send(_controller.setLocale(language));
    widget.onReady?.call(info);
  }

  /// Waits for a request the widget made itself, reporting its failure.
  void _send(Future<void> request) {
    unawaited(request.catchError((Object error) => _report(error is LyraBridgeError ? error : LyraBridgeError(LyraErrorCode.failed, '$error'))));
  }

  /// Gives [error] to [LyraEditor.onError], unless the widget is gone.
  void _report(LyraBridgeError error) {
    if (mounted) widget.onError?.call(error);
  }

  /// The controller's state changed: rebuild when the widget follows the editor's height.
  void _onControllerChanged() {
    if (widget.growWithContent && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(LyraEditor old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller ?? _ownController, widget.controller ?? _ownController)) {
      final previous = old.controller ?? _ownController!;
      final known = _known?.data;
      final sameDocument = _sameJson(old.initialData, widget.initialData) || (known != null && _sameJson(known, widget.initialData));
      final kept = sameDocument && _controller.takeOver(previous, _channel, _handlers());
      previous.removeListener(_onControllerChanged);
      previous.disconnect(_channel);
      if (old.controller == null && widget.controller != null) {
        _ownController?.dispose();
        _ownController = null;
      }
      _controller.addListener(_onControllerChanged);
      if (!kept) {
        // Another document, or another editor has the previous controller by now: the page shown says nothing to the new
        // one, and is loaded again.
        _stale = true;
        if (!sameDocument) _known = null;
        _controller.connect(_channel, _handlers());
        unawaited(_load());
        return;
      }
    }
    // Another editor has the controller by now.
    if (!_connected) return;
    _controller.updateHandlers(_handlers());
    final reload = old.hostPage != widget.hostPage ||
        old.format != widget.format ||
        old.label != widget.label ||
        old.showToolbar != widget.showToolbar ||
        old.growWithContent != widget.growWithContent;
    // An iOS asset page can't take these settings at all: reloading it would change nothing.
    final unchangeable = _isIosAssetPage && old.hostPage == widget.hostPage;
    if (reload && !unchangeable) {
      unawaited(_reloadKeepingDocument());
      return;
    }
    // A page that is not ready yet gets them when it is.
    if (!_controller.isReady) return;
    if (old.readOnly != widget.readOnly) _send(_controller.setReadOnly(widget.readOnly));
    if (old.theme != widget.theme) _send(_controller.setTheme(widget.theme));
    if (old.licenseKey != widget.licenseKey) _send(_controller.setLicenseKey(widget.licenseKey));
    // Null is the editor's default language, English.
    if (old.language != widget.language) _send(_controller.setLocale(widget.language ?? 'en'));
  }

  /// Whether the host page is an asset loaded without its address settings (iOS, where `loadFlutterAsset` can't carry
  /// a query).
  bool get _isIosAssetPage => widget.hostPage.url == null && defaultTargetPlatform != TargetPlatform.android;

  /// Reloads the page with the new settings, keeping the document: read first, so edits still waiting for their change
  /// event are kept too. When it can't be read the page gets the last known document; when none is known, or the page
  /// has a later one it did not send, the page is left as it is.
  Future<void> _reloadKeepingDocument() async {
    if (_reading) return;
    _reading = true;
    try {
      while (_connected && _controller.isReady) {
        try {
          // The answer becomes the last known document (onDocument), which the reloaded page gets.
          await _controller.getData(format: LyraFormat.json);
          break;
        } on LyraBridgeError catch (error) {
          // Destroyed: the page started again or went away meanwhile, so there is nothing left to read. Or the app disposed
          // the controller and gave another one, which is asked again.
          if (error.code == LyraErrorCode.destroyed) continue;
          if (_known == null || _knownBehind) {
            _report(LyraBridgeError(error.code, 'The document could not be read, so the page is not loaded again: ${error.message}'));
            return;
          }
          _report(error);
          break;
        }
      }
    } finally {
      _reading = false;
    }
    if (_connected) await _load();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.disconnect(_channel);
    _ownController?.dispose();
    _focus.dispose();
    // The page lives until the WebView is cleaned up; it has no one to talk to any more.
    _webView.removeJavaScriptChannel(lyraChannelName).ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget view = Focus(focusNode: _focus, child: WebViewWidget(controller: _webView));
    if (widget.growWithContent) {
      // The same widgets before and after the height is known, so the WebView stays in place.
      final height = _controller.contentHeight;
      view = LimitedBox(maxHeight: height ?? _heightUntilKnown, child: SizedBox(height: height, child: view));
    }
    final label = widget.label?.trim();
    return Semantics(container: true, label: label == null || label.isEmpty ? null : label, child: view);
  }
}
