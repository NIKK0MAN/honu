// swift-tools-version: 5.9
import PackageDescription

// mpv and FFmpeg, each a framework of its own that anyone can replace.
// tools/mpv.sh fetches them.
let frameworks = [
  "Ass", "Avcodec", "Avfilter", "Avformat", "Avutil", "Dav1d", "Freetype", "Fribidi", "Harfbuzz",
  "Mbedcrypto", "Mbedtls", "Mbedx509", "Mpv", "Png16", "Swresample", "Swscale", "Uchardet", "Xml2",
]

let package = Package(
  name: "honu_mpv",
  platforms: [.iOS("15.0")],
  products: [.library(name: "honu-mpv", targets: ["honu_mpv"])],
  dependencies: [.package(name: "FlutterFramework", path: "../FlutterFramework")],
  targets: [
    .target(
      name: "honu_mpv",
      dependencies: [.product(name: "FlutterFramework", package: "FlutterFramework")]
        + frameworks.map { .target(name: $0) },
      resources: [.process("PrivacyInfo.xcprivacy")])
  ] + frameworks.map { .binaryTarget(name: $0, path: "Frameworks/\($0).xcframework") }
)
