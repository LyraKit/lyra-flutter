/// The way to the page: sends one protocol message (a JSON string) into the WebView. The `LyraEditor` widget gives
/// the controller one over `webview_flutter`; an app with its own WebView can give its own, and pass the page's
/// messages to `LyraEditorController.receive`.
abstract interface class LyraChannel {
  /// Sends [message] to the page (for the host page: `LyraWebView.receive(message)`). May complete with an error
  /// when the WebView can't take it; the request then fails.
  Future<void> send(String message);

  /// Gives the WebView the platform's focus, and takes it from the text field that had it. Called just before the page
  /// is asked to focus the editor (`LyraEditorController.focus`): a page has the keyboard only while its WebView has the
  /// focus. An app that does that itself completes at once.
  Future<void> focus();
}
