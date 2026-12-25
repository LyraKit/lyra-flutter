import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor/lyra_editor.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../support/fake_webview_platform.dart';

void main() {
  late FakeWebViewPlatform platform;

  setUp(() => WebViewPlatform.instance = platform = FakeWebViewPlatform());

  /// Shows an editor with [licenseKey].
  Future<void> show(WidgetTester tester, String? licenseKey) async {
    await tester.pumpWidget(LyraEditor(
      hostPage: LyraHostPage.url(Uri.parse('https://app.acme.test/lyra/index.html')),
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
}
