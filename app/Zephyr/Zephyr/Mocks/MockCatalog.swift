// Mocks/MockCatalog.swift
// Zephyr
//
// The mock plans from the repository's copy of the Worker catalog, read from disk in debug builds only.

import Foundation
import ZephyrKit

enum MockCatalog {
    static let catalog: WorkoutCatalog? = {
        #if DEBUG
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../worker/catalog/catalog.json").standardizedFileURL
        return (try? Data(contentsOf: url)).flatMap { try? WorkoutCatalog.decode($0) }
        #else
        return nil
        #endif
    }()
}
