import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../bridge/lyra_channel.dart';
import '../bridge/lyra_handlers.dart';
import '../model/lyra_events.dart';
import '../model/lyra_images.dart';
import '../model/lyra_options.dart';
import '../protocol/lyra_bridge_error.dart';
import '../protocol/lyra_limits.dart';
import '../protocol/lyra_message.dart';
import '../protocol/parse_message.dart';

/// An asset id as the page accepts it.
final RegExp _assetId = RegExp(r'^[\w.:/@+=~-]{1,256}$');

/// A copy of the JSON value [value]: the app may change the document it gave or was given.
Object? _copyJson(Object? value) => switch (value) {
      Map<String, Object?>() => {for (final MapEntry(:key, :value) in value.entries) key: _copyJson(value)},
      List<Object?>() => [for (final item in value) _copyJson(item)],
      _ => value,
    };

/// A request waiting for its reply (or, before the page is ready, to be sent).
final class _Pending {
  /// A request for [method] with [params], settled through [completer], failed by [timer] when no reply comes.
  _Pending(this.method, this.params, this.completer);

  /// The method.
  final String method;

  /// Its parameters.
  final Map<String, Object?> params;

  /// Settles the caller's future.
  final Completer<Object?> completer;

  /// The document a `setData` sent, as it was then.
  LyraData? document;

  /// Fails the request when no reply comes in time; started when the request is made.
  Timer? timer;

  /// Settles the request with [error] (once) and stops its timer.
  void fail(LyraBridgeError error) {
    timer?.cancel();
    if (!completer.isCompleted) completer.completeError(error);
  }

  /// Settles the request with [result] (once) and stops its timer.
  void succeed(Object? result) {
    timer?.cancel();
    if (!completer.isCompleted) completer.complete(result);
  }
}

/// One load of a page, to tell the answers it asked for from those of an earlier load, which numbered its requests from
/// `p1` too.
final class _PageLoad {
  /// A load driven by [driver].
  _PageLoad(this.driver);

  /// The controller that answers the page: another one once that took over, null when the page is gone.
  LyraEditorController? driver;
}

/// Drives a Lyra editor in a WebView from Dart: reads and sets the document, runs commands for a native toolbar,
/// and keeps the watched commands' states ([commands]), focus and height, notifying its listeners when they change.
///
/// Requests made before the page is ready wait for it, so `setData` right after building works. Every request fails
/// with a [LyraBridgeError] (`timeout` after [requestTimeout], `destroyed` when the editor goes away, or the page's own
/// error); nothing the page sends is thrown into the app: malformed messages go to `LyraHandlers.onError`.
class LyraEditorController extends ChangeNotifier {
  /// A controller; [requestTimeout] limits each request from the moment it is made, [limits] what is accepted.
  LyraEditorController({this.requestTimeout = const Duration(seconds: 30), this.limits = LyraLimits.standard});

  /// How long a request waits for its reply, counted from when it is made (also while it waits for the page).
  final Duration requestTimeout;

  /// The limits on messages and pictures, the page's by default.
  final LyraLimits limits;

  /// The way to the page, while one is connected.
  LyraChannel? _channel;

  /// What the app does with the page's events and picture requests.
  LyraHandlers _handlers = const LyraHandlers();

  /// Requests sent to the page, by id, waiting for their replies.
  final Map<String, _Pending> _sent = {};

  /// Requests made before the page was ready, in order.
  final Queue<_Pending> _queue = Queue();

  /// The page load now connected: another one with every [connect], so an answer worked out for an earlier page is never
  /// sent to a reloaded one.
  late _PageLoad _page = _PageLoad(this);

  /// The number of the last request id (`n1`, `n2`…).
  int _lastId = 0;

  /// Whether the connected page has said `ready`; stays when the controller is disposed, for [takeOver].
  bool _ready = false;

  /// Whether [dispose] was called.
  bool _disposed = false;

  /// Why the connected page can't answer ([fail]), or null when it can.
  LyraBridgeError? _failure;

  /// What the page said when it became ready.
  LyraReadyInfo? _readyInfo;

  /// The watched commands' states.
  Map<String, LyraCommandState> _commands = const {};

  /// The commands the app asked to watch, sent again when a reloaded page becomes ready.
  List<String> _watched = const [];

  /// Whether the editor has focus.
  bool _focused = false;

  /// The editor's height in CSS pixels.
  double? _height;

  /// Whether the page is connected and ready: requests go straight to it.
  bool get isReady => _ready && !_disposed;

  /// What the page said when it became ready, or null before.
  LyraReadyInfo? get readyInfo => _readyInfo;

  /// The watched commands' states (see [watchCommands]), by command name; updated as they change.
  Map<String, LyraCommandState> get commands => _commands;

  /// Whether the editor has focus.
  bool get hasFocus => _focused && !_disposed;

  /// The editor's height in CSS pixels, once known.
  double? get contentHeight => _height;

  // ------------------------------------------------------------------ requests

  /// The document, in [format] (default: the format the editor was loaded with).
  Future<LyraData> getData({LyraFormat? format}) async {
    final result = await _request('getData', {'format': ?format?.name});
    if (result is Map<String, Object?>) {
      final read = LyraFormat.parse(result['format']);
      if (read != null) return LyraData(result['data'], read);
    }
    throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'getData answered no document');
  }

  /// Replaces the document: [data] is a JSON document (a `Map`) or HTML (a `String`), in [format] (default: the
  /// editor's). No change event follows, so writing back what you read loops nowhere.
  Future<void> setData(Object data, {LyraFormat? format}) async {
    await _request('setData', {'data': data, 'format': ?format?.name});
  }

  /// Runs the editor command [command] (`bold`, `undo`, `bulletedList`…) with [args]; true when it ran.
  Future<bool> execute(String command, [List<Object?> args = const []]) async {
    final result = await _request('execute', {'command': command, if (args.isNotEmpty) 'args': args});
    return result is Map<String, Object?> && result['done'] == true;
  }

  /// Watches [commandNames]: their states come in [commands] and listeners hear when one changes. Kept across page
  /// reloads. Returns the states now.
  Future<Map<String, LyraCommandState>> watchCommands(List<String> commandNames) async {
    _watched = List.unmodifiable(commandNames);
    final result = await _request('watchCommands', {'commands': _watched});
    final states = result is Map<String, Object?> ? LyraCommandState.mapFromJson(result['commands']) : null;
    if (states == null) throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'watchCommands answered no states');
    _setCommands(states);
    return states;
  }

  /// Moves focus to the editing area. The WebView gets the app's focus first ([LyraChannel.focus]), so a text field
  /// that had it loses it, and the on-screen keyboard types in the editor.
  Future<void> focus() => _request('focus', const {});

  /// Makes the editor read-only or editable.
  Future<void> setReadOnly(bool readOnly) => _request('setReadOnly', {'readOnly': readOnly});

  /// Sets the editor's colour theme.
  Future<void> setTheme(LyraTheme theme) => _request('setTheme', {'theme': theme.name});

  /// Sets the editor's language (`en`, `nl`…): the editor is rebuilt in it with its content, and command labels follow.
  Future<void> setLocale(String language) => _request('setLocale', {'language': language});

  /// Sets the Lyra licence key (null for none), for a page on a real host. `LyraEditor` sends its `licenseKey` itself, to
  /// every page it loads. The page checks the key itself, and never sends it anywhere.
  Future<void> setLicenseKey(String? key) => _request('setLicenseKey', {'key': key});

  /// Inserts [images] at the selection; returns how many went in (pictures of a type the editor doesn't accept are
  /// left out). Bytes may have about 15 MiB together ([LyraLimits]), else the request fails with `tooLarge`: give
  /// stored pictures instead ([LyraImage.asset]).
  Future<int> insertImages(List<LyraImage> images) async {
    _checkImages(images);
    final result = await _request('insertImage', {'images': images.map((image) => image.toJson()).toList()});
    final inserted = result is Map<String, Object?> ? result['inserted'] : null;
    return inserted is int ? inserted : 0;
  }

  /// Sends a request (or queues it until the page is ready) and waits for its result.
  Future<Object?> _request(String method, Map<String, Object?> params) {
    if (_disposed) return Future.error(const LyraBridgeError(LyraErrorCode.destroyed, 'The controller was disposed'));
    if (_failure case final failure?) return Future.error(failure);
    final pending = _Pending(method, params, Completer<Object?>());
    pending.timer = Timer(requestTimeout, () {
      _queue.remove(pending);
      _sent.removeWhere((_, value) => identical(value, pending));
      pending.fail(LyraBridgeError(LyraErrorCode.timeout, '$method got no reply in ${requestTimeout.inMilliseconds} ms'));
    });
    if (_ready && _channel != null) {
      _send(pending);
    } else {
      _queue.add(pending);
    }
    return pending.completer.future;
  }

  /// Sends [pending] to the page under a new id.
  void _send(_Pending pending) {
    final channel = _channel!;
    final id = 'n${++_lastId}';
    final String text;
    try {
      text = LyraRequest(id: id, method: pending.method, params: pending.params).encode();
    } on JsonUnsupportedObjectError {
      pending.fail(LyraBridgeError(LyraErrorCode.invalidParams, '${pending.method}: the params are not JSON'));
      return;
    }
    if (text.length > limits.maxMessageLength) {
      pending.fail(LyraBridgeError(LyraErrorCode.tooLarge, '${pending.method}: the request is longer than ${limits.maxMessageLength} characters'));
      return;
    }
    if (pending.method == 'setData') pending.document = _documentOf(pending.params);
    _sent[id] = pending;
    unawaited(_transmit(channel, text, id, pending));
  }

  /// The document in the [params] of a `setData`. Without a format the page takes a string as HTML, an object as JSON.
  LyraData _documentOf(Map<String, Object?> params) {
    final data = params['data'];
    return LyraData(_copyJson(data), LyraFormat.parse(params['format']) ?? (data is String ? LyraFormat.html : LyraFormat.json));
  }

  /// Sends [text] (for `focus`, once the WebView has the app's focus); when [channel] can't take it, [pending] fails.
  Future<void> _transmit(LyraChannel channel, String text, String id, _Pending pending) async {
    try {
      if (pending.method == 'focus') {
        await channel.focus();
        // The page went away meanwhile (another controller may have taken the request over).
        if (pending.completer.isCompleted) return;
      }
      await channel.send(text);
    } catch (error) {
      _sent.remove(id);
      pending.fail(LyraBridgeError(LyraErrorCode.failed, '${pending.method} could not be sent: $error'));
    }
  }

  // ------------------------------------------------------------------ connection

  /// Connects a page through [channel] (called by `LyraEditor` when its page starts loading, and again when it
  /// reloads), with the app's [handlers]. Requests sent to an earlier page fail with `destroyed`; queued ones wait
  /// for this page's `ready`.
  void connect(LyraChannel channel, LyraHandlers handlers) {
    if (_disposed) return;
    _failSent('The page was reloaded');
    _leavePage();
    _channel = channel;
    _handlers = handlers;
    _failure = null;
    _notReady();
  }

  /// Takes over the page [previous] drives through [channel], as it is: with its command states, focus and height, the
  /// requests it has yet to answer and the pictures it waits for. The page is not loaded again, and `onReady` not called
  /// again. Requests that wait for a page to be ready stay with the controller they were made on. [previous] may be
  /// disposed already. False, with nothing changed, when it drives another page by now.
  bool takeOver(LyraEditorController previous, LyraChannel channel, LyraHandlers handlers) {
    if (_disposed || !identical(previous._channel, channel)) return false;
    connect(channel, handlers);
    _page = previous._page..driver = this;
    _sent.addAll(previous._sent);
    previous._sent.clear();
    // The page answers by id: go on counting after the ids it may still answer.
    _lastId = max(_lastId, previous._lastId);
    _ready = previous._ready;
    _focused = previous._focused;
    _readyInfo = previous._readyInfo;
    _commands = previous._commands;
    _height = previous._height;
    if (_watched.isEmpty) _watched = previous._watched;
    final failure = previous._failure;
    previous.disconnect(channel);
    if (failure != null) {
      fail(channel, failure);
    } else if (_ready) {
      _watchAgain();
      _sendQueued();
      _notifySoon();
    }
    return true;
  }

  /// Replaces the handlers (the widget was rebuilt with other callbacks). A disposed controller takes none.
  void updateHandlers(LyraHandlers handlers) {
    if (!_disposed) _handlers = handlers;
  }

  /// Disconnects [channel] (its widget went away); requests sent through it fail with `destroyed`.
  void disconnect(LyraChannel channel) {
    if (!identical(channel, _channel)) return;
    _channel = null;
    _leavePage();
    _handlers = const LyraHandlers();
    _failure = null;
    _failSent('The editor went away');
    _notReady();
  }

  /// Leaves the page load for a new one; it gets no more answers, unless another controller took it over.
  void _leavePage() {
    if (identical(_page.driver, this)) _page.driver = null;
    _page = _PageLoad(this);
  }

  /// Whether [channel] is the page connected now: a controller drives one page at a time.
  bool isConnectedTo(LyraChannel channel) => !_disposed && identical(channel, _channel);

  /// The page behind [channel] could not be loaded: the requests that wait for it fail with [error], and later ones too,
  /// until a page is connected again (or this one gets ready after all).
  void fail(LyraChannel channel, LyraBridgeError error) {
    if (!isConnectedTo(channel)) return;
    _failure = error;
    final waiting = [..._sent.values, ..._queue];
    _sent.clear();
    _queue.clear();
    for (final pending in waiting) {
      pending.fail(error);
    }
    _notReady();
  }

  /// The page is not ready or focused any more.
  void _notReady() {
    if (!_ready && !_focused) return;
    _ready = false;
    _focused = false;
    _notifySoon();
  }

  /// Tells the listeners right after: the widget connects and disconnects while Flutter builds, when they may not
  /// rebuild.
  void _notifySoon() => scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });

  /// Asks a ready page for the watched commands, unless it watches them already or a waiting request asks it.
  void _watchAgain() {
    if (_watched.isEmpty || _queue.any((pending) => pending.method == 'watchCommands') || _sameNames(_commands.keys, _watched)) return;
    unawaited(watchCommands(_watched).then((_) {}, onError: _reportAny));
  }

  /// Sends a ready page the requests that waited for it, in order.
  void _sendQueued() {
    while (_queue.isNotEmpty && _ready && _channel != null) {
      _send(_queue.removeFirst());
    }
  }

  /// Fails every request sent to the page (not the queued ones) with `destroyed`.
  void _failSent(String why) {
    final sent = _sent.values.toList();
    _sent.clear();
    for (final pending in sent) {
      pending.fail(LyraBridgeError(LyraErrorCode.destroyed, '${pending.method}: $why'));
    }
  }

  /// Takes one message from the page (the widget calls it with what the page's `LyraNative.postMessage` sends).
  /// Malformed messages go to `onError`, and a malformed request is answered with its error. A message [from] another
  /// channel than the connected one is dropped: it comes from the page of an editor that was replaced.
  void receive(String raw, {LyraChannel? from}) {
    if (_disposed || _channel == null || (from != null && !identical(from, _channel))) return;
    final LyraMessage message;
    try {
      message = parseLyraMessage(raw, limits);
    } on LyraBridgeError catch (error) {
      if (error.id != null) _reply(LyraReply.failure(error.id!, LyraErrorInfo(error.code, error.message)));
      _report(error);
      return;
    }
    switch (message) {
      case LyraEvent():
        _onEvent(message);
      case LyraReply():
        _onReply(message);
      case LyraRequest():
        unawaited(_answer(message, _page));
    }
  }

  /// Settles the request a reply answers.
  void _onReply(LyraReply reply) {
    final pending = reply.id is String ? _sent.remove(reply.id) : null;
    if (pending == null) {
      _report(const LyraBridgeError(LyraErrorCode.invalidMessage, 'A reply to no open request'));
      return;
    }
    if (reply.ok) {
      final document = pending.document ?? (pending.method == 'getData' ? _documentRead(reply.result) : null);
      if (document != null) _handlers.onDocument?.call(document);
      pending.succeed(reply.result);
    } else {
      pending.fail(LyraBridgeError(reply.error!.code, reply.error!.message));
    }
  }

  /// The document in a `getData` answer; null for HTML from an editor that works in JSON, and for a malformed answer.
  LyraData? _documentRead(Object? result) {
    if (result is! Map<String, Object?> || result['data'] == null) return null;
    final format = LyraFormat.parse(result['format']);
    if (format == null || (format == LyraFormat.html && _readyInfo?.format != LyraFormat.html)) return null;
    return LyraData(_copyJson(result['data']), format);
  }

  /// Handles an event: updates the state and calls the handlers. Unknown events are ignored (a newer page may send
  /// more); malformed known ones are reported.
  void _onEvent(LyraEvent event) {
    void malformed() => _report(LyraBridgeError(LyraErrorCode.invalidMessage, 'A malformed ${event.event} event'));
    switch (event.event) {
      case 'ready':
        final info = LyraReadyInfo.fromJson(event.data);
        if (info == null) return malformed();
        _ready = true;
        _failure = null;
        _readyInfo = info;
        _commands = Map.unmodifiable(info.commands);
        _height = info.height ?? _height;
        // A reloaded page forgets what was watched.
        _watchAgain();
        _handlers.onReady?.call(info);
        _sendQueued();
        notifyListeners();
      case 'change':
        final change = LyraChange.fromJson(event.data);
        if (change == null) return malformed();
        if (change.data != null) _handlers.onDocument?.call(LyraData(_copyJson(change.data), _readyInfo?.format ?? LyraFormat.json));
        _handlers.onChanged?.call(change);
      case 'commandState':
        final data = event.data;
        final states = data is Map<String, Object?> ? LyraCommandState.mapFromJson(data['commands']) : null;
        if (states == null) return malformed();
        _setCommands(states);
      case 'focus':
        final data = event.data;
        final focused = data is Map<String, Object?> ? data['focused'] : null;
        if (focused is! bool) return malformed();
        final changed = focused != _focused;
        _focused = focused;
        _handlers.onFocusChanged?.call(focused);
        if (changed) notifyListeners();
      case 'height':
        final data = event.data;
        final height = data is Map<String, Object?> ? data['height'] : null;
        if (!isCssLength(height)) return malformed();
        _height = (height as num).toDouble();
        _handlers.onHeightChanged?.call(_height!);
        notifyListeners();
      case 'caret':
        final caret = LyraCaret.fromJson(event.data);
        if (caret == null) return malformed();
        _handlers.onCaret?.call(caret);
      case 'error':
        final data = event.data;
        final code = data is Map<String, Object?> ? data['code'] : null;
        final message = data is Map<String, Object?> ? data['message'] : null;
        if (code is! String) return malformed();
        _report(LyraBridgeError(code, message is String ? message : ''));
    }
  }

  /// Whether [a] and [b] hold the same names.
  bool _sameNames(Iterable<String> a, List<String> b) => setEquals(a.toSet(), b.toSet());

  /// Replaces the command states and notifies, when they differ.
  void _setCommands(Map<String, LyraCommandState> states) {
    if (mapEquals(states, _commands)) return;
    _commands = Map.unmodifiable(states);
    notifyListeners();
  }

  // ------------------------------------------------------------------ the page's requests

  /// Answers one of the page's requests from the hooks; a hook that throws is answered with an error. The answer goes
  /// only to the page load that asked ([page]), through the controller that drives it by then, and one longer than the
  /// page accepts becomes a `tooLarge` error (the page would drop it unread and wait for an answer until its own timeout).
  Future<void> _answer(LyraRequest request, _PageLoad page) async {
    LyraReply reply;
    try {
      reply = LyraReply.success(request.id, await _resolve(request));
    } on LyraBridgeError catch (error) {
      reply = LyraReply.failure(request.id, LyraErrorInfo(error.code, _short(error.message)));
    } catch (error) {
      reply = LyraReply.failure(request.id, LyraErrorInfo(LyraErrorCode.failed, _short('${request.method}: $error')));
    }
    final driver = page.driver;
    if (driver == null || driver._disposed) return;
    if (reply.ok && reply.encode().length > limits.maxMessageLength) {
      reply = LyraReply.failure(request.id, LyraErrorInfo(LyraErrorCode.tooLarge, '${request.method}: the answer is longer than ${limits.maxMessageLength} characters'));
    }
    driver._reply(reply);
  }

  /// The result of one of the page's requests.
  Future<Object?> _resolve(LyraRequest request) async {
    final params = request.params;
    switch (request.method) {
      case 'pickImage':
        final hook = _handlers.onPickImage;
        if (hook == null) throw const LyraBridgeError(LyraErrorCode.unknownMethod, 'The app has no picture picker');
        final accept = params['accept'];
        final multiple = params['multiple'];
        if (accept is! List<Object?> || accept.any((type) => type is! String) || multiple is! bool) {
          throw const LyraBridgeError(LyraErrorCode.invalidParams, 'pickImage needs accept (a list of types) and multiple');
        }
        final images = await hook(LyraPickOptions(accept: List.unmodifiable(accept.cast<String>()), multiple: multiple));
        if (images == null || images.isEmpty) return null;
        _checkImages(images);
        return {'images': images.map((image) => image.toJson()).toList()};
      case 'upload':
        final hook = _handlers.onUpload;
        if (hook == null) throw const LyraBridgeError(LyraErrorCode.unknownMethod, 'The app stores no pictures');
        final name = params['name'];
        final type = params['type'];
        final data = params['data'];
        if (name is! String || type is! String || data is! String) {
          throw const LyraBridgeError(LyraErrorCode.invalidParams, 'upload needs name, type and data');
        }
        // Base64 of more than the limit is refused before it is decoded.
        if (data.length > (limits.maxImageBytes + 2) ~/ 3 * 4) {
          throw LyraBridgeError(LyraErrorCode.tooLarge, 'A picture may have at most ${limits.maxImageBytes} bytes');
        }
        final Uint8List bytes;
        try {
          bytes = base64Decode(data);
        } on FormatException {
          throw const LyraBridgeError(LyraErrorCode.invalidParams, "upload's data is not base64");
        }
        final stored = await hook(LyraUpload(name: name, type: type, bytes: bytes));
        if (!_assetId.hasMatch(stored.assetId)) {
          throw const LyraBridgeError(LyraErrorCode.failed, 'onUpload gave an asset id the page refuses');
        }
        return {'assetId': stored.assetId, 'url': ?stored.url};
      case 'resolveAsset':
        final hook = _handlers.onResolveAsset;
        if (hook == null) throw const LyraBridgeError(LyraErrorCode.unknownMethod, 'The app resolves no pictures');
        final assetId = params['assetId'];
        if (assetId is! String) throw const LyraBridgeError(LyraErrorCode.invalidParams, 'resolveAsset needs an assetId');
        final url = await hook(assetId);
        if (url == null) throw LyraBridgeError(LyraErrorCode.failed, 'No URL for $assetId');
        return {'url': url};
      default:
        throw LyraBridgeError(LyraErrorCode.unknownMethod, 'The app does not answer ${request.method}');
    }
  }

  /// Refuses too many pictures, too large ones, or more bytes together than one message can carry, before they are
  /// encoded.
  void _checkImages(List<LyraImage> images) {
    if (images.length > limits.maxImages) {
      throw LyraBridgeError(LyraErrorCode.invalidParams, 'At most ${limits.maxImages} pictures at once');
    }
    var characters = 0;
    for (final image in images.whereType<LyraFileImage>()) {
      if (image.bytes.length > limits.maxImageBytes) {
        throw LyraBridgeError(LyraErrorCode.tooLarge, 'A picture may have at most ${limits.maxImageBytes} bytes');
      }
      // Base64: 4 characters for every 3 bytes.
      characters += (image.bytes.length + 2) ~/ 3 * 4;
    }
    if (characters > limits.maxMessageLength) {
      throw LyraBridgeError(LyraErrorCode.tooLarge,
          'Pictures given as bytes may have at most about ${limits.maxMessageLength ~/ 4 * 3} bytes together; give stored pictures instead (LyraImage.asset)');
    }
  }

  /// Sends a reply to the page (errors sending it are reported).
  void _reply(LyraReply reply) {
    final channel = _channel;
    if (channel == null) return;
    channel.send(reply.encode()).catchError((Object error) => _report(LyraBridgeError(LyraErrorCode.failed, 'A reply could not be sent: $error')));
  }

  /// Gives [error] to the app's `onError`.
  void _report(LyraBridgeError error) => _handlers.onError?.call(error);

  /// Reports an error from an internal request.
  void _reportAny(Object error) => _report(error is LyraBridgeError ? error : LyraBridgeError(LyraErrorCode.failed, '$error'));

  /// [text] cut to the 1000 characters an error message may have.
  String _short(String text) => text.length > 1000 ? text.substring(0, 1000) : text;

  @override
  void dispose() {
    _disposed = true;
    final all = [..._sent.values, ..._queue];
    _sent.clear();
    _queue.clear();
    for (final pending in all) {
      pending.fail(const LyraBridgeError(LyraErrorCode.destroyed, 'The controller was disposed'));
    }
    // The channel and the page's state stay, for the controller that takes over from this one ([takeOver]).
    _handlers = const LyraHandlers();
    super.dispose();
  }
}
