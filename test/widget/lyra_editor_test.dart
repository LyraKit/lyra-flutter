import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor/lyra_editor.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewWidget;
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

    testWidgets('that an editor gets with another document hears nothing from the page loaded before', (tester) async {
      final first = LyraEditorController();
      addTearDown(first.dispose);
      final saved = <String>[];
      Widget editor(String id, LyraEditorController controller) =>
          LyraEditor(hostPage: page, controller: controller, initialData: {'type': 'doc', 'id': id}, onChanged: (change) => saved.add('$id: ${change.data}'));
      await tester.pumpWidget(editor('A', first));
      await tester.pump();
      platform.webView.ready();
      await tester.pumpWidget(editor('B', controller));
      platform.webView.event('change', {'source': 'input', 'empty': false, 'data': 'A edited'});
      expect(saved, isEmpty);
      expect(platform.webView.loads, hasLength(2));
      platform.webView
        ..ready()
        ..event('change', {'source': 'input', 'empty': false, 'data': 'B edited'});
      expect(saved, ['B: B edited']);
      await tester.pump();
      expect(platform.webView.requests.last['params'], {'data': {'type': 'doc', 'id': 'B'}, 'format': 'json'});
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

  testWidgets('a page that can not be loaded after a change of the widget is reported', (tester) async {
    final errors = <LyraBridgeError>[];
    Widget editor(LyraHostPage page) => LyraEditor(hostPage: page, onError: errors.add);
    await tester.pumpWidget(editor(page));
    await tester.pump();
    platform.webView
      ..ready()
      ..results['getData'] = {'data': {'type': 'doc'}, 'format': 'json'}
      ..loadError = Exception('no such asset');
    await tester.pumpWidget(editor(const LyraHostPage.asset('assets/missing.html')));
    await tester.pump();
    expect(errors.single.message, contains('could not be loaded: Exception: no such asset'));
  });

  testWidgets('an editor that is gone reports nothing of the requests it had made', (tester) async {
    final errors = <LyraBridgeError>[];
    await tester.pumpWidget(LyraEditor(hostPage: page, initialData: const {'type': 'doc'}, onError: errors.add));
    await tester.pump();
    platform.webView
      ..silent.add('setData')
      ..ready();
    await tester.pump();
    expect(platform.webView.requests.single['method'], 'setData');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(errors, isEmpty);
  });

  group('an editor that grows with its content', () {
    /// Shows one in the app's own scroll view.
    Future<FakeWebView> open(WidgetTester tester) async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(child: LyraEditor(hostPage: page, growWithContent: true)),
      ));
      await tester.pump();
      return platform.webView;
    }

    testWidgets('has a height in a scroll view before the page tells its own', (tester) async {
      final web = await open(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(LyraEditor)), const Size(800, 200));
      final view = tester.element(find.byType(WebViewWidget));
      web.ready(height: 120);
      await tester.pump();
      expect(tester.element(find.byType(WebViewWidget)), same(view));
      expect(tester.getSize(find.byType(LyraEditor)), const Size(800, 120));
      web.event('height', {'height': 900});
      await tester.pump();
      expect(tester.getSize(find.byType(LyraEditor)), const Size(800, 900));
    });
  });

  group('the WebView', () {
    late List<Uri> links;

    setUp(() => links = []);

    /// Shows an editor whose host page is at [url], and collects the links followed.
    Future<FakeWebView> open(WidgetTester tester, String url, {LyraTheme theme = LyraTheme.auto}) async {
      await tester.pumpWidget(LyraEditor(hostPage: LyraHostPage.url(Uri.parse(url)), language: 'nl', theme: theme, onOpenLink: links.add));
      await tester.pump();
      return platform.webView;
    }

    for (final mainFrame in [true, false]) {
      testWidgets('gives a followed link to the app ${mainFrame ? '' : 'also when it asks for a new window'}'.trim(), (tester) async {
        final web = (await open(tester, 'https://app.acme.test/lyra/'))
          ..ready()
          ..finish();
        expect(await web.navigate('https://example.com/', mainFrame: mainFrame), NavigationDecision.prevent);
        expect(links, [Uri.parse('https://example.com/')]);
        // iOS has no address for some.
        expect(await web.navigate('', mainFrame: mainFrame), NavigationDecision.prevent);
        expect(links, hasLength(1));
      });
    }

    testWidgets('loads a host page whose address it writes in another way', (tester) async {
      final web = await open(tester, 'https://app.acme.test');
      expect(web.loads.single.toString(), 'https://app.acme.test?lang=nl');
      expect(await web.navigate('https://app.acme.test/?lang=nl'), NavigationDecision.navigate);
      web
        ..ready()
        ..finish();
      expect(await web.navigate('https://app.acme.test/?lang=nl#top'), NavigationDecision.navigate);
      expect(links, isEmpty);
      expect(await web.navigate('https://app.acme.test/?lang=en'), NavigationDecision.prevent);
      expect(links, hasLength(1));
    });

    testWidgets('follows its server to another address while the page loads, not later', (tester) async {
      const moved = 'https://app.acme.test/lyra/?lang=nl&theme=dark';
      final web = (await open(tester, 'https://app.acme.test/lyra/index.html', theme: LyraTheme.dark))..start();
      expect(await web.navigate(moved), NavigationDecision.navigate);
      web
        // The end of the load that was left.
        ..finish()
        ..start();
      expect(await web.navigate('https://www.acme.test/lyra/?lang=nl&theme=dark'), NavigationDecision.navigate);
      web.finish('https://www.acme.test/lyra/?lang=nl&theme=dark');
      expect(await web.navigate('https://example.com/'), NavigationDecision.prevent);
      expect(await web.navigate(moved), NavigationDecision.prevent);
      expect(await web.navigate('https://www.acme.test/lyra/?lang=nl&theme=dark#top'), NavigationDecision.navigate);
      expect(links, hasLength(2));
      web.ready();
      await tester.pump();
      expect(web.requests, isEmpty);
    });

    testWidgets('gives the page the settings its server left out of the address', (tester) async {
      final web = await open(tester, 'https://app.acme.test/lyra/index.html', theme: LyraTheme.dark);
      expect(await web.navigate('https://app.acme.test/lyra/'), NavigationDecision.navigate);
      web.ready();
      await tester.pump();
      expect(web.requests.map((request) => request['method']), ['setTheme', 'setLocale']);
    });

    testWidgets('on iOS shows an asset page and nothing else', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(LyraEditor(hostPage: const LyraHostPage.asset('assets/lyra/index.html'), readOnly: true, onOpenLink: links.add));
        await tester.pump();
        final web = platform.webView;
        const file = 'file:///private/var/App.app/Frameworks/App.framework/flutter_assets/assets/lyra/index.html';
        expect(await web.navigate(file), NavigationDecision.navigate);
        web.ready();
        await tester.pump();
        // An asset page's address can't carry the settings here.
        expect(web.requests.single, containsPair('method', 'setReadOnly'));
        expect(await web.navigate('https://example.com/', mainFrame: false), NavigationDecision.prevent);
        expect(links, hasLength(1));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('on Android gets an asset page with its settings in the address', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(const LyraEditor(hostPage: LyraHostPage.asset('assets/lyra/index.html'), readOnly: true));
        await tester.pump();
        expect(platform.webView.loads.single.toString(), 'file:///android_asset/flutter_assets/assets/lyra/index.html?readonly=1');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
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

    testWidgets('goes back in the format it was read in, however often the format changed since', (tester) async {
      final web = (await open(tester))..ready();
      await tester.pump();
      web.results['getData'] = {'data': typed, 'format': 'json'};
      await open(tester, format: LyraFormat.html);
      await open(tester);
      await open(tester, format: LyraFormat.html);
      web.ready();
      await tester.pump();
      expect(given(web), {'data': typed, 'format': 'json'});
      expect(errors, isEmpty);
    });

    group('stays in the page when the editor gets another controller', () {
      const change = {'source': 'input', 'empty': false, 'data': typed};

      /// Shows an editor of the same document, driven by [controller].
      Future<FakeWebView> drive(WidgetTester tester, LyraEditorController? controller, {List<Object?>? changes, String? language}) async {
        await tester.pumpWidget(LyraEditor(
          hostPage: page,
          controller: controller,
          // An equal document each time, not the same object.
          initialData: {'type': 'doc', 'content': <Object?>[]},
          language: language,
          onChanged: (change) => changes?.add(change.data),
          onError: errors.add,
        ));
        await tester.pump();
        return platform.webView;
      }

      testWidgets('which is ready, with its commands, focus and height', (tester) async {
        final first = LyraEditorController();
        addTearDown(first.dispose);
        final web = (await drive(tester, first))..ready(height: 120);
        await tester.pump();
        web
          ..event('focus', {'focused': true})
          ..event('commandState', {'commands': {'bold': {'enabled': true, 'active': true}}});
        var heard = 0;
        controller.addListener(() => heard++);
        final early = controller.execute('bold');
        final changes = <Object?>[];
        await drive(tester, controller, changes: changes, language: 'nl');
        expect(web.loads, hasLength(1));
        expect(first.isReady, isFalse);
        expect(controller.isReady, isTrue);
        expect(controller.hasFocus, isTrue);
        expect(controller.contentHeight, 120);
        expect(controller.commands['bold']!.active, isTrue);
        expect(heard, 1);
        await early;
        expect(web.requests.map((request) => request['method']), ['setData', 'execute', 'setLocale']);
        // An edit that was still on its way reaches the app.
        web.event('change', change);
        expect(changes, [typed]);
        expect(errors, isEmpty);
      });

      testWidgets('instead of its own, or its own again', (tester) async {
        final web = (await drive(tester, null))..ready();
        await tester.pump();
        web.event('change', change);
        await drive(tester, controller);
        expect(controller.isReady, isTrue);
        await drive(tester, null);
        expect(web.loads, hasLength(1));
        // The page's process ends: it gets the document as last typed.
        end(web);
        web.ready();
        await tester.pump();
        expect(given(web), {'data': typed, 'format': 'json'});
      });

      testWidgets('also when the app disposed the first one already', (tester) async {
        final first = LyraEditorController();
        final web = (await drive(tester, first))..ready();
        await tester.pump();
        web.event('change', change);
        first.dispose();
        await drive(tester, controller);
        expect(web.loads, hasLength(1));
        expect(controller.isReady, isTrue);
        controller.execute('bold').ignore();
        expect(web.requests.map((request) => request['id']).toSet(), hasLength(web.requests.length));
      });

      testWidgets('while it loads, and while it answers', (tester) async {
        final first = LyraEditorController();
        addTearDown(first.dispose);
        final web = await drive(tester, first);
        await drive(tester, controller);
        web.ready();
        await tester.pump();
        expect(web.requests.single['method'], 'setData');
        web.silent.add('getData');
        final reading = controller.getData();
        await drive(tester, first);
        web.answer('getData', {'data': typed, 'format': 'json'});
        expect((await reading).data, typed);
        expect(web.loads, hasLength(1));
        expect(errors, isEmpty);
      });

      testWidgets('whose initial document is what was typed by then', (tester) async {
        final first = LyraEditorController();
        addTearDown(first.dispose);
        Widget editor(LyraEditorController controller, Object document) => LyraEditor(hostPage: page, controller: controller, initialData: document);
        await tester.pumpWidget(editor(first, const {'type': 'doc'}));
        await tester.pump();
        final web = platform.webView..ready();
        await tester.pump();
        // The app keeps each change, and gives it back with a new controller.
        web.event('change', change);
        await tester.pumpWidget(editor(controller, typed));
        expect(web.loads, hasLength(1));
        expect(controller.isReady, isTrue);
      });

      testWidgets('and gets the settings that changed while it loaded', (tester) async {
        final first = LyraEditorController();
        final second = LyraEditorController();
        addTearDown(first.dispose);
        addTearDown(second.dispose);
        Widget editor(LyraEditorController controller, {bool readOnly = true, LyraTheme theme = LyraTheme.dark}) =>
            LyraEditor(hostPage: page, controller: controller, readOnly: readOnly, theme: theme, language: readOnly ? null : 'nl');
        await tester.pumpWidget(editor(first, readOnly: false, theme: LyraTheme.auto));
        await tester.pump();
        await tester.pumpWidget(editor(second));
        await tester.pumpWidget(editor(controller));
        final web = platform.webView..ready();
        await tester.pump();
        expect(web.loads, hasLength(1));
        // The page says it is in English already.
        expect(web.requests.map((request) => request['params']), [{'theme': 'dark'}, {'readOnly': true}]);
      });

      testWidgets('while it is read to be loaded again, also when the app disposed the first one', (tester) async {
        final first = LyraEditorController();
        Widget app(LyraEditorController controller, {bool showToolbar = false, LyraEditorController? disposed}) => Builder(builder: (_) {
              // While Flutter builds, as an app does in its own didUpdateWidget.
              disposed?.dispose();
              return LyraEditor(hostPage: page, controller: controller, initialData: const {'type': 'doc'}, showToolbar: showToolbar, onError: errors.add);
            });
        await tester.pumpWidget(app(first, showToolbar: true));
        await tester.pump();
        final web = platform.webView..ready();
        await tester.pump();
        web.silent.add('getData');
        await tester.pumpWidget(app(first));
        await tester.pumpWidget(app(controller, disposed: first));
        await tester.pump();
        // Not loaded before the document is read, now through the new controller.
        expect(web.loads, hasLength(1));
        web.answer('getData', {'data': typed, 'format': 'json'});
        await tester.pump();
        expect(web.loads, hasLength(2));
        web.ready();
        await tester.pump();
        expect(given(web), {'data': typed, 'format': 'json'});
        expect(errors, isEmpty);
      });

      testWidgets('and is loaded again as last known when another editor took the first controller', (tester) async {
        final first = LyraEditorController();
        addTearDown(first.dispose);
        final web = (await drive(tester, first))..ready();
        await tester.pump();
        web.event('change', change);
        first.connect(FakeChannel(), const LyraHandlers());
        await drive(tester, controller);
        expect(web.loads, hasLength(2));
        web.ready();
        await tester.pump();
        expect(given(web), {'data': typed, 'format': 'json'});
      });
    });
  });
}

/// The channel of an editor elsewhere, which takes everything and answers nothing.
class FakeChannel implements LyraChannel {
  @override
  Future<void> send(String message) async {}

  @override
  Future<void> focus() async {}
}
