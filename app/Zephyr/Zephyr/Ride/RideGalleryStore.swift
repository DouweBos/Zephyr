// Ride/RideGalleryStore.swift
// Zephyr
//
// Where ride galleries live: a folder per ride under Application Support (the mock's under a scratch folder), each with
// a manifest naming its activity and moments. The newest rides' galleries are kept, the oldest go.

import Foundation
import ZephyrKit

struct RideGalleryStore {
    let root: URL
    /// Galleries kept, newest first; older rides' go, so the stills stay bounded however many rides there are.
    static let keptRides = 100

    struct Manifest: Codable, Equatable {
        var activityID: String?
        var moments: [RideMoment]
        var files: [String]
    }

    /// A kept still and the activity it belongs to.
    struct SavedStill {
        let activityID: String
        let moment: RideMoment
        let file: URL
    }

    static var standard: RideGalleryStore {
        RideGalleryStore(root: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr/Ride Gallery", isDirectory: true))
    }

    /// The mock's and the tests': `-ZephyrGalleryFolder`, or a scratch folder.
    static var temporary: RideGalleryStore {
        RideGalleryStore(root: LaunchOptions.galleryFolder
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrMockGallery", isDirectory: true))
    }

    func folder(for rideID: String) -> URL { root.appendingPathComponent(rideID, isDirectory: true) }

    private func manifestURL(_ folder: URL) -> URL { folder.appendingPathComponent("gallery.json") }

    func manifest(in folder: URL) -> Manifest? {
        (try? Data(contentsOf: manifestURL(folder))).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
    }

    func save(_ manifest: Manifest, in folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(manifest).write(to: manifestURL(folder), options: .atomic)
    }

    /// An activity's stills, in the order taken.
    func stills(forActivity id: String) -> [(moment: RideMoment, file: URL)] {
        for folder in galleries() {
            guard let manifest = manifest(in: folder), manifest.activityID == id else { continue }
            return zip(manifest.moments, manifest.files).map { ($0, folder.appendingPathComponent($1)) }
        }
        return []
    }

    /// The newest saved rides' stills with their activities, newest ride first, for Progress's gallery.
    func recentStills(rides: Int) -> [SavedStill] {
        var stills: [SavedStill] = []
        var kept = 0
        for folder in galleries() where kept < rides {
            guard let manifest = manifest(in: folder), let id = manifest.activityID, !manifest.files.isEmpty else { continue }
            kept += 1
            stills += zip(manifest.moments, manifest.files).map {
                SavedStill(activityID: id, moment: $0, file: folder.appendingPathComponent($1))
            }
        }
        return stills
    }

    /// Every ride's folder, newest first.
    func galleries() -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys)) ?? []
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return folders.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }.sorted { date($0) > date($1) }
    }

    /// Drops the oldest rides' galleries beyond `keptRides`, and any never linked to a saved activity but the newest.
    func prune(keeping kept: Int = keptRides) {
        let folders = galleries()
        for (k, folder) in folders.enumerated() where k >= kept || (k > 0 && manifest(in: folder)?.activityID == nil) {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
