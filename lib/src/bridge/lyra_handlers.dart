import 'dart:async';

import '../model/lyra_events.dart';
import '../model/lyra_images.dart';
import '../protocol/lyra_bridge_error.dart';

/// What the app does with what the page sends: callbacks for its events and the hooks that answer its picture
/// requests. Every one is optional.
final class LyraHandlers {
  /// Handlers.
  const LyraHandlers({
    this.onReady,
    this.onDocument,
    this.onChanged,
    this.onFocusChanged,
    this.onHeightChanged,
    this.onCaret,
    this.onError,
    this.onPickImage,
    this.onUpload,
    this.onResolveAsset,
  });

  /// The editor is ready. Called before the requests made earlier are sent, so a request made here goes first.
  final void Function(LyraReadyInfo info)? onReady;

  /// The document as last known, with its format: from a change, from a `setData` the page took and from a `getData`, in
  /// the order the page sent them. The widget keeps it to give a page that starts again its document back. HTML read
  /// from an editor that works in JSON is left out: it can hold less than the document.
  final void Function(LyraData document)? onDocument;

  /// The document changed.
  final void Function(LyraChange change)? onChanged;

  /// The editor gained (true) or lost (false) focus.
  final void Function(bool focused)? onFocusChanged;

  /// The editor's height changed, in CSS pixels.
  final void Function(double height)? onHeightChanged;

  /// The caret moved (only when the page grows with its content).
  final void Function(LyraCaret caret)? onCaret;

  /// A message could not be read or answered, on either side. Never thrown into the app.
  final void Function(LyraBridgeError error)? onError;

  /// Insert image: the app's photo picker. Return the pictures, or null when nothing was picked. Bytes may have about
  /// 15 MiB together, else the answer is refused with `tooLarge`: return several photos as stored pictures
  /// ([LyraImage.asset]). Without this hook, the editor's Insert image fails with `unknownMethod` (and says so to the
  /// user).
  final FutureOr<List<LyraImage>?> Function(LyraPickOptions options)? onPickImage;

  /// Stores a picture (pasted, dropped or picked as bytes) and returns its asset id. Without it, such pictures fail.
  final FutureOr<LyraStoredAsset> Function(LyraUpload upload)? onUpload;

  /// The URL for a stored picture the page has none for; null when there is none.
  final FutureOr<String?> Function(String assetId)? onResolveAsset;
}
