// swift-tools-version: 6.2
// Builds and tests ZephyrKit from the repository root, and exposes it to other apps that depend on this repository
// by URL. Zephyr itself uses Packages/* as local packages; keep the targets and settings here in step with their
// manifests. ZephyrAuth (Clerk) builds on its own: `swift test --package-path Packages/ZephyrAuth`.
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
  name: "Zephyr",
  platforms: [.macOS(.v15), .iOS(.v18)],
  products: [
    .library(name: "ZephyrKit", targets: ["ZephyrKit"]),
  ],
  targets: [
    .target(
      name: "ZephyrKit",
      path: "Packages/ZephyrKit/Sources/ZephyrKit",
      resources: [.copy("Resources/Climbs"), .copy("Resources/Aeolia")],
      swiftSettings: swiftSettings
    ),
    .target(name: "ZephyrKitTestDesign", path: "Packages/ZephyrKit/Tests/ZephyrKitTestDesign"),
    .testTarget(
      name: "ZephyrKitTests",
      dependencies: ["ZephyrKit", "ZephyrKitTestDesign"],
      path: "Packages/ZephyrKit/Tests/ZephyrKitTests",
      swiftSettings: swiftSettings
    ),
  ],
  swiftLanguageModes: [.v5]
)
