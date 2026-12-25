# lyra_editor (Flutter)

The Lyra editor in a Flutter app: one widget, `LyraEditor`, shows the editor in a WebView and a
`LyraEditorController` drives it from Dart: the document, changes, read-only, theme and language, commands for a
toolbar of your own, and your own photo picker and picture storage. Underneath is the WebView bridge's host page
(`@lyrakit/webview`, protocol version 1); the package adds no editor code of its own. Android and iOS, over
`webview_flutter`.

## Install

The package is not on pub.dev: depend on the mirror repository by git URL and the tag of the Lyra version you use.

```yaml
dependencies:
  lyra_editor:
    git:
      url: https://git.goudzwaard.dev/lyrakit/flutter.git
      ref: v0.71.0
```

Copy the host page into your app's assets (`index.html` and `lyra-webview-host.js` from
`node_modules/@lyrakit/webview/dist/host/`, or from the GitLab release) and list the folder:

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
`onError`. The WebView never leaves the host page: a followed link goes to `onOpenLink`.

`licenseKey` takes your licence key. An asset page (`LyraHostPage.asset`) has no host and needs none; a page served by URL
needs a key that lists the URL's host.

A toolbar of your own: `controller.watchCommands(['bold', 'italic'])`, then build buttons from
`controller.commands` (a `ChangeNotifier`, so a `ListenableBuilder` rebuilds them). Give each button the command's
`label` as its name and `active` / `enabled` as its state (`Semantics(toggled:, enabled:)`), and leave focus on the
button after it runs.

## Status

Tested with unit tests (the protocol, the controller with a stand-in channel) and on the Android emulator (the example
app's integration test); the same integration test passes on a real Android phone (Pixel 10 Pro XL) and on the iOS
Simulator (iOS 27.2, WKWebView). On iOS an asset page can't carry its settings in its address, so theme, read-only and language are sent once the page is ready, and
`format`, `showToolbar: false`, `label` and `growWithContent` need a page served by URL (`LyraHostPage.url`).

## The example

`example/` is an app with a native toolbar, Save, read-only and dark switches and a picture picker stand-in, written
for current Flutter (3.50 or later: it uses the `material_ui` package; the package itself works from Flutter 3.38). Copy the
host page into it first (`dart run tool/copy_host_page.dart [folder]`; by default the Lyra repository's
`packages/lyra-webview/dist/host/`), then `flutter run`. Its integration test runs on an Android emulator or device
as an instrumentation test:

```bash
cd example/android
./gradlew app:connectedDebugAndroidTest -Ptarget=$PWD/../integration_test/editor_test.dart
```

The protocol and the platforms' examples: [WebView bridge](https://docs.lyrakit.dev/webview/).
