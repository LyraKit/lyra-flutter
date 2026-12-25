/// The limits on what crosses the bridge, the same as the page's defaults.
final class LyraLimits {
  /// Limits; the defaults are the page's.
  const LyraLimits({
    this.maxMessageLength = 20 * 1024 * 1024,
    this.maxDepth = 256,
    this.maxImageBytes = 10 * 1024 * 1024,
    this.maxImages = 20,
  });

  /// The longest message, in UTF-16 code units (as JavaScript counts a string's length). Pictures given as bytes travel
  /// in one message as base64, so together they may have about three quarters of it: 15 MiB.
  final int maxMessageLength;

  /// The deepest nesting of objects and arrays in a message.
  final int maxDepth;

  /// The largest picture sent as bytes, in bytes.
  final int maxImageBytes;

  /// The most pictures in one answer.
  final int maxImages;

  /// The page's own limits.
  static const LyraLimits standard = LyraLimits();
}
