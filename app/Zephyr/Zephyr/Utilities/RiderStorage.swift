// Utilities/RiderStorage.swift
// Zephyr
//
// Where one rider's things live on a Mac shared by several: a folder under Application Support and a defaults suite
// of their own, so no rider ever reads another's plan, rides, checkpoints, routes or settings.

import Foundation
import ZephyrKit

struct RiderStorage {
    /// Nil keeps files in memory (the mock without a scratch folder).
    let directory: URL?
    let suiteName: String
    let defaults: UserDefaults

    init(directory: URL?, suiteName: String) {
        self.directory = directory
        self.suiteName = suiteName
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
        if let directory { try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
    }

    static func live(_ rider: Rider) -> RiderStorage {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RiderStorage(directory: support.appendingPathComponent("Zephyr/Riders/\(rider.storageKey)", isDirectory: true),
                            suiteName: "dev.houwert.zephyr.rider.\(rider.storageKey)")
    }

    /// The mock's riders keep their settings apart from the real ones, and from each other.
    static func mock(_ rider: Rider, folder: URL? = nil) -> RiderStorage {
        RiderStorage(directory: folder?.appendingPathComponent(rider.storageKey, isDirectory: true),
                     suiteName: "dev.houwert.zephyr.mock.rider.\(rider.storageKey)")
    }

    func subdirectory(_ name: String) -> URL? { directory?.appendingPathComponent(name, isDirectory: true) }

    /// Signing a rider out of this Mac takes everything of theirs with it.
    func remove() {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        defaults.removePersistentDomain(forName: suiteName)
    }
}
