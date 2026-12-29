// Domain/ImportedRouteStore+Sync.swift
// Zephyr
//
// Imported routes as route sync sees them: each island's file and when it changed, kept beside the islands.

import Foundation
import ZephyrKit

extension ImportedRouteStore: RouteSyncStore {
    var routeStamps: [String: Double] { stamps.routes }
    var routeTombstones: [String: Double] { stamps.tombstones }

    func routeFile(id: String) -> Data? {
        if let file = directory?.appendingPathComponent("\(id).json"), let data = try? Data(contentsOf: file) { return data }
        return files[id]
    }

    func takeRoute(_ json: Data, stamp: Double) async {
        guard let built = ImportedClimb(json: json) else { return }
        stamps.routes[built.climb.id] = stamp
        stamps.tombstones[built.climb.id] = nil
        saveStamps()
        await take(built)
    }

    func dropRoute(id: String, stamp: Double) {
        remove(id: id)
        files[id] = nil
        stamps.routes[id] = nil
        saveStamps()
    }

    /// Now, in milliseconds since 1970, as the Worker keeps each route's time.
    static var now: Double { (Date.now.timeIntervalSince1970 * 1000).rounded() }

    func stamp(_ id: String) {
        stamps.routes[id] = Self.now
        stamps.tombstones[id] = nil
        saveStamps()
    }

    func stamp(deleted id: String) {
        stamps.routes[id] = nil
        stamps.tombstones[id] = Self.now
        saveStamps()
    }

    private func saveStamps() {
        guard let directory, let data = try? JSONEncoder().encode(stamps) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent(Self.stampsFile), options: .atomic)
    }

    static let stampsFile = "routes.sync"

    /// The saved stamps; an island saved before sync kept any takes its file's date, so it goes up once.
    static func savedStamps(in directory: URL?, climbs: [ClimbData]) -> Stamps {
        guard let directory else { return Stamps() }
        var stamps = (try? Data(contentsOf: directory.appendingPathComponent(stampsFile)))
            .flatMap { try? JSONDecoder().decode(Stamps.self, from: $0) } ?? Stamps()
        for climb in climbs where stamps.routes[climb.id] == nil {
            let file = directory.appendingPathComponent("\(climb.id).json")
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
            stamps.routes[climb.id] = (modified.timeIntervalSince1970 * 1000).rounded()
        }
        return stamps
    }
}
