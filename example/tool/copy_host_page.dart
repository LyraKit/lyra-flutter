import 'dart:io';

/// The host page's files, as `@stella/lyra-webview` builds them.
const List<String> hostFiles = ['index.html', 'lyra-webview-host.js'];

/// Copies the WebView bridge's host page into the example's assets (`assets/lyra/`).
///
/// `dart run tool/copy_host_page.dart [folder]`: the folder holding `index.html` and `lyra-webview-host.js`; by
/// default the Lyra repository's `packages/lyra-webview/dist/host/` (build it with
/// `pnpm --filter @stella/lyra-webview build:host`). An app does the same with the files from
/// `node_modules/@stella/lyra-webview/dist/host/` or the GitLab release.
void main(List<String> args) {
  final example = File.fromUri(Platform.script).parent.parent;
  final source = Directory(args.isNotEmpty ? args.first : '${example.path}/../../packages/lyra-webview/dist/host');
  final target = Directory('${example.path}/assets/lyra')..createSync(recursive: true);
  for (final name in hostFiles) {
    final file = File('${source.path}/$name');
    if (!file.existsSync()) {
      stderr.writeln('No ${file.path}: build the host page first (pnpm --filter @stella/lyra-webview build:host), or name its folder.');
      exitCode = 1;
      return;
    }
    file.copySync('${target.path}/$name');
  }
  stdout.writeln('Copied the host page into ${target.path}');
}
