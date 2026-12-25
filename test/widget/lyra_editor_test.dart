import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor/lyra_editor.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../support/fake_webview_platform.dart';

void main() {
  final page = LyraHostPage.url(Uri.parse('https://app.acme.test/lyra/index.html'));
  late FakeWebViewPlatform platform;

  setUp(() => WebViewPlatform.instance = platform = FakeWebViewPlatform());

  /// Shows an editor with [licenseKey].
  Future<void> show(WidgetTester tester, String? licenseKey) async {
    await tester.pumpWidget(LyraEditor(
      hostPage: page,
      initialData: const {'type': 'doc'},
      licenseKey: licenseKey,
    ));
    await tester.pump();
  }

  testWidgets('the page gets the licence key before its document, when it changes, and never in its address', (tester) async {
    await show(tester, 'LYRA-1.a.b');
    // Not ready yet: the page gets only the key it has by then.
    await show(tester, 'LYRA-1.c.d');
    final page = platform.webView..ready();
    await tester.pump();
    expect(page.requests.map((request) => request['method']), ['setLicenseKey', 'setData']);
    expect(page.requests.first['params'], {'key': 'LYRA-1.c.d'});

    await show(tester, null);
    expect(page.requests.last, containsPair('params', {'key': null}));
    expect(page.requests, hasLength(3));
    expect(page.loads, hasLength(1));
    expect(page.loads.single.toString(), isNot(contains('LYRA')));
  });

  group('a controller the app keeps', () {
    late LyraEditorController controller;

    setUp(() => controller = LyraEditorController());
    tearDown(() => controller.dispose());

    /// The app: a line that follows the controller above [editor].
    Widget app(Widget? editor) => Directionality(
          textDirection: TextDirection.ltr,
          child: Column(children: [
            ListenableBuilder(listenable: controller, builder: (context, _) => Text(controller.isReady ? 'ready' : 'not ready')),
            if (editor != null) Expanded(child: editor),
          ]),
        );

    /// An editor of the note [id], whose changes go to [saved].
    LyraEditor note(String id, List<String> saved, {Key? key}) => LyraEditor(
          key: key ?? ValueKey(id),
          hostPage: page,
          controller: controller,
          onChanged: (change) => saved.add('$id: ${change.data}'),
        );

    testWidgets('tells its listeners when the editor goes away or another one takes it', (tester) async {
      await tester.pumpWidget(app(note('A', [])));
      await tester.pump();
      platform.webView.ready();
      await tester.pump();
      expect(find.text('ready'), findsOneWidget);

      await tester.pumpWidget(app(note('B', [])));
      expect(controller.isReady, isFalse);
      await tester.pump();
      expect(find.text('not ready'), findsOneWidget);
      platform.webView.ready();
      await tester.pump();
      expect(find.text('ready'), findsOneWidget);

      await tester.pumpWidget(app(null));
      expect(controller.isReady, isFalse);
      await tester.pump();
      expect(find.text('not ready'), findsOneWidget);
    });

    testWidgets('hears nothing more from the page of an editor that was replaced', (tester) async {
      final saved = <String>[];
      await tester.pumpWidget(app(note('A', saved)));
      await tester.pump();
      final old = platform.webView..ready();
      await tester.pumpWidget(app(note('B', saved)));
      await tester.pump();
      const edited = {'source': 'input', 'empty': false, 'data': 'A edited'};
      old.event('change', edited);
      platform.webView.ready();
      await tester.pump();
      old
        ..event('change', edited)
        ..start()
        ..fail()
        ..finish();
      await tester.pump();
      expect(saved, isEmpty);
      expect(controller.isReady, isTrue);
      platform.webView.event('change', {'source': 'input', 'empty': false, 'data': 'B edited'});
      expect(saved, ['B: B edited']);
    });

    testWidgets('of two editors shown at once drives the last one, also when the other is built again', (tester) async {
      final saved = <String>[];
      Widget both(int build) => app(Column(children: [
            Expanded(child: note('A', saved, key: const Key('first'))),
            if (build > 0) Expanded(child: note('B', saved, key: const Key('second'))),
          ]));
      await tester.pumpWidget(both(0));
      await tester.pump();
      platform.webView.ready();
      await tester.pumpWidget(both(1));
      await tester.pump();
      platform.webView.ready();
      await tester.pumpWidget(both(2));
      platform.webViews.first.event('change', {'source': 'input', 'empty': false, 'data': 'A edited'});
      platform.webView.event('change', {'source': 'input', 'empty': false, 'data': 'B edited'});
      expect(saved, ['B: B edited']);
    });

    testWidgets('that an editor gets instead of another hears nothing from the page loaded before', (tester) async {
      final first = LyraEditorController();
      addTearDown(first.dispose);
      final saved = <String>[];
      Widget editor(String id, LyraEditorController controller) =>
          LyraEditor(hostPage: page, controller: controller, onChanged: (change) => saved.add('$id: ${change.data}'));
      await tester.pumpWidget(editor('A', first));
      await tester.pump();
      platform.webView.ready();
      await tester.pumpWidget(editor('B', controller));
      platform.webView.event('change', {'source': 'input', 'empty': false, 'data': 'A edited'});
      expect(saved, isEmpty);
      platform.webView
        ..ready()
        ..event('change', {'source': 'input', 'empty': false, 'data': 'B edited'});
      expect(saved, ['B: B edited']);
    });

    testWidgets('gives the WebView the focus a text field had', (tester) async {
      final title = FocusNode();
      addTearDown(title.dispose);
      await tester.pumpWidget(app(Column(children: [
        Focus(focusNode: title, child: const SizedBox(height: 10)),
        Expanded(child: note('A', [])),
      ])));
      await tester.pump();
      platform.webView.ready();
      title.requestFocus();
      await tester.pump();
      expect(title.hasFocus, isTrue);
      // Asked of the page only once the WebView has focus.
      controller.focus().ignore();
      expect(platform.webView.requests, isEmpty);
      await tester.pump();
      expect(title.hasFocus, isFalse);
      expect(FocusManager.instance.primaryFocus!.debugLabel, 'FakeWebView');
      expect(platform.webView.requests.single['method'], 'focus');
    });
  });

  group('a host page that can not be loaded', () {
    late LyraEditorController controller;
    late List<LyraBridgeError> errors;

    setUp(() {
      controller = LyraEditorController();
      errors = [];
    });
    tearDown(() => controller.dispose());

    /// Shows an editor and collects its errors.
    Future<FakeWebView> open(WidgetTester tester) async {
      await tester.pumpWidget(LyraEditor(hostPage: page, controller: controller, onError: errors.add));
      await tester.pump();
      return platform.webView;
    }

    /// Expects [request] to fail because the page could not be loaded, for the reason [why].
    Future<void> expectFailed(Future<void> request, String why) =>
        expectLater(request, throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'failed').having((e) => e.message, 'message', contains(why))));

    testWidgets('is reported once, and fails the requests that wait and the later ones', (tester) async {
      final web = (await open(tester))..start();
      final waiting = expectFailed(controller.getData(), 'net::ERR_FILE_NOT_FOUND');
      web.fail(code: -6, description: 'net::ERR_FILE_NOT_FOUND');
      await waiting;
      // The WebView shows its own error page.
      web
        ..start()
        ..finish()
        ..fail();
      await expectFailed(controller.getData(), 'net::ERR_FILE_NOT_FOUND');
      expect(errors.map((e) => e.code), ['failed']);
    });

    testWidgets('is not one whose load was cancelled, or that misses something else than itself', (tester) async {
      final web = (await open(tester))..start();
      web
        ..fail(code: -999)
        ..fail(code: 102)
        ..fail(mainFrame: false)
        ..httpError(404, uri: Uri.parse('https://app.acme.test/favicon.ico'))
        ..finish();
      await tester.pump();
      web
        ..ready()
        ..fail();
      expect(errors, isEmpty);
      expect(controller.isReady, isTrue);
    });

    testWidgets('is one its server refuses', (tester) async {
      // Android says for which address, iOS only that it is the page.
      (await open(tester))
        ..start()
        ..httpError(404, uri: page.url);
      await expectFailed(controller.getData(), 'HTTP 404');
      await tester.pumpWidget(const SizedBox());
      (await open(tester))
        ..start()
        ..httpError(500);
      await expectFailed(controller.getData(), 'HTTP 500');
      expect(errors, hasLength(2));
    });

    testWidgets('is one without its script', (tester) async {
      (await open(tester))
        ..scriptMissing = true
        ..start()
        ..finish();
      await tester.pump();
      expect(errors.single.message, contains('lyra-webview-host.js'));
      await expectFailed(controller.getData(), 'lyra-webview-host.js');
    });
  });

  group('the document', () {
    const typed = {'type': 'doc', 'content': [{'type': 'paragraph'}]};
    late LyraEditorController controller;
    late List<LyraBridgeError> errors;

    setUp(() {
      controller = LyraEditorController(requestTimeout: const Duration(seconds: 5));
      errors = [];
    });
    tearDown(() => controller.dispose());

    /// Shows an editor that starts with an empty document.
    Future<FakeWebView> open(WidgetTester tester, {LyraFormat format = LyraFormat.json}) async {
      await tester.pumpWidget(LyraEditor(
        hostPage: page,
        controller: controller,
        initialData: const {'type': 'doc'},
        format: format,
        onError: errors.add,
      ));
      await tester.pump();
      return platform.webView;
    }

    /// The document the page was given last.
    Object? given(FakeWebView web) => web.requests.lastWhere((request) => request['method'] == 'setData')['params'];

    /// The page's process ends, as iOS does to free memory.
    void end(FakeWebView web) => web.fail(type: WebResourceErrorType.webContentProcessTerminated);

    testWidgets('comes back as last typed when the page\'s process ended', (tester) async {
      final web = (await open(tester))..ready();
      await tester.pump();
      expect(given(web), {'data': {'type': 'doc'}, 'format': 'json'});
      web.event('change', {'source': 'input', 'empty': false, 'data': typed});
      web.silent.add('getData');
      final reading = expectLater(controller.getData(), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'destroyed')));
      await tester.pump();
      end(web);
      await reading;
      expect(controller.isReady, isFalse);
      expect(errors.single.message, contains('process ended'));
      expect(web.loads, hasLength(2));
      web.ready();
      await tester.pump();
      expect(given(web), {'data': typed, 'format': 'json'});
    });

    testWidgets('comes back as the app set it, whatever the app did with its copy since', (tester) async {
      final web = (await open(tester))..ready();
      final document = <String, Object?>{'type': 'doc', 'content': <Object?>[]};
      controller.setData(document).ignore();
      document['type'] = 'changed';
      await tester.pump();
      end(web);
      web.ready();
      await tester.pump();
      expect(given(web), {'data': {'type': 'doc', 'content': <Object?>[]}, 'format': 'json'});
    });

    testWidgets('is not loaded again for ever when the process keeps ending', (tester) async {
      final web = await open(tester);
      for (var i = 0; i < 4; i++) {
        web.ready();
        await tester.pump();
        end(web);
      }
      expect(web.loads, hasLength(4));
      expect(errors, hasLength(4));
      await expectLater(controller.getData(), throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', 'failed')));
    });

    testWidgets('is kept when the page is loaded again for another setting, also when it can not be read', (tester) async {
      final web = (await open(tester))..ready();
      await tester.pump();
      web.event('change', {'source': 'input', 'empty': false, 'data': typed});
      web.silent.add('getData');
      await open(tester, format: LyraFormat.html);
      expect(web.loads, hasLength(1));
      await tester.pump(const Duration(seconds: 5));
      expect(errors.single.code, 'timeout');
      expect(web.loads, hasLength(2));
      web.ready();
      await tester.pump();
      expect(given(web), {'data': typed, 'format': 'json'});
    });

    testWidgets('stays in the page when it can not be read and the page tells of changes without it', (tester) async {
      final web = (await open(tester))..ready();
      await tester.pump();
      // A page made with changeData: false.
      web.event('change', {'source': 'input', 'empty': false});
      web.silent.add('getData');
      await open(tester, format: LyraFormat.html);
      await tester.pump(const Duration(seconds: 5));
      expect(errors.single.message, contains('not loaded again'));
      expect(web.loads, hasLength(1));
    });
  });
}
