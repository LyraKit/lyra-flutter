/// The text for [keystroke], a command's shortcut in the editor's own form (`Ctrl-b`, `Meta-Shift-z`): `Ctrl+B`, or
/// `⌘⇧Z` on [apple] systems. The keys of a chord, pressed one after the other (`Ctrl-Alt-n h`), get a comma:
/// `Ctrl+Alt+N, H`.
String keystrokeText(String keystroke, {required bool apple}) =>
    keystroke.split(_chordSpace).map((step) => _stepText(step, apple: apple)).join(', ');

/// The space between two keys of a chord; one right after a hyphen is the Space key.
final RegExp _chordSpace = RegExp(r'(?<=[^\s-]) +(?=\S)');

/// Apple's signs for the modifiers.
const Map<String, String> _appleSigns = {'Ctrl': '⌃', 'Meta': '⌘', 'Alt': '⌥', 'Shift': '⇧'};

/// One key with its modifiers.
String _stepText(String step, {required bool apple}) {
  // The key is what follows the last hyphen before it: the key can be a hyphen itself (`Ctrl--`).
  final end = step.length < 2 ? -1 : step.lastIndexOf('-', step.length - 2);
  final modifiers = end < 0 ? const <String>[] : step.substring(0, end).split('-');
  final key = step.substring(end + 1);
  return [
    for (final modifier in modifiers) apple ? _appleSigns[modifier] ?? modifier : (modifier == 'Meta' ? 'Win' : modifier),
    key == ' ' ? 'Space' : (key.length == 1 ? key.toUpperCase() : key),
  ].join(apple ? '' : '+');
}
