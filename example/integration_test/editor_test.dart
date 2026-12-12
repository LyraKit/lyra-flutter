import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lyra_editor/lyra_editor.dart';
import 'package:lyra_editor_example/main.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps frames until [done] is true, failing after [timeout].
Future<void> pumpUntil(WidgetTester tester, bool Function() done, {Duration timeout = const Duration(seconds: 30), String? what, Object? Function()? state}) async {
  final end = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('Timed out waiting for ${what ?? 'a condition'}${state == null ? '' : ': ${state()}'}');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits for [future] while pumping frames.
Future<T> pumpFor<T>(WidgetTester tester, Future<T> future) async {
  T? value;
  Object? error;
  var settled = false;
  unawaited(future.then((v) {
    value = v;
    settled = true;
  }, onError: (Object e) {
    error = e;
    settled = true;
  }));
  await pumpUntil(tester, () => settled, what: 'a request');
  if (error != null) throw error!;
  return value as T;
}

/// The text of every text node in a JSON document, in order.
String textOf(Object? node) {
  if (node is Map) {
    if (node['type'] == 'text') return node['text'] as String;
    return ((node['content'] as List?) ?? const []).map(textOf).join();
  }
  return '';
}

/// The marks of the text nodes of a JSON document.
List<String> marksOf(Object? node) {
  if (node is Map) {
    return [
      for (final mark in (node['marks'] as List?) ?? const []) (mark as Map)['type'] as String,
      for (final child in (node['content'] as List?) ?? const []) ...marksOf(child),
    ];
  }
  return const [];
}

/// Whether a JSON document holds a picture node.
bool hasPicture(Object? node) =>
    node is Map && (node['type'] == 'image' || node['type'] == 'inlineImage' || ((node['content'] as List?) ?? const []).any(hasPicture));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the editor on a real platform WebView', (tester) async {
    final controller = LyraEditorController();
    final errors = <LyraBridgeError>[];
    await tester.pumpWidget(LyraExampleApp(controller: controller, onError: errors.add));

    // Ready, with the initial document and the watched commands' states and labels.
    await pumpUntil(tester, () => controller.isReady, what: 'ready');
    await pumpUntil(tester, () => controller.commands.length == toolbarCommands.length, what: 'the watched commands');
    expect(controller.commands['bold']!.label, 'Bold');
    expect(controller.readyInfo!.format, LyraFormat.json);
    var data = await pumpFor(tester, controller.getData());
    expect(textOf(data.data), startsWith('Hello from Flutter.'));

    // setData, then an edit through a command: change reaches the app.
    await pumpFor(tester, controller.setData({
      'type': 'doc',
      'content': [
        {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'Make me bold'}]},
      ],
    }));
    expect(find.text('Ready'), findsOneWidget, reason: 'setData sends no change event');
    expect(await pumpFor(tester, controller.execute('selectAll')), isTrue);
    // Bold from the native toolbar.
    await pumpUntil(tester, () => controller.commands['bold']!.enabled, what: 'Bold enabled', state: () => '${controller.commands} ${find.byKey(const Key('status')).evaluate().map((e) => (e.widget as Text).data).toList()}');
    await tester.tap(find.byKey(const Key('toolbar-bold')));
    await pumpUntil(tester, () => controller.commands['bold']!.active, what: 'Bold active');
    await pumpUntil(tester, () => find.text('Changed (command)').evaluate().isNotEmpty, what: 'the change event');
    data = await pumpFor(tester, controller.getData());
    expect(textOf(data.data), 'Make me bold');
    expect(marksOf(data.data), contains('bold'));
    // The toolbar button's semantics follow the state.
    final bold = tester.getSemantics(find.byKey(const Key('toolbar-bold')));
    expect(bold.label, 'Bold');

    // Typing through a command, and HTML out.
    expect(await pumpFor(tester, controller.execute('insertText', ['Typed'])), isTrue);
    final html = await pumpFor(tester, controller.getData(format: LyraFormat.html));
    expect(html.data, contains('Typed'));

    // Read-only from the switch.
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await pumpUntil(tester, () => !controller.commands['bold']!.enabled, what: 'Bold disabled when read-only');
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await pumpUntil(tester, () => controller.commands['bold']!.enabled, what: 'Bold enabled again');

    // A picture through the app's picker (onPickImage) and storage (onUpload).
    await pumpFor(tester, controller.execute('selectAll'));
    await tester.tap(find.byKey(const Key('toolbar-insertImage')));
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (!hasPicture(data.data)) {
      if (DateTime.now().isAfter(end)) fail('No picture was inserted: ${data.data}');
      await tester.pump(const Duration(milliseconds: 250));
      data = await pumpFor(tester, controller.getData());
    }

    // An unknown command fails with the page's error code (caught by hand: expectLater may not pump).
    Object? refused;
    try {
      await pumpFor(tester, controller.execute('noSuchCommand'));
    } catch (error) {
      refused = error;
    }
    expect(refused, isA<LyraBridgeError>().having((e) => e.code, 'code', 'unknownCommand'));
    expect(errors, isEmpty);
  });
}
