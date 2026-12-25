import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lyra_editor/lyra_editor.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps frames until [done] is true, failing after 30 seconds.
Future<void> pumpUntil(WidgetTester tester, bool Function() done, String what) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('Timed out waiting for $what');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('controller.focus takes the focus from a text field and gives it to the editor', (tester) async {
    final controller = LyraEditorController();
    final title = FocusNode();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: Column(children: [
            TextField(focusNode: title),
            Expanded(child: LyraEditor(hostPage: const LyraHostPage.asset('assets/lyra/index.html'), controller: controller)),
          ]),
        ),
      ),
    ));
    await pumpUntil(tester, () => controller.isReady, 'ready');
    title.requestFocus();
    await pumpUntil(tester, () => title.hasFocus, 'the text field to have the focus');
    await tester.pump(const Duration(seconds: 2));
    // None when a hardware keyboard is connected.
    final keyboard = tester.view.viewInsets.bottom > 0;
    await controller.focus();
    // Android: the page has no focus while its WebView hasn't. iOS: the keyboard closes unless the WebView takes it over.
    await pumpUntil(tester, () => controller.hasFocus, 'the editor to have the focus');
    await tester.pump(const Duration(seconds: 2));
    expect(title.hasFocus, isFalse);
    expect(tester.view.viewInsets.bottom > 0, keyboard);
  });
}
