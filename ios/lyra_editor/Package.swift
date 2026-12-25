// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "lyra_editor",
  platforms: [
    .iOS("13.0")
  ],
  products: [
    .library(name: "lyra-editor", targets: ["lyra_editor"])
  ],
  dependencies: [
    // Flutter (from 3.41) puts its framework and the packages of an app's plugins next to each other.
    .package(name: "FlutterFramework", path: "../FlutterFramework"),
    .package(name: "webview_flutter_wkwebview", path: "../webview_flutter_wkwebview"),
  ],
  targets: [
    .target(
      name: "lyra_editor",
      dependencies: [
        .product(name: "FlutterFramework", package: "FlutterFramework"),
        .product(name: "webview-flutter-wkwebview", package: "webview_flutter_wkwebview"),
      ]
    )
  ]
)
