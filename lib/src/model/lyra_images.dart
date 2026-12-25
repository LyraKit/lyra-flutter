import 'dart:convert';
import 'dart:typed_data';

/// A picture the app gives the editor: one it has already stored ([LyraImage.asset]) or its bytes
/// ([LyraImage.bytes]), which the editor sends back through the upload hook to be stored.
sealed class LyraImage {
  /// A picture (only the factories make one).
  const LyraImage();

  /// A picture the app has stored: its asset id (1–256 characters of letters, digits and `._:/@+=~-`), the URL to show
  /// it with (`https:`, a raster `data:` URL, or a scheme the page allows; else the page asks `onResolveAsset`) and its
  /// type (default `image/png`).
  const factory LyraImage.asset(String assetId, {String? url, String? type}) = LyraAssetImage;

  /// A picture's bytes, with a file [name] and an image [type] such as `image/jpeg`: at most 10 MiB, and about 15 MiB
  /// for all pictures given together.
  const factory LyraImage.bytes({required String name, required String type, required Uint8List bytes}) = LyraFileImage;

  /// The picture as the page reads it.
  Map<String, Object?> toJson();
}

/// A picture the app has already stored, named by its asset id.
final class LyraAssetImage extends LyraImage {
  /// A stored picture.
  const LyraAssetImage(this.assetId, {this.url, this.type});

  /// The picture's asset id, as documents store it.
  final String assetId;

  /// The URL to show it with, or null to have the page ask for one.
  final String? url;

  /// Its image type, or null for `image/png`.
  final String? type;

  @override
  Map<String, Object?> toJson() => {'assetId': assetId, 'url': ?url, 'type': ?type};
}

/// A picture's bytes, to be stored through the upload hook.
final class LyraFileImage extends LyraImage {
  /// A picture's bytes.
  const LyraFileImage({required this.name, required this.type, required this.bytes});

  /// Its file name.
  final String name;

  /// Its image type, such as `image/jpeg`.
  final String type;

  /// Its bytes.
  final Uint8List bytes;

  @override
  Map<String, Object?> toJson() => {
        'file': {'name': name, 'type': type, 'data': base64Encode(bytes)},
      };
}

/// What the editor asks the photo picker for: the image types it accepts and whether several may be picked.
final class LyraPickOptions {
  /// Picker options.
  const LyraPickOptions({required this.accept, required this.multiple});

  /// The accepted image types, such as `image/png`; pictures of other types are left out.
  final List<String> accept;

  /// Whether more than one picture may be picked: at most 20. Return several photos as stored pictures
  /// ([LyraImage.asset]), as bytes may have only about 15 MiB together.
  final bool multiple;
}

/// A picture the editor wants stored (pasted, dropped, or picked as bytes): its name, type and bytes.
final class LyraUpload {
  /// An upload.
  const LyraUpload({required this.name, required this.type, required this.bytes});

  /// Its file name.
  final String name;

  /// Its image type.
  final String type;

  /// Its bytes.
  final Uint8List bytes;
}

/// A stored picture: the asset id the document keeps and, optionally, the URL to show it with.
final class LyraStoredAsset {
  /// A stored picture.
  const LyraStoredAsset(this.assetId, {this.url});

  /// Its asset id (1–256 characters of letters, digits and `._:/@+=~-`).
  final String assetId;

  /// The URL to show it with, or null to have the page ask `onResolveAsset` when it needs one.
  final String? url;
}
