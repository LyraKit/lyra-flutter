import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:lyra_editor/lyra_editor.dart';
import 'package:material_ui/material_ui.dart';

import 'keystroke_text.dart';

/// Starts the example.
void main() => runApp(const LyraExampleApp());

/// The example app: one screen with the editor.
class LyraExampleApp extends StatelessWidget {
  /// The app; [controller] and [onError] let a test drive the editor and hear its errors.
  const LyraExampleApp({super.key, this.controller, this.onError});

  /// The editor's controller, or null for the screen's own.
  final LyraEditorController? controller;

  /// Also hears the editor's errors (the screen shows them).
  final void Function(LyraBridgeError error)? onError;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Lyra editor',
        theme: ThemeData(colorSchemeSeed: Colors.indigo),
        darkTheme: ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark),
        home: EditorScreen(controller: controller, onError: onError),
      );
}

/// A command button of the native toolbar: its icon, and the name used when the editor gives none.
typedef ToolbarCommand = ({String command, IconData icon, String fallbackLabel});

/// The commands on the native toolbar.
const List<ToolbarCommand> toolbarCommands = [
  (command: 'bold', icon: Icons.format_bold, fallbackLabel: 'Bold'),
  (command: 'italic', icon: Icons.format_italic, fallbackLabel: 'Italic'),
  (command: 'bulletedList', icon: Icons.format_list_bulleted, fallbackLabel: 'Bulleted list'),
  (command: 'undo', icon: Icons.undo, fallbackLabel: 'Undo'),
  (command: 'redo', icon: Icons.redo, fallbackLabel: 'Redo'),
];

/// The document the editor starts with.
const Map<String, Object?> initialDocument = {
  'type': 'doc',
  'content': [
    {
      'type': 'paragraph',
      'content': [
        {'type': 'text', 'text': 'Hello from Flutter. Select text and use the toolbar above.'},
      ],
    },
  ],
};

/// A 1 × 1 PNG: the picture the picker stand-in "picks".
final Uint8List samplePicture = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// The screen: a native toolbar, the editor, read-only and theme switches and Save.
class EditorScreen extends StatefulWidget {
  /// The screen; [controller] and [onError] let a test drive the editor and hear its errors.
  const EditorScreen({super.key, this.controller, this.onError});

  /// The editor's controller, or null for the screen's own.
  final LyraEditorController? controller;

  /// Also hears the editor's errors.
  final void Function(LyraBridgeError error)? onError;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

/// The state of [EditorScreen].
class _EditorScreenState extends State<EditorScreen> {
  /// The editor's controller.
  late final LyraEditorController _controller = widget.controller ?? LyraEditorController();

  /// Whether the editor is read-only.
  bool _readOnly = false;

  /// Whether the editor is dark.
  bool _dark = false;

  /// What happened last, shown under the editor.
  String _status = 'Loading…';

  /// Whether a screen reader announces [_status].
  bool _announced = true;

  /// The pictures "stored" by the upload stand-in, by asset id.
  final Map<String, Uint8List> _stored = {};

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  /// Runs a toolbar command; focus stays on the button, so its new state is read.
  Future<void> _run(String command) async {
    try {
      await _controller.execute(command);
    } on LyraBridgeError catch (error) {
      _show('$command failed: ${error.message}');
    }
  }

  /// Save: reads the document and shows it as JSON.
  Future<void> _save() async {
    try {
      final data = await _controller.getData();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('The document as JSON'),
          content: SingleChildScrollView(child: SelectableText(const JsonEncoder.withIndent('  ').convert(data.data))),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );
    } on LyraBridgeError catch (error) {
      _show('Save failed: ${error.message}');
    }
  }

  /// Shows [text] under the editor and lets a screen reader say it, unless [announce] is false: changes come while the
  /// user types, and a screen reader would talk through that.
  void _setStatus(String text, {bool announce = true}) => setState(() {
        _status = text;
        _announced = announce;
      });

  /// Shows [text] in a snack bar.
  void _show(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// The photo picker stand-in: "picks" a small PNG (a real app opens its own picker here).
  List<LyraImage> _pick(LyraPickOptions options) => [LyraImage.bytes(name: 'sample.png', type: 'image/png', bytes: samplePicture)];

  /// The storage stand-in: keeps the bytes and answers with an asset id and a data URL to show them.
  LyraStoredAsset _upload(LyraUpload upload) {
    final assetId = 'example/${_stored.length + 1}';
    _stored[assetId] = upload.bytes;
    return LyraStoredAsset(assetId, url: 'data:${upload.type};base64,${base64Encode(upload.bytes)}');
  }

  /// The URL for a stored picture the page has none for (after a reload).
  String? _resolve(String assetId) {
    final bytes = _stored[assetId];
    return bytes == null ? null : 'data:image/png;base64,${base64Encode(bytes)}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Lyra editor'),
          actions: [IconButton(onPressed: _save, icon: const Icon(Icons.save), tooltip: 'Save')],
        ),
        body: Column(
          children: [
            ListenableBuilder(listenable: _controller, builder: (context, _) => _toolbar()),
            Expanded(
              child: LyraEditor(
                hostPage: const LyraHostPage.asset('assets/lyra/index.html'),
                controller: _controller,
                initialData: initialDocument,
                label: 'Example document',
                showToolbar: false,
                readOnly: _readOnly,
                theme: _dark ? LyraTheme.dark : LyraTheme.light,
                onReady: (_) {
                  _setStatus('Ready');
                  _controller.watchCommands(toolbarCommands.map((c) => c.command).toList()).ignore();
                },
                onChanged: (change) => _setStatus('Changed (${change.source})${change.empty ? ', empty' : ''}', announce: false),
                onError: (error) {
                  widget.onError?.call(error);
                  _setStatus('Error ${error.code}: ${error.message}');
                },
                onPickImage: _pick,
                onUpload: _upload,
                onResolveAsset: _resolve,
                onOpenLink: (uri) => _show('Link: $uri'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(child: Semantics(liveRegion: _announced, child: Text(_status, key: const Key('status')))),
                  const Text('Read-only'),
                  Switch(value: _readOnly, onChanged: (value) => setState(() => _readOnly = value)),
                  const Text('Dark'),
                  Switch(value: _dark, onChanged: (value) => setState(() => _dark = value)),
                ],
              ),
            ),
          ],
        ),
      );

  /// The native toolbar: a button per command, named and stated from the editor's command states.
  Widget _toolbar() {
    final states = _controller.commands;
    return Material(
      elevation: 1,
      child: Row(
        children: [
          for (final item in toolbarCommands) _commandButton(item, states[item.command]),
          _insertPictureButton(),
        ],
      ),
    );
  }

  /// One command's button: its label as name and tooltip (with the shortcut), active as toggled, enabled as enabled.
  Widget _commandButton(ToolbarCommand item, LyraCommandState? state) {
    final label = state?.label ?? item.fallbackLabel;
    final enabled = (state?.enabled ?? false) && !_readOnly;
    final toggles = item.command == 'bold' || item.command == 'italic' || item.command == 'bulletedList';
    final keystroke = state?.keystroke;
    final apple = defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;
    return Semantics(
      button: true,
      label: label,
      toggled: toggles ? state?.active ?? false : null,
      enabled: enabled,
      // excludeSemantics takes the button's own tap action away with its name: a switch or voice control needs one.
      onTap: enabled ? () => _run(item.command) : null,
      excludeSemantics: true,
      child: IconButton(
        key: Key('toolbar-${item.command}'),
        icon: Icon(item.icon),
        isSelected: toggles ? state?.active ?? false : null,
        tooltip: keystroke == null ? label : '$label (${keystrokeText(keystroke, apple: apple)})',
        onPressed: enabled ? () => _run(item.command) : null,
      ),
    );
  }

  /// Insert picture: runs the editor's Insert image, which asks the app's picker (the stand-in above).
  Widget _insertPictureButton() => IconButton(
        key: const Key('toolbar-insertImage'),
        icon: const Icon(Icons.image_outlined),
        tooltip: 'Insert picture',
        onPressed: _readOnly || !_controller.isReady ? null : () => _run('insertImage'),
      );
}
