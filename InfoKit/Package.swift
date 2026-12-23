// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "InfoKit",
  platforms: [.iOS("26.0"), .macOS("15.0")],
  products: [.library(name: "InfoKit", targets: ["InfoKit"])],
  dependencies: [.package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "2.8.7")],
  targets: [
    .target(name: "InfoKit", dependencies: ["SwiftSoup"], resources: [.process("Resources")]),
    .testTarget(name: "InfoKitTests", dependencies: ["InfoKit"], resources: [.copy("Fixtures")]),
  ]
)
