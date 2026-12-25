package dev.lyrakit.lyra_editor;

import android.content.Context;
import android.view.accessibility.AccessibilityEvent;
import android.view.inputmethod.InputMethodManager;
import android.webkit.WebView;
import androidx.annotation.NonNull;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi;

/**
 * Gives a WebView of `webview_flutter` Android's focus: a page has the keyboard only while its view has the focus, and
 * the plugin offers no way to ask for that from Dart.
 */
public final class LyraEditorPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
  /** The channel the Dart side (`WebViewLyraChannel`) calls, while attached. */
  private MethodChannel channel;

  /** The engine the plugin is attached to, for finding its WebViews. */
  private FlutterPluginBinding binding;

  @Override
  public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    this.binding = binding;
    channel = new MethodChannel(binding.getBinaryMessenger(), "lyra_editor");
    channel.setMethodCallHandler(this);
  }

  @Override
  public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
    channel = null;
    this.binding = null;
  }

  /** Answers `focus` and `showKeyboard`, each with the WebView's identifier; false when there is no such WebView. */
  @Override
  public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
    final WebView view = call.arguments instanceof Number ? webView(((Number) call.arguments).longValue()) : null;
    switch (call.method) {
      case "focus":
        if (view != null) focus(view);
        break;
      case "showKeyboard":
        if (view != null) showKeyboard(view);
        break;
      default:
        result.notImplemented();
        return;
    }
    result.success(view != null);
  }

  /** The WebView with `identifier`, or null. The newer method for it is not in every version the package works with. */
  @SuppressWarnings("deprecation")
  private WebView webView(long identifier) {
    return WebViewFlutterAndroidExternalApi.getWebView(binding.getFlutterEngine(), identifier);
  }

  /** Gives `view` the focus, and moves the screen reader there. */
  private static void focus(WebView view) {
    view.requestFocus();
    view.sendAccessibilityEvent(AccessibilityEvent.TYPE_VIEW_FOCUSED);
  }

  /** Opens the on-screen keyboard for `view`: Android does that by itself only after a tap. Not when a hardware keyboard is in use. */
  private static void showKeyboard(WebView view) {
    final Object keyboard = view.getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
    if (keyboard instanceof InputMethodManager) ((InputMethodManager) keyboard).showSoftInput(view, InputMethodManager.SHOW_IMPLICIT);
  }
}
