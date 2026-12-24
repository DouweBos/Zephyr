// swift-tools-version: 6.2
// The only package that imports Clerk; everything else sees ZephyrKit's `AccountAuthenticating`.
import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .defaultIsolation(MainActor.self),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("InferSendableFromCaptures"),
  .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
  .enableUpcomingFeature("DisableOutwardActorInference"),
  .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
  name: "ZephyrAuth",
  platforms: [.macOS(.v15), .iOS(.v18)],
  products: [
    .library(name: "ZephyrAuth", targets: ["ZephyrAuth"]),
  ],
  dependencies: [
    .package(path: "../ZephyrKit"),
    .package(url: "https://github.com/clerk/clerk-ios", .upToNextMinor(from: "1.6.1")),
  ],
  targets: [
    .target(
      name: "ZephyrAuth",
      dependencies: ["ZephyrKit", .product(name: "ClerkKit", package: "clerk-ios")],
      path: "Sources/ZephyrAuth",
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "ZephyrAuthTests",
      dependencies: ["ZephyrAuth"],
      path: "Tests/ZephyrAuthTests",
      swiftSettings: swiftSettings
    ),
  ],
  swiftLanguageModes: [.v5]
)
