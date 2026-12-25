import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor_example/keystroke_text.dart';

void main() {
  for (final (keystroke, elsewhere, apple) in const [
    ('Ctrl-b', 'Ctrl+B', '⌃B'),
    ('Meta-b', 'Win+B', '⌘B'),
    ('Meta-Shift-z', 'Win+Shift+Z', '⌘⇧Z'),
    ('Ctrl-Alt-Enter', 'Ctrl+Alt+Enter', '⌃⌥Enter'),
    ('Ctrl--', 'Ctrl+-', '⌃-'),
    ('Ctrl- ', 'Ctrl+Space', '⌃Space'),
    ('F1', 'F1', 'F1'),
    ('Ctrl-Alt-n h', 'Ctrl+Alt+N, H', '⌃⌥N, H'),
  ]) {
    test('$keystroke reads as on the keyboard', () {
      expect(keystrokeText(keystroke, apple: false), elsewhere);
      expect(keystrokeText(keystroke, apple: true), apple);
    });
  }
}
