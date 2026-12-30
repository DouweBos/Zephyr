// Mocks/MockCatalog.swift
// Zephyr
//
// The mock's catalog, as the mock backend serves it (every workout expanded by the engine), read at once so the
// library is there before the first screen: nothing is bundled for users.

import Foundation
import ZephyrKit

enum MockCatalog {
    static let catalog: WorkoutCatalog? = {
        guard let answer = try? MockBackend.shared.call(["op": "catalog"]), let body = answer["body"] as? String else { return nil }
        return try? WorkoutCatalog.decode(Data(body.utf8))
    }()
}
