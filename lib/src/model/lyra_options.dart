/// The format documents cross the bridge in: JSON (the format to store) or HTML.
enum LyraFormat {
  /// Lyra's JSON document (a `Map`), the format to store.
  json,

  /// HTML (a `String`), sanitized by the page when it is set.
  html;

  /// The format named [value] (`json` or `html`), or null.
  static LyraFormat? parse(Object? value) => switch (value) {
        'json' => LyraFormat.json,
        'html' => LyraFormat.html,
        _ => null,
      };
}

/// The editor's colour theme.
enum LyraTheme {
  /// Follows the system's light or dark setting.
  auto,

  /// Always light.
  light,

  /// Always dark.
  dark,

  /// Follows the host page's `color-scheme`.
  inherit,
}
