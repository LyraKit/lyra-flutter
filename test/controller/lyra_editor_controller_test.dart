import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor/lyra_editor.dart';

/// A channel that keeps what is sent, as decoded JSON.
class FakeChannel implements LyraChannel {
  /// The messages sent, decoded.
  final List<Map<String, Object?>> sent = [];

  /// When set, sending fails with this error.
  Object? failWith;

  @override
  Future<void> send(String message) async {
    if (failWith != null) throw failWith!;
    sent.add(jsonDecode(message) as Map<String, Object?>);
  }

  @override
  Future<void> focus() async {
    if (failWith != null) throw failWith!;
    sent.add({'focus': 'the WebView'});
  }

  /// The last message sent.
  Map<String, Object?> get last => sent.last;
}

/// The `ready` event as the page sends it.
String readyEvent({Map<String, Object?> commands = const {}, String format = 'json'}) => jsonEncode({
      'v': 1,
      'type': 'event',
      'event': 'ready',
      'data': {'protocol': 1, 'version': '0.71.0', 'editor': 'classic', 'format': format, 'language': 'en', 'commands': commands, 'height': 120},
    });

/// An event as the page sends it.
String event(String name, Object? data) => jsonEncode({'v': 1, 'type': 'event', 'event': name, 'data': data});

/// A successful reply as the page sends it.
String ok(Object? id, Object? result) => jsonEncode({'v': 1, 'type': 'reply', 'id': id, 'ok': true, 'result': result});

/// A failed reply as the page sends it.
String failed(Object? id, String code, String message) =>
    jsonEncode({'v': 1, 'type': 'reply', 'id': id, 'ok': false, 'error': {'code': code, 'message': message}});

/// A request as the page sends it.
String request(Object id, String method, Map<String, Object?> params) =>
    jsonEncode({'v': 1, 'type': 'request', 'id': id, 'method': method, 'params': params});

/// Lets queued microtasks and the fake channel's futures run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeChannel channel;
  late LyraEditorController controller;
  late List<LyraBridgeError> errors;

  /// Connects [controller] with [handlers] and collects errors.
  void connect([LyraHandlers handlers = const LyraHandlers()]) {
    controller.connect(
      channel,
      LyraHandlers(
        onReady: handlers.onReady,
        onDocument: handlers.onDocument,
        onChanged: handlers.onChanged,
        onFocusChanged: handlers.onFocusChanged,
        onHeightChanged: handlers.onHeightChanged,
        onCaret: handlers.onCaret,
        onError: errors.add,
        onPickImage: handlers.onPickImage,
        onUpload: handlers.onUpload,
        onResolveAsset: handlers.onResolveAsset,
      ),
    );
  }

  setUp(() {
    channel = FakeChannel();
    controller = LyraEditorController();
    errors = [];
  });

  tearDown(() => controller.dispose());

  group('requests', () {
    test('wait for ready, are sent in order, and settle with their replies', () async {
      connect();
      final set = controller.setData({'type': 'doc'});
      final got = controller.getData(format: LyraFormat.html);
      await settle();
      expect(channel.sent, isEmpty);
      controller.receive(readyEvent());
      await settle();
      expect(channel.sent.map((m) => m['method']), ['setData', 'getData']);
      expect(channel.sent[0], {'v': 1, 'type': 'request', 'id': 'n1', 'method': 'setData', 'params': {'data': {'type': 'doc'}}});
      expect(channel.sent[1]['params'], {'format': 'html'});
      controller.receive(ok('n1', null));
      controller.receive(ok('n2', {'data': '<p>Hi</p>', 'format': 'html'}));
      await set;
      final data = await got;
      expect(data.data, '<p>Hi</p>');
      expect(data.format, LyraFormat.html);
    });

    test('made before connecting wait for the first page', () async {
      final focused = controller.focus();
      connect();
      controller.receive(readyEvent());
      await settle();
      expect(channel.last['method'], 'focus');
      controller.receive(ok(channel.last['id'], null));
      await focused;
    });

    test('go straight to a ready page', () async {
      connect();
      controller.receive(readyEvent());
      final done = controller.execute('bold');
      await settle();
      expect(channel.last['params'], {'command': 'bold'});
      controller.receive(ok(channel.last['id'], {'done': true}));
      expect(await done, isTrue);
      final withArgs = controller.execute('heading', [2]);
      await settle();
      expect(channel.last['params'], {'command': 'heading', 'args': [2]});
      controller.receive(ok(channel.last['id'], {'done': false}));
      expect(await withArgs, isFalse);
    });

    test('send the settings the page understands', () async {
      connect();
      controller.receive(readyEvent());
      unawaited(controller.setReadOnly(true).catchError((_) {}));
      unawaited(controller.setTheme(LyraTheme.dark).catchError((_) {}));
      unawaited(controller.setLocale('nl').catchError((_) {}));
      unawaited(controller.setLicenseKey('LYRA-1.a.b').catchError((_) {}));
      unawaited(controller.setLicenseKey(null).catchError((_) {}));
      unawaited(controller.insertImages([const LyraImage.asset('photos/1', url: 'https://x.test/1.png')]).catchError((_) => 0));
      await settle();
      expect(channel.sent.map((m) => [m['method'], m['params']]), [
        ['setReadOnly', {'readOnly': true}],
        ['setTheme', {'theme': 'dark'}],
        ['setLocale', {'language': 'nl'}],
        ['setLicenseKey', {'key': 'LYRA-1.a.b'}],
        ['setLicenseKey', {'key': null}],
        ['insertImage', {'images': [{'assetId': 'photos/1', 'url': 'https://x.test/1.png'}]}],
      ]);
    });

    test('fail with the page\'s error', () async {
      connect();
      controller.receive(readyEvent());
      final done = controller.execute('nothing');
      await settle();
      controller.receive(failed(channel.last['id'], 'unknownCommand', 'No command nothing'));
      await expectLater(done, throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'unknownCommand')));
    });

    test('time out, also while waiting for the page', () async {
      // Short for this test only: on a busy CI runner the others' replies can take longer than that.
      controller.dispose();
      controller = LyraEditorController(requestTimeout: const Duration(milliseconds: 50));
      connect();
      await expectLater(controller.focus(), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'timeout')));
      controller.receive(readyEvent());
      await settle();
      expect(channel.sent, isEmpty, reason: 'a request that timed out is not sent later');
    });

    test('fail with destroyed when the page reloads or the controller is disposed', () async {
      connect();
      controller.receive(readyEvent());
      final first = controller.focus();
      await settle();
      connect();
      await expectLater(first, throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'destroyed')));
      expect(controller.isReady, isFalse);
      final queued = controller.focus();
      controller.dispose();
      await expectLater(queued, throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'destroyed')));
      await expectLater(controller.focus(), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'destroyed')));
      controller = LyraEditorController();
    });

    test('fail when the channel can\'t send', () async {
      connect();
      controller.receive(readyEvent());
      channel.failWith = StateError('gone');
      await expectLater(controller.focus(), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'failed')));
    });

    test('focus gives the WebView the focus first', () async {
      connect();
      controller.receive(readyEvent());
      controller.focus().ignore();
      await settle();
      expect(channel.sent, [{'focus': 'the WebView'}, containsPair('method', 'focus')]);
    });

    test('fail at once while the page can\'t be loaded, until another is connected or it gets ready after all', () async {
      final failure = throwsA(isA<LyraBridgeError>().having((e) => e.message, 'message', 'offline'));
      connect();
      final waiting = expectLater(controller.getData(), failure);
      controller.fail(FakeChannel(), const LyraBridgeError('failed', 'of another page'));
      controller.fail(channel, const LyraBridgeError('failed', 'offline'));
      await waiting;
      await expectLater(controller.getData(), failure);
      connect();
      controller.setReadOnly(true).ignore();
      controller.receive(readyEvent());
      await settle();
      expect(channel.last['method'], 'setReadOnly');
      controller.fail(channel, const LyraBridgeError('failed', 'offline'));
      expect(controller.isReady, isFalse);
      controller.receive(readyEvent());
      controller.setReadOnly(false).ignore();
      await settle();
      expect(channel.last['params'], {'readOnly': false});
    });

    test('insertImages refuses pictures that are too large together', () async {
      controller = LyraEditorController(limits: const LyraLimits(maxMessageLength: 400, maxImageBytes: 200));
      connect();
      controller.receive(readyEvent());
      final picture = LyraImage.bytes(name: 'a.png', type: 'image/png', bytes: Uint8List(200));
      await expectLater(
        controller.insertImages([picture, picture]),
        throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'tooLarge').having((e) => e.message, 'message', contains('300 bytes together'))),
      );
      expect(channel.sent, isEmpty);
    });

    test('fail when the params are not JSON or too long', () async {
      controller = LyraEditorController(limits: const LyraLimits(maxMessageLength: 400));
      connect();
      controller.receive(readyEvent());
      await expectLater(controller.setData(Object()), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'invalidParams')));
      await expectLater(controller.setData('x' * 500), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'tooLarge')));
    });

    test('a malformed getData answer fails', () async {
      connect();
      controller.receive(readyEvent());
      final got = controller.getData();
      await settle();
      controller.receive(ok(channel.last['id'], {'data': 1}));
      await expectLater(got, throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'invalidMessage')));
    });
  });

  group('events', () {
    test('ready, change, focus, height and caret reach the handlers and the state', () async {
      final seen = <String>[];
      var notified = 0;
      controller.addListener(() => notified++);
      connect(LyraHandlers(
        onReady: (info) => seen.add('ready ${info.format.name} ${info.language} ${info.version} ${info.height}'),
        onChanged: (change) => seen.add('change ${change.source} ${change.empty} ${change.data} ${change.hasData}'),
        onFocusChanged: (focused) => seen.add('focus $focused'),
        onHeightChanged: (height) => seen.add('height $height'),
        onCaret: (caret) => seen.add('caret ${caret.top}-${caret.bottom}'),
      ));
      controller.receive(readyEvent());
      controller.receive(event('change', {'source': 'input', 'empty': false, 'data': {'type': 'doc'}}));
      controller.receive(event('change', {'source': 'paste', 'empty': true}));
      controller.receive(event('focus', {'focused': true}));
      controller.receive(event('height', {'height': 300}));
      controller.receive(event('caret', {'top': 10, 'bottom': 30}));
      expect(seen, [
        'ready json en 0.71.0 120.0',
        'change input false {type: doc} true',
        'change paste true null false',
        'focus true',
        'height 300.0',
        'caret 10.0-30.0',
      ]);
      expect(controller.isReady, isTrue);
      expect(controller.hasFocus, isTrue);
      expect(controller.contentHeight, 300);
      expect(controller.readyInfo!.editor, 'classic');
      expect(notified, 3);
    });

    test('hasFocus is already the new value in onFocusChanged', () {
      final seen = <(bool, bool)>[];
      connect(LyraHandlers(onFocusChanged: (focused) => seen.add((focused, controller.hasFocus))));
      controller.receive(readyEvent());
      controller.receive(event('focus', {'focused': true}));
      controller.receive(event('focus', {'focused': false}));
      expect(seen, [(true, true), (false, false)]);
    });

    test('nothing is ready or focused after dispose', () {
      final disposed = LyraEditorController();
      disposed.connect(channel, const LyraHandlers());
      disposed.receive(readyEvent());
      disposed.receive(event('focus', {'focused': true}));
      expect((disposed.isReady, disposed.hasFocus), (true, true));
      disposed.dispose();
      expect((disposed.isReady, disposed.hasFocus), (false, false));
    });

    test('commandState updates commands and notifies only on a change', () async {
      var notified = 0;
      connect();
      controller.receive(readyEvent(commands: {
        'bold': {'enabled': true, 'active': false, 'label': 'Bold', 'keystroke': 'Ctrl-b'},
      }));
      controller.addListener(() => notified++);
      expect(controller.commands['bold'], const LyraCommandState(enabled: true, active: false, label: 'Bold', keystroke: 'Ctrl-b'));
      controller.receive(event('commandState', {
        'commands': {'bold': {'enabled': true, 'active': true, 'label': 'Bold', 'keystroke': 'Ctrl-b'}},
      }));
      controller.receive(event('commandState', {
        'commands': {'bold': {'enabled': true, 'active': true, 'label': 'Bold', 'keystroke': 'Ctrl-b'}},
      }));
      expect(controller.commands['bold']!.active, isTrue);
      expect(notified, 1);
    });

    test('watchCommands sets the states and is sent again when a reloaded page is ready', () async {
      connect();
      controller.receive(readyEvent());
      final watched = controller.watchCommands(['bold', 'italic']);
      await settle();
      expect(channel.last['params'], {'commands': ['bold', 'italic']});
      controller.receive(ok(channel.last['id'], {
        'commands': {
          'bold': {'enabled': true, 'active': false, 'label': 'Bold', 'keystroke': null},
          'italic': {'enabled': false, 'active': false, 'label': null, 'keystroke': null},
        },
      }));
      expect((await watched).keys, ['bold', 'italic']);
      expect(controller.commands['italic']!.enabled, isFalse);
      // The page reloads: it watches nothing until told again.
      connect();
      channel.sent.clear();
      controller.receive(readyEvent());
      await settle();
      expect(channel.last['method'], 'watchCommands');
      expect(channel.last['params'], {'commands': ['bold', 'italic']});
    });

    test('the page\'s error event and malformed events go to onError; unknown events are ignored', () {
      connect();
      controller.receive(event('error', {'code': 'tooLarge', 'message': 'pickImage: too big'}));
      controller.receive(event('ready', {'format': 'xml'}));
      controller.receive(event('change', {'source': 1}));
      controller.receive(event('focus', {}));
      controller.receive(event('height', {'height': 'tall'}));
      controller.receive('{"v":1,"type":"event","event":"height","data":{"height":1e999}}');
      controller.receive(event('height', {'height': -1}));
      controller.receive(event('caret', {'top': -5, 'bottom': 3}));
      controller.receive(event('caret', null));
      controller.receive(event('commandState', {'commands': {'bold': {'enabled': 'yes'}}}));
      controller.receive(event('error', {}));
      controller.receive(event('somethingNew', {'x': 1}));
      expect(errors.map((e) => e.code), ['tooLarge', ...List.filled(10, 'invalidMessage')]);
      expect(controller.contentHeight, isNull);
      expect(errors.first.message, 'pickImage: too big');
      expect(controller.isReady, isFalse);
    });

    test('malformed messages go to onError, a malformed request is answered, a stray reply is reported', () async {
      connect();
      controller.receive('not json');
      controller.receive('{"v":1,"type":"request","id":"p1","method":"pickImage","params":{},"extra":1}');
      controller.receive(ok('n99', null));
      controller.receive(ok(5, null));
      await settle();
      expect(errors.map((e) => e.code), ['invalidMessage', 'invalidMessage', 'invalidMessage', 'invalidMessage']);
      expect(channel.last, {'v': 1, 'type': 'reply', 'id': 'p1', 'ok': false, 'error': {'code': 'invalidMessage', 'message': 'The key "extra" is not part of the protocol'}});
    });

    test('onDocument hears the document from changes, setData and getData, but no HTML of a JSON editor', () async {
      final known = <(Object?, LyraFormat)>[];
      connect(LyraHandlers(onDocument: (document) => known.add((document.data, document.format))));
      controller.receive(readyEvent());
      controller.receive(event('change', {'source': 'input', 'empty': false, 'data': {'type': 'doc'}}));
      controller.receive(event('change', {'source': 'input', 'empty': false}));
      controller.setData('<p>a</p>').ignore();
      expect(known, hasLength(1), reason: 'the page has not taken it yet');
      controller.receive(ok('n1', null));
      controller.setData('refused').ignore();
      controller.receive(failed('n2', 'invalidParams', 'refused'));
      controller.getData(format: LyraFormat.html).ignore();
      controller.receive(ok('n3', {'data': '<p>b</p>', 'format': 'html'}));
      controller.getData().ignore();
      controller.receive(ok('n4', {'data': {'type': 'doc', 'content': <Object?>[]}, 'format': 'json'}));
      expect(known.map((document) => document.$2), [LyraFormat.json, LyraFormat.html, LyraFormat.json]);
      expect(known.map((document) => document.$1), [{'type': 'doc'}, '<p>a</p>', {'type': 'doc', 'content': <Object?>[]}]);
    });

    test('messages from another channel than the connected one are ignored', () {
      connect();
      controller.receive(readyEvent(), from: FakeChannel());
      expect(controller.isReady, isFalse);
      expect(controller.isConnectedTo(FakeChannel()), isFalse);
      controller.receive(readyEvent(), from: channel);
      expect(controller.isReady, isTrue);
      expect(controller.isConnectedTo(channel), isTrue);
    });

    test('messages without a connected page are ignored', () {
      controller.receive(readyEvent());
      expect(controller.isReady, isFalse);
      connect();
      controller.disconnect(channel);
      controller.receive(readyEvent());
      expect(controller.isReady, isFalse);
    });
  });

  group('taking over from another controller', () {
    late LyraEditorController next;

    setUp(() => next = LyraEditorController());
    tearDown(() => next.dispose());

    test('gives its page, state and open requests, and the page watches what it did', () async {
      controller.connect(channel, const LyraHandlers());
      controller.receive(readyEvent());
      controller.watchCommands(['bold']).ignore();
      controller.receive(ok('n1', {'commands': {'bold': {'enabled': true, 'active': false}}}));
      await settle();
      final reading = controller.getData();
      await settle();
      final waiting = next.execute('bold');
      final documents = <Object?>[];
      expect(next.takeOver(controller, channel, LyraHandlers(onDocument: (document) => documents.add(document.data), onError: errors.add)), isTrue);
      expect(controller.isReady, isFalse);
      expect(next.isReady, isTrue);
      expect(next.commands.keys, ['bold']);
      expect(next.contentHeight, 120);
      expect(channel.last, containsPair('id', 'n3'));
      next.receive(ok('n2', {'data': {'type': 'doc'}, 'format': 'json'}));
      next.receive(ok('n3', {'done': true}));
      expect((await reading).data, {'type': 'doc'});
      expect(await waiting, isTrue);
      expect(documents, [{'type': 'doc'}]);
      expect(errors, isEmpty);
      // A page that starts again is asked for the same commands.
      next.connect(channel, const LyraHandlers());
      next.receive(readyEvent());
      expect(channel.last, containsPair('params', {'commands': ['bold']}));
    });

    test('gives the page the picture the user was picking', () async {
      final picked = Completer<List<LyraImage>?>();
      controller.connect(channel, LyraHandlers(onPickImage: (_) => picked.future));
      controller.receive(readyEvent());
      controller.receive(request('p1', 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      expect(next.takeOver(controller, channel, const LyraHandlers()), isTrue);
      controller.dispose();
      controller = LyraEditorController();
      picked.complete(null);
      await settle();
      expect(channel.last, containsPair('id', 'p1'));
      expect(channel.last, containsPair('ok', true));
    });

    test('still focuses the page when the WebView gets the focus only then', () async {
      controller.connect(channel, const LyraHandlers());
      controller.receive(readyEvent());
      final focused = controller.focus();
      expect(next.takeOver(controller, channel, const LyraHandlers()), isTrue);
      await settle();
      expect(channel.last, containsPair('method', 'focus'));
      next.receive(ok(channel.last['id'] as String, null));
      await focused;
    });

    test('of a page that can\'t be loaded fails the requests that wait', () async {
      controller.connect(channel, const LyraHandlers());
      controller.fail(channel, const LyraBridgeError(LyraErrorCode.failed, 'no page'));
      final waiting = expectLater(next.getData(), throwsA(isA<LyraBridgeError>().having((e) => e.message, 'message', 'no page')));
      expect(next.takeOver(controller, channel, const LyraHandlers()), isTrue);
      await waiting;
    });

    test('changes nothing when that one drives another page', () {
      controller.connect(channel, const LyraHandlers());
      controller.receive(readyEvent());
      expect(next.takeOver(controller, FakeChannel(), const LyraHandlers()), isFalse);
      expect(controller.isReady, isTrue);
      expect(next.isReady, isFalse);
    });
  });

  group('the page\'s requests', () {
    test('pickImage is answered from onPickImage', () async {
      LyraPickOptions? asked;
      connect(LyraHandlers(onPickImage: (options) {
        asked = options;
        return [
          const LyraImage.asset('photos/1', type: 'image/jpeg'),
          LyraImage.bytes(name: 'a.png', type: 'image/png', bytes: Uint8List.fromList([1, 2, 3])),
        ];
      }));
      controller.receive(request('p1', 'pickImage', {'accept': ['image/png', 'image/jpeg'], 'multiple': true}));
      await settle();
      expect(asked!.accept, ['image/png', 'image/jpeg']);
      expect(asked!.multiple, isTrue);
      expect(channel.last, {
        'v': 1, 'type': 'reply', 'id': 'p1', 'ok': true,
        'result': {
          'images': [
            {'assetId': 'photos/1', 'type': 'image/jpeg'},
            {'file': {'name': 'a.png', 'type': 'image/png', 'data': 'AQID'}},
          ],
        },
      });
    });

    test('pickImage answers null when nothing is picked, and unknownMethod without a hook', () async {
      connect(LyraHandlers(onPickImage: (_) => null));
      controller.receive(request(1, 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      await settle();
      expect(channel.last, {'v': 1, 'type': 'reply', 'id': 1, 'ok': true, 'result': null});
      connect();
      controller.receive(request(2, 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      await settle();
      expect((channel.last['error'] as Map<String, Object?>)['code'], 'unknownMethod');
    });

    test('pickImage refuses bad params, too many and too large pictures', () async {
      controller = LyraEditorController(limits: const LyraLimits(maxImages: 1, maxImageBytes: 2));
      final answers = <List<LyraImage>>[
        [const LyraImage.asset('a'), const LyraImage.asset('b')],
        [LyraImage.bytes(name: 'a.png', type: 'image/png', bytes: Uint8List(3))],
      ];
      connect(LyraHandlers(onPickImage: (_) => answers.removeAt(0)));
      controller.receive(request(1, 'pickImage', {'accept': 'image/png', 'multiple': false}));
      controller.receive(request(2, 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      controller.receive(request(3, 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      await settle();
      expect(channel.sent.map((m) => (m['error'] as Map<String, Object?>)['code']), ['invalidParams', 'invalidParams', 'tooLarge']);
    });

    test('pickImage refuses pictures that are each allowed, but too large together', () async {
      final photo = LyraImage.bytes(name: 'a.jpg', type: 'image/jpeg', bytes: Uint8List(4 * 1000 * 1000));
      connect(LyraHandlers(onPickImage: (_) => [photo, photo, photo, photo]));
      controller.receive(request(1, 'pickImage', {'accept': ['image/jpeg'], 'multiple': true}));
      await settle();
      expect(channel.last['error'], {
        'code': 'tooLarge',
        'message': 'Pictures given as bytes may have at most about 15728640 bytes together; give stored pictures instead (LyraImage.asset)',
      });
    });

    test('upload is answered from onUpload', () async {
      LyraUpload? got;
      connect(LyraHandlers(onUpload: (upload) {
        got = upload;
        return const LyraStoredAsset('uploads/7', url: 'https://x.test/7.png');
      }));
      controller.receive(request('u1', 'upload', {'name': 'p.png', 'type': 'image/png', 'size': 3, 'data': 'AQID'}));
      await settle();
      expect(got!.bytes, [1, 2, 3]);
      expect(got!.name, 'p.png');
      expect(channel.last['result'], {'assetId': 'uploads/7', 'url': 'https://x.test/7.png'});
    });

    test('upload refuses bad data, too much data and asset ids the page refuses', () async {
      controller = LyraEditorController(limits: const LyraLimits(maxImageBytes: 3));
      connect(LyraHandlers(onUpload: (_) => const LyraStoredAsset('bad id with spaces')));
      controller.receive(request(1, 'upload', {'name': 'p.png', 'type': 'image/png', 'size': 3, 'data': '!!!!'}));
      controller.receive(request(2, 'upload', {'name': 'p.png', 'type': 'image/png', 'size': 6, 'data': 'AQIDBAUG'}));
      controller.receive(request(3, 'upload', {'name': 'p.png', 'type': 'image/png', 'size': 3, 'data': 'AQID'}));
      controller.receive(request(4, 'upload', {'name': 'p.png'}));
      await settle();
      expect(channel.sent.map((m) => (m['error'] as Map<String, Object?>)['code']), ['invalidParams', 'tooLarge', 'failed', 'invalidParams']);
    });

    test('resolveAsset is answered from onResolveAsset; none is a failure', () async {
      connect(LyraHandlers(onResolveAsset: (id) async => id == 'known' ? 'https://x.test/known.png' : null));
      controller.receive(request(1, 'resolveAsset', {'assetId': 'known'}));
      controller.receive(request(2, 'resolveAsset', {'assetId': 'unknown'}));
      await settle();
      await settle();
      expect(channel.sent[0]['result'], {'url': 'https://x.test/known.png'});
      expect((channel.sent[1]['error'] as Map<String, Object?>)['code'], 'failed');
    });

    test('a hook that throws is answered with an error; unknown methods with unknownMethod', () async {
      connect(LyraHandlers(
        onResolveAsset: (_) => throw StateError('offline'),
        onUpload: (_) => throw const LyraBridgeError('tooLarge', 'over quota'),
      ));
      controller.receive(request(1, 'resolveAsset', {'assetId': 'a'}));
      controller.receive(request(2, 'upload', {'name': 'p.png', 'type': 'image/png', 'size': 3, 'data': 'AQID'}));
      controller.receive(request(3, 'shareDocument', {}));
      await settle();
      expect(channel.sent.map((m) => m['error']), [
        {'code': 'failed', 'message': 'resolveAsset: Bad state: offline'},
        {'code': 'tooLarge', 'message': 'over quota'},
        {'code': 'unknownMethod', 'message': 'The app does not answer shareDocument'},
      ]);
    });

    test('an answer after the page reloaded through the same channel is not sent to the new page', () async {
      final picked = Completer<List<LyraImage>?>();
      connect(LyraHandlers(onPickImage: (_) => picked.future));
      controller.receive(request('p1', 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      await settle();
      // The widget reconnects the same channel object when its page reloads; the new page numbers from p1 again.
      connect(LyraHandlers(onResolveAsset: (_) => Completer<String?>().future));
      controller.receive(request('p1', 'resolveAsset', {'assetId': 'a'}));
      picked.complete([const LyraImage.asset('photos/1')]);
      await settle();
      expect(channel.sent, isEmpty);
    });

    test('an answer longer than the page accepts becomes a tooLarge error', () async {
      controller = LyraEditorController(limits: const LyraLimits(maxMessageLength: 300));
      connect(LyraHandlers(onResolveAsset: (_) => 'https://x.test/${'a' * 400}.png'));
      controller.receive(request('p1', 'resolveAsset', {'assetId': 'a'}));
      await settle();
      expect(channel.last['ok'], isFalse);
      expect((channel.last['error'] as Map<String, Object?>)['code'], 'tooLarge');
    });

    test('an answer after the page reloaded is not sent to the new page', () async {
      final picked = Completer<List<LyraImage>?>();
      connect(LyraHandlers(onPickImage: (_) => picked.future));
      controller.receive(request(1, 'pickImage', {'accept': ['image/png'], 'multiple': false}));
      await settle();
      final reloaded = FakeChannel();
      controller.connect(reloaded, const LyraHandlers());
      picked.complete(null);
      await settle();
      expect(channel.sent, isEmpty);
      expect(reloaded.sent, isEmpty);
    });
  });
}
