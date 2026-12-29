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
    .executable(name: "zephyr-island", targets: ["zephyr-island"]),
  ],
  targets: [
    .target(
      name: "ZephyrKit",
      path: "Packages/ZephyrKit/Sources/ZephyrKit",
      resources: [.copy("Resources/Climbs"), .copy("Resources/Aeolia")],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "ZephyrKitTests",
      dependencies: ["ZephyrKit"],
      path: "Packages/ZephyrKit/Tests/ZephyrKitTests",
      swiftSettings: swiftSettings
    ),
    .target(name: "ZephyrIsland", dependencies: ["ZephyrKit"], path: "Packages/ZephyrKit/Sources/ZephyrIsland", swiftSettings: swiftSettings),
    .executableTarget(name: "zephyr-island", dependencies: ["ZephyrIsland"], path: "Packages/ZephyrKit/Sources/zephyr-island",
                      swiftSettings: swiftSettings),
    .testTarget(name: "ZephyrIslandTests", dependencies: ["ZephyrIsland", "zephyr-island"], path: "Packages/ZephyrKit/Tests/ZephyrIslandTests",
                swiftSettings: swiftSettings),
  ],
  swiftLanguageModes: [.v5]
)
