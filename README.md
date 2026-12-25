# lyra_editor (Flutter)

The Lyra editor in a Flutter app: one widget, `LyraEditor`, shows the editor in a WebView and a
`LyraEditorController` drives it from Dart: the document, changes, read-only, theme and language, commands for a
toolbar of your own, and your own photo picker and picture storage. Underneath is the WebView bridge's host page
(`@lyrakit/webview`, protocol version 1); the package adds no editor code of its own. Android and iOS, over
`webview_flutter`.

## Install

The package is not on pub.dev yet: you get it from us, at support@lyrakit.dev. Put its folder next to your app's and
depend on it by path:

```yaml
dependencies:
  lyra_editor:
    path: ../lyra_editor
```

It has a little native code for Android and iOS, so stop your app and build it again after adding it. An iOS app that uses
Swift Package Manager needs Flutter 3.41 or later.

Copy the host page into your app's assets (`index.html` and `lyra-webview-host.js` from
`node_modules/@lyrakit/webview/dist/host/`) and list the folder:

```yaml
flutter:
  assets:
    - assets/lyra/
```

## Use

```dart
final controller = LyraEditorController();

LyraEditor(
  hostPage: const LyraHostPage.asset('assets/lyra/index.html'),
  controller: controller,
  initialData: savedJson,                 // a JSON document (Map), or HTML with format: LyraFormat.html
  label: 'Letter',
  onChanged: (change) => save(change.data), // debounced: "the document is now this"
  onPickImage: (options) async => [LyraImage.bytes(name: 'photo.jpg', type: 'image/jpeg', bytes: bytes)],
  onUpload: (upload) async => LyraStoredAsset(await storage.put(upload.bytes)),
  onResolveAsset: (assetId) async => storage.url(assetId),
);

await controller.execute('bold');
final data = await controller.getData();
```

Requests made before the page is ready wait for it. Every request fails with a `LyraBridgeError` (`timeout`,
`destroyed`, or the page's own error code); nothing the page sends is thrown into the app: malformed messages go to
`onError`. The WebView never leaves the host page: a followed link goes to `onOpenLink`. A host page served by URL may
redirect while it loads; let the redirect keep the address's query, which carries the editor's settings.

A host page that can't be loaded (a file not listed in the assets, no network, a server that answers with an error) goes
to `onError` too, and requests then fail at once. To try again, show the editor with another `key`. When iOS ends the
page's process to free memory, the editor loads it again with the last known document and tells `onError`.

A controller drives one editor at a time. Changes come a moment after the typing, so when your app replaces an editor
(another note, another `key`) or removes it, read the document with `getData()` first: a change that was still waiting is
not delivered to an editor that is gone. An editor that only gets another controller keeps its page and what was typed;
with another controller and another `initialData` it starts anew with that.

Pictures given as bytes (`LyraImage.bytes`) may have 10 MiB each and about 15 MiB together. When the user may pick several
photos, store them first and return them as `LyraImage.asset`.

`licenseKey` takes your licence key. An asset page (`LyraHostPage.asset`) has no host and needs none; a page served by URL
needs a key that lists the URL's host.

A toolbar of your own: `controller.watchCommands(['bold', 'italic'])`, then build buttons from
`controller.commands` (a `ChangeNotifier`, so a `ListenableBuilder` rebuilds them). Give each button the command's
`label` as its name and `active` / `enabled` as its state (`Semantics(toggled:, enabled:, onTap:)`), and leave focus on the
button after it runs. `controller.focus()` brings the user back to the text: it takes the focus from your own text field
and opens the on-screen keyboard for the editor.

`growWithContent` gives the widget the editor's height, for an editor in your app's own scroll view. Until the page tells its
height, the widget is 200 high there.

## Status

Tested with unit tests (the protocol, the controller with a stand-in channel) and on the Android emulator (the example
app's integration test); the same integration test passes on a real Android phone (Pixel 10 Pro XL) and on the iOS
Simulator (iOS 27.2, WKWebView). On iOS an asset page can't carry its settings in its address, so theme, read-only and language are sent once the page is ready, and
`format`, `showToolbar: false`, `label` and `growWithContent` need a page served by URL (`LyraHostPage.url`).

## The example

`example/` is an app with a native toolbar, Save, read-only and dark switches and a picture picker stand-in, written
for current Flutter (3.50 or later: it uses the `material_ui` package; the package itself works from Flutter 3.38). Copy the
host page into it first (`dart run tool/copy_host_page.dart <folder>`, with the folder of the npm package's host
page, `node_modules/@lyrakit/webview/dist/host/`), then `flutter run`. `flutter test` in `example/`
runs its widget tests; its integration test runs on an Android emulator or device
as an instrumentation test (`focus_test.dart` next to it checks that `controller.focus()` takes the focus from a text field):

```bash
cd example/android
./gradlew app:connectedDebugAndroidTest -Ptarget=$PWD/../integration_test/editor_test.dart
```

The protocol and the platforms' examples: [WebView bridge](https://docs.lyrakit.dev/webview/).

## Licence

Lyra is commercial software: see [LICENSE](LICENSE), in this folder.
