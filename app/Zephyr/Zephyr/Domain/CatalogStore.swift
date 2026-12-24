// Domain/CatalogStore.swift
// Zephyr
//
// The workout catalog from the Worker: the last copy on disk at launch, a fresh one fetched in the background.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class CatalogStore {
    enum Phase: Equatable { case loading, ready, unavailable }

    private(set) var phase: Phase
    /// The loaded catalog's version; views read it so they redraw when a new catalog arrives.
    private(set) var version: String
    /// Called when a new catalog replaced the library, so plans can fill in.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let api: ZephyrAPI
    @ObservationIgnored private let cacheURL: URL?
    @ObservationIgnored private var etag: String?

    /// Loads `cached` (or the copy at `cacheURL`) straight away, so plans and the library work offline.
    init(api: ZephyrAPI, cacheURL: URL?, cached: WorkoutCatalog? = nil) {
        self.api = api
        self.cacheURL = cacheURL
        let stored = cached ?? cacheURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? WorkoutCatalog.decode($0) }
        if let stored {
            WorkoutLibrary.load(stored)
            etag = UserDefaults.standard.string(forKey: Self.etagKey)
        }
        phase = WorkoutLibrary.isLoaded ? .ready : .loading
        version = WorkoutLibrary.version
    }

    static let etagKey = "ZephyrCatalogETag"

    static var liveCacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr", isDirectory: true).appendingPathComponent("catalog.json")
    }

    func refresh() async {
        if !WorkoutLibrary.isLoaded { phase = .loading }
        do {
            guard let fresh = try await api.catalog(etag: WorkoutLibrary.isLoaded ? etag : nil) else {
                phase = .ready
                return
            }
            WorkoutLibrary.load(fresh.catalog)
            version = fresh.catalog.version + (fresh.etag ?? "")
            etag = fresh.etag
            if let cacheURL {
                try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fresh.data.write(to: cacheURL, options: .atomic)
                UserDefaults.standard.set(fresh.etag, forKey: Self.etagKey)
            }
            phase = .ready
            onChange?()
        } catch {
            phase = WorkoutLibrary.isLoaded ? .ready : .unavailable
        }
    }
}
