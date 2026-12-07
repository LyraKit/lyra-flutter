import 'lyra_options.dart';

/// Whether [value] is a length in CSS pixels the app can lay out: a finite number, 0 or more (`1e999` decodes as
/// infinity, which would break a `SizedBox`).
bool isCssLength(Object? value) => value is num && value.isFinite && value >= 0;

/// The state of one editor command, for a native toolbar: whether it can run now, whether it is on (Bold in bold
/// text), its name in the editor's language and its shortcut.
final class LyraCommandState {
  /// A command state.
  const LyraCommandState({required this.enabled, required this.active, this.label, this.keystroke});

  /// Whether the command can run now.
  final bool enabled;

  /// Whether the command is on where the selection is (a toggle button's pressed state).
  final bool active;

  /// The command's name in the editor's language ("Bold", "Vet"); null when it has none: use the app's own name then.
  final String? label;

  /// The command's shortcut as Lyra writes it for the platform ("Ctrl-b", "Meta-b"); null when it has none.
  final String? keystroke;

  /// Reads a state the page sent; null when it is malformed.
  static LyraCommandState? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final enabled = json['enabled'];
    final active = json['active'];
    final label = json['label'];
    final keystroke = json['keystroke'];
    if (enabled is! bool || active is! bool || (label != null && label is! String) || (keystroke != null && keystroke is! String)) {
      return null;
    }
    return LyraCommandState(enabled: enabled, active: active, label: label as String?, keystroke: keystroke as String?);
  }

  /// Reads a `{ name: state }` map the page sent; null when it is malformed.
  static Map<String, LyraCommandState>? mapFromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final states = <String, LyraCommandState>{};
    for (final MapEntry(:key, :value) in json.entries) {
      final state = fromJson(value);
      if (state == null) return null;
      states[key] = state;
    }
    return states;
  }

  @override
  bool operator ==(Object other) =>
      other is LyraCommandState && other.enabled == enabled && other.active == active && other.label == label && other.keystroke == keystroke;

  @override
  int get hashCode => Object.hash(enabled, active, label, keystroke);

  @override
  String toString() => 'LyraCommandState(enabled: $enabled, active: $active, label: $label, keystroke: $keystroke)';
}

/// What the page says when its editor is ready: the protocol and editor versions, the format and language, the
/// watched commands' states and the editor's height.
final class LyraReadyInfo {
  /// Ready information.
  const LyraReadyInfo({required this.format, required this.language, this.version, this.editor, this.commands = const {}, this.height});

  /// The format of change events and `getData`.
  final LyraFormat format;

  /// The editor's language, such as `en` or `nl`.
  final String language;

  /// The editor's version, such as `0.71.0`, when the page says.
  final String? version;

  /// The editor type's name, when the page says.
  final String? editor;

  /// The watched commands' states.
  final Map<String, LyraCommandState> commands;

  /// The editor's height in CSS pixels.
  final double? height;

  /// Reads the `ready` event's data; null when it is malformed.
  static LyraReadyInfo? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final format = LyraFormat.parse(json['format']);
    final language = json['language'];
    final version = json['version'];
    final editor = json['editor'];
    final commands = json['commands'] == null ? const <String, LyraCommandState>{} : LyraCommandState.mapFromJson(json['commands']);
    final height = json['height'];
    if (format == null || language is! String || commands == null) return null;
    if ((version != null && version is! String) || (editor != null && editor is! String) || (height != null && !isCssLength(height))) return null;
    return LyraReadyInfo(
      format: format,
      language: language,
      version: version as String?,
      editor: editor as String?,
      commands: commands,
      height: (height as num?)?.toDouble(),
    );
  }
}

/// A change to the document: what caused it, whether the document is now empty, and the document itself.
final class LyraChange {
  /// A change.
  const LyraChange({required this.source, required this.empty, this.data, this.hasData = false});

  /// What caused it: `input`, `paste`, `command`, `undo`…
  final String source;

  /// Whether the document is now empty.
  final bool empty;

  /// The document now: a `Map` (JSON) or a `String` (HTML), in the format the editor was loaded with. Treat each change
  /// as "the document is now this"; changes are debounced, so never count them.
  final Object? data;

  /// Whether the page sent the document (it can be told not to).
  final bool hasData;

  /// Reads the `change` event's data; null when it is malformed.
  static LyraChange? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final source = json['source'];
    final empty = json['empty'];
    if (source is! String || empty is! bool) return null;
    return LyraChange(source: source, empty: empty, data: json['data'], hasData: json.containsKey('data'));
  }
}

/// The caret's position in CSS pixels from the top of the page (sent only when the page grows with its content), so
/// the app can scroll it into view above the keyboard.
final class LyraCaret {
  /// A caret position.
  const LyraCaret(this.top, this.bottom);

  /// The caret's top, in CSS pixels from the top of the page.
  final double top;

  /// The caret's bottom, in CSS pixels from the top of the page.
  final double bottom;

  /// Reads the `caret` event's data; null when it is malformed.
  static LyraCaret? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final top = json['top'];
    final bottom = json['bottom'];
    if (!isCssLength(top) || !isCssLength(bottom)) return null;
    return LyraCaret((top as num).toDouble(), (bottom as num).toDouble());
  }
}

/// A document read with `getData`: the document and its format.
final class LyraData {
  /// A document.
  const LyraData(this.data, this.format);

  /// The document: a `Map` (JSON) or a `String` (HTML).
  final Object? data;

  /// Its format.
  final LyraFormat format;
}
