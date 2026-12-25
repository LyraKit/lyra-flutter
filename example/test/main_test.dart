import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor_example/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../../test/support/fake_webview_platform.dart';

void main() {
  late FakeWebViewPlatform platform;

  setUp(() => WebViewPlatform.instance = platform = FakeWebViewPlatform());

  /// Shows the example, its page ready with Bold's shortcut as [keystroke].
  Future<FakeWebView> show(WidgetTester tester, String keystroke) async {
    await tester.pumpWidget(const LyraExampleApp());
    await tester.pump();
    final page = platform.webView
      ..results['watchCommands'] = {
        'commands': {
          for (final item in toolbarCommands) item.command: {'enabled': true, 'active': false, 'label': item.fallbackLabel, 'keystroke': keystroke},
        },
      }
      ..ready();
    await tester.pump();
    await tester.pump();
    return page;
  }

  testWidgets("a toolbar button's tooltip has the shortcut", (tester) async {
    await show(tester, 'Ctrl-b');
    expect(find.byTooltip('Bold (Ctrl+B)'), findsOneWidget);
  });

  testWidgets("a toolbar button's tooltip has Apple's signs on iOS", (tester) async {
    await show(tester, 'Meta-b');
    expect(find.byTooltip('Bold (⌘B)'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('assistive technology can press an enabled toolbar button', (tester) async {
    final page = await show(tester, 'Ctrl-b');
    final bold = tester.getSemantics(find.byKey(const Key('toolbar-bold')));
    expect(bold, matchesSemantics(label: 'Bold', isButton: true, hasToggledState: true, hasEnabledState: true, isEnabled: true, hasTapAction: true));
    bold.owner!.performAction(bold.id, SemanticsAction.tap);
    await tester.pump();
    expect(page.requests.last, containsPair('params', {'command': 'bold'}));

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(tester.getSemantics(find.byKey(const Key('toolbar-bold'))), matchesSemantics(label: 'Bold', isButton: true, hasToggledState: true, hasEnabledState: true));
  });

  testWidgets('the status line is announced, but not the changes while the user types', (tester) async {
    /// Whether the status line, now [text], is a live region.
    bool announced(String text) => tester.getSemantics(find.text(text)).flagsCollection.isLiveRegion;
    final page = await show(tester, 'Ctrl-b');
    expect(announced('Ready'), isTrue);
    page.event('change', {'source': 'input', 'empty': false, 'data': {'type': 'doc'}});
    await tester.pump();
    expect(announced('Changed (input)'), isFalse);
  });
}
