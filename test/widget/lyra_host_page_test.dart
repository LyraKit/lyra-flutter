import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor/lyra_editor.dart';

void main() {
  group('LyraPageSettings', () {
    test('leaves the defaults out of the address', () {
      expect(const LyraPageSettings().query, isEmpty);
      final page = Uri.parse('file:///android_asset/flutter_assets/assets/lyra/index.html');
      expect(const LyraPageSettings().apply(page).toString(), page.toString());
    });

    test('writes every setting the host page reads', () {
      const settings = LyraPageSettings(
        language: 'nl',
        theme: LyraTheme.dark,
        readOnly: true,
        format: LyraFormat.html,
        toolbar: false,
        label: '  Letter & notes  ',
        growWithContent: true,
      );
      expect(settings.query, {
        'lang': 'nl',
        'theme': 'dark',
        'readonly': '1',
        'format': 'html',
        'toolbar': 'none',
        'label': 'Letter & notes',
        'height': 'auto',
      });
    });

    test('keeps the page\'s own query and encodes the values', () {
      final uri = const LyraPageSettings(label: 'A&B=C', language: 'nl').apply(Uri.parse('https://app.test/lyra/index.html?build=7'));
      expect(uri.queryParameters, {'build': '7', 'lang': 'nl', 'label': 'A&B=C'});
      expect(uri.path, '/lyra/index.html');
    });

    test('LyraEditor passes its properties as page settings', () {
      const editor = LyraEditor(
        hostPage: LyraHostPage.asset('assets/lyra/index.html'),
        language: 'nl',
        readOnly: true,
        showToolbar: false,
        label: 'Notes',
      );
      expect(editor.pageSettings.query, {'lang': 'nl', 'readonly': '1', 'toolbar': 'none', 'label': 'Notes'});
    });
  });

  group('receiveScript', () {
    test('hands the page the message as a string literal, never as code', () {
      const message = '{"v":1,"type":"request","id":"n1","method":"setData","params":{"data":"</script>\u2028\\"); alert(1); (\\""}}';
      final script = receiveScript(message);
      expect(script, startsWith('LyraWebView.receive("'));
      expect(script, endsWith('")'));
      // The literal decodes back to exactly the message.
      final literal = script.substring('LyraWebView.receive('.length, script.length - 1);
      expect(jsonDecode(literal), message);
    });
  });

  test('LyraHostPage compares by value', () {
    expect(const LyraHostPage.asset('a.html'), const LyraHostPage.asset('a.html'));
    expect(LyraHostPage.url(Uri.parse('https://x.test/')), LyraHostPage.url(Uri.parse('https://x.test/')));
    expect(const LyraHostPage.asset('a.html') == LyraHostPage.url(Uri.parse('a.html')), isFalse);
  });
}
