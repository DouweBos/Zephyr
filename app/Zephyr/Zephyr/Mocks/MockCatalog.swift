// Mocks/MockCatalog.swift
// Zephyr
//
// The mock plans from the Worker catalog on disk, read only when the mock runs: nothing is bundled for users.

import Foundation
import ZephyrKit

enum MockCatalog {
    /// `-ZephyrMockCatalog <path>` if given, else the repository's copy next to these sources, in any configuration,
    /// so a Release build made from the repository runs the mock too.
    static let catalog: WorkoutCatalog? = {
        let url = LaunchOptions.mockCatalog ?? repositoryCopy
        return (try? Data(contentsOf: url)).flatMap { try? WorkoutCatalog.decode($0) }
    }()

    static let repositoryCopy = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../worker/catalog/catalog.json").standardizedFileURL
}
