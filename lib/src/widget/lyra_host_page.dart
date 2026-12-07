import '../model/lyra_options.dart';

/// Where the WebView bridge's host page is: one of the app's Flutter assets ([LyraHostPage.asset], the usual way:
/// copy `index.html` and `lyra-webview-host.js` from `@stella/lyra-webview/host/` into the app's assets) or a URL the
/// app serves it at ([LyraHostPage.url]).
final class LyraHostPage {
  /// The host page as the Flutter asset [key], such as `assets/lyra/index.html` (its script next to it, listed in the
  /// app's `pubspec.yaml` assets).
  const LyraHostPage.asset(String this.key) : url = null;

  /// The host page at [url] (`https:`, or a scheme the app serves itself).
  const LyraHostPage.url(Uri this.url) : key = null;

  /// The Flutter asset key, for an asset page.
  final String? key;

  /// The URL, for a page the app serves.
  final Uri? url;

  @override
  bool operator ==(Object other) => other is LyraHostPage && other.key == key && other.url == url;

  @override
  int get hashCode => Object.hash(key, url);
}

/// The settings the host page reads from its address, so its first paint already has them.
final class LyraPageSettings {
  /// Page settings.
  const LyraPageSettings({
    this.language,
    this.theme = LyraTheme.auto,
    this.readOnly = false,
    this.format = LyraFormat.json,
    this.toolbar = true,
    this.label,
    this.growWithContent = false,
  });

  /// The editor's language (`lang`), or null for the page's default.
  final String? language;

  /// The colour theme (`theme`).
  final LyraTheme theme;

  /// Whether the editor starts read-only (`readonly=1`).
  final bool readOnly;

  /// The format of change events and `getData` (`format`).
  final LyraFormat format;

  /// Whether the page shows its toolbar (`toolbar=none` when not).
  final bool toolbar;

  /// The editing area's accessible name (`label`, at most 200 characters).
  final String? label;

  /// Whether the page sends its height and caret for a WebView that grows with its content (`height=auto`).
  final bool growWithContent;

  /// The query parameters for these settings (defaults left out).
  Map<String, String> get query => {
        'lang': ?language,
        if (theme != LyraTheme.auto) 'theme': theme.name,
        if (readOnly) 'readonly': '1',
        if (format != LyraFormat.json) 'format': format.name,
        if (!toolbar) 'toolbar': 'none',
        if (label != null && label!.trim().isNotEmpty) 'label': label!.trim(),
        if (growWithContent) 'height': 'auto',
      };

  /// [page] with these settings in its query (its own query parameters kept, these replacing any of the same name).
  Uri apply(Uri page) {
    final query = {...page.queryParameters, ...this.query};
    return page.replace(queryParameters: query.isEmpty ? null : query);
  }
}
