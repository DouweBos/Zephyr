// swift-tools-version: 6.2
// The UI-free training engine. Keep the targets and settings in step with the root Package.swift.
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
  name: "ZephyrKit",
  platforms: [.macOS(.v15), .iOS(.v18)],
  products: [
    .library(name: "ZephyrKit", targets: ["ZephyrKit"]),
    .executable(name: "zephyr-island", targets: ["zephyr-island"]),
  ],
  targets: [
    .target(name: "ZephyrKit", path: "Sources/ZephyrKit", resources: [.copy("Resources/Climbs"), .copy("Resources/Aeolia")],
            swiftSettings: swiftSettings),
    .testTarget(
      name: "ZephyrKitTests",
      dependencies: ["ZephyrKit"],
      path: "Tests/ZephyrKitTests",
      swiftSettings: swiftSettings
    ),
    .target(name: "ZephyrIsland", dependencies: ["ZephyrKit"], path: "Sources/ZephyrIsland", swiftSettings: swiftSettings),
    .executableTarget(name: "zephyr-island", dependencies: ["ZephyrIsland"], path: "Sources/zephyr-island",
                      swiftSettings: swiftSettings),
    .testTarget(name: "ZephyrIslandTests", dependencies: ["ZephyrIsland", "zephyr-island"], path: "Tests/ZephyrIslandTests",
                swiftSettings: swiftSettings),
  ],
  swiftLanguageModes: [.v5]
)
