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

  /// Drives the editor; without one the widget makes its own.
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
  /// the caret, to keep it in view above the keyboard). Changing it reloads the page.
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

  /// A message could not be read or answered, or a setting could not be sent.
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

/// The state of a [LyraEditor]: the WebView, its channel and the controller's connection.
class _LyraEditorState extends State<LyraEditor> {
  /// The WebView's controller.
  late final WebViewController _webView;

  /// The channel into the page.
  late final WebViewLyraChannel _channel;

  /// The controller the widget made, when the app gave none.
  LyraEditorController? _ownController;

  /// The document read from the page before a reload, set on the reloaded page instead of [LyraEditor.initialData].
  Object? _carried;

  /// The page the WebView was told to load (its query included), for telling the host page from other navigation.
  Uri? _loaded;

  /// The controller in use.
  LyraEditorController get _controller => widget.controller ?? (_ownController ??= LyraEditorController());

  @override
  void initState() {
    super.initState();
    _webView = WebViewController();
    _channel = WebViewLyraChannel(_webView);
    _controller.connect(_channel, _handlers());
    _controller.addListener(_onControllerChanged);
    unawaited(_setUp());
  }

  /// Configures the WebView and loads the host page.
  Future<void> _setUp() async {
    try {
      await _webView.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _webView.addJavaScriptChannel(lyraChannelName, onMessageReceived: (message) => _controller.receive(message.message));
      await _webView.setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _controller.connect(_channel, _handlers()),
        onNavigationRequest: _onNavigationRequest,
      ));
      await _load();
    } catch (error) {
      _report(LyraBridgeError(LyraErrorCode.failed, 'The host page could not be loaded: $error'));
    }
  }

  /// Loads the host page with the widget's settings in its address (on iOS, an asset page can't carry them: the
  /// widget sends theme, read-only and language once the page is ready).
  Future<void> _load() async {
    final settings = widget.pageSettings;
    final page = widget.hostPage;
    if (page.url != null) {
      _loaded = settings.apply(page.url!);
      return _webView.loadRequest(_loaded!);
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      // Android serves Flutter assets at file:///android_asset/flutter_assets/, and keeps a query on such a URL.
      _loaded = settings.apply(Uri.parse('file:///android_asset/flutter_assets/${page.key}'));
      return _webView.loadRequest(_loaded!);
    }
    _loaded = null;
    return _webView.loadFlutterAsset(page.key!);
  }

  /// Lets the WebView load only the host page; anything else (a followed link) goes to [LyraEditor.onOpenLink].
  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri != null && _isHostPage(uri)) return NavigationDecision.navigate;
    if (uri != null && request.isMainFrame) widget.onOpenLink?.call(uri);
    return NavigationDecision.prevent;
  }

  /// Whether [uri] is the host page the widget loaded, with the same settings (its fragment aside): a link to the same
  /// page with another query would reload the editor.
  bool _isHostPage(Uri uri) {
    final loaded = _loaded;
    if (loaded != null) return uri.removeFragment().toString() == loaded.removeFragment().toString();
    // An asset page loaded with loadFlutterAsset: a file URL ending in the asset's key.
    return uri.scheme == 'file' && uri.path.endsWith('/${widget.hostPage.key}');
  }

  /// The handlers the controller calls, from the widget's current callbacks.
  LyraHandlers _handlers() => LyraHandlers(
        onReady: _onReady,
        onChanged: (change) => widget.onChanged?.call(change),
        onFocusChanged: (focused) => widget.onFocusChanged?.call(focused),
        onHeightChanged: (height) => widget.onHeightChanged?.call(height),
        onCaret: (caret) => widget.onCaret?.call(caret),
        onError: _report,
        onPickImage: widget.onPickImage,
        onUpload: widget.onUpload,
        onResolveAsset: widget.onResolveAsset,
      );

  /// The page is ready: the licence key and the initial document go first, then (where the address could not carry them) the settings,
  /// then the app hears it.
  void _onReady(LyraReadyInfo info) {
    if (widget.licenseKey != null) _send(_controller.setLicenseKey(widget.licenseKey));
    // After a reload the document the old page had, else the initial one.
    final data = _carried ?? widget.initialData;
    _carried = null;
    if (data != null) _send(_controller.setData(data, format: widget.format));
    if (_loaded == null) {
      if (widget.theme != LyraTheme.auto) _send(_controller.setTheme(widget.theme));
      if (widget.readOnly) _send(_controller.setReadOnly(true));
      final language = widget.language;
      if (language != null && language != info.language) _send(_controller.setLocale(language));
    }
    widget.onReady?.call(info);
  }

  /// Waits for a request the widget made itself, reporting its failure.
  void _send(Future<void> request) {
    unawaited(request.catchError((Object error) => _report(error is LyraBridgeError ? error : LyraBridgeError(LyraErrorCode.failed, '$error'))));
  }

  /// Gives [error] to [LyraEditor.onError].
  void _report(LyraBridgeError error) => widget.onError?.call(error);

  /// The controller's state changed: rebuild when the widget follows the editor's height.
  void _onControllerChanged() {
    if (widget.growWithContent && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(LyraEditor old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller ?? _ownController, widget.controller ?? _ownController)) {
      final previous = old.controller ?? _ownController!;
      previous.removeListener(_onControllerChanged);
      previous.disconnect(_channel);
      if (old.controller == null && widget.controller != null) {
        _ownController?.dispose();
        _ownController = null;
      }
      _controller.addListener(_onControllerChanged);
      _controller.connect(_channel, _handlers());
      unawaited(_load());
      return;
    }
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
    if (old.readOnly != widget.readOnly) _send(_controller.setReadOnly(widget.readOnly));
    if (old.theme != widget.theme) _send(_controller.setTheme(widget.theme));
    // A page that is not ready yet gets the key when it is.
    if (old.licenseKey != widget.licenseKey && _controller.isReady) _send(_controller.setLicenseKey(widget.licenseKey));
    // Null is the editor's default language, English.
    if (old.language != widget.language) _send(_controller.setLocale(widget.language ?? 'en'));
  }

  /// Whether the host page is an asset loaded without its address settings (iOS, where `loadFlutterAsset` can't carry
  /// a query).
  bool get _isIosAssetPage => widget.hostPage.url == null && defaultTargetPlatform != TargetPlatform.android;

  /// Reloads the page with the new settings, keeping the document: read from the old page (in the new format, edits
  /// still waiting for their change event included) and set on the new one when it is ready.
  Future<void> _reloadKeepingDocument() async {
    if (_controller.isReady) {
      try {
        _carried = (await _controller.getData(format: widget.format)).data;
      } on LyraBridgeError catch (error) {
        _report(error);
      }
    }
    if (mounted) await _load();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.disconnect(_channel);
    _ownController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget view = WebViewWidget(controller: _webView);
    final height = _controller.contentHeight;
    if (widget.growWithContent && height != null) view = SizedBox(height: height, child: view);
    final label = widget.label?.trim();
    return Semantics(container: true, label: label == null || label.isEmpty ? null : label, child: view);
  }
}
