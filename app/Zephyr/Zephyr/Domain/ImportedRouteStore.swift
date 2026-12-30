// Domain/ImportedRouteStore.swift
// Zephyr
//
// The rider's imported GPX routes and the routes they draw in the route builder: built into islands on the device,
// kept in Application Support and moored in the world at launch, before anything rides.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class ImportedRouteStore {
    struct Importing: Equatable {
        let name: String
        var progress: IslandBuilder.Progress?
    }

    /// The imported routes, in the order imported, once their islands are moored.
    private(set) var routes: [Route] = []
    private(set) var isLoading = false
    private(set) var importing: Importing?
    private(set) var errorMessage: String?

    /// Where the built islands are kept; nil keeps them for this launch only.
    @ObservationIgnored let directory: URL?
    /// Island files kept in memory where there's no directory (the mock), for sync.
    @ObservationIgnored var files: [String: Data] = [:]
    @ObservationIgnored private let builder: IslandBuilder
    /// Where the route builder's map and roads come from: the same tiles and cache as the islands.
    @ObservationIgnored let tiles: MapTileSource
    @ObservationIgnored private var climbs: [ClimbData] = []
    @ObservationIgnored private var job: Task<Route?, Never>?
    /// Setting the saved routes up at launch, awaited by tests.
    @ObservationIgnored private(set) var loading: Task<Void, Never>?
    /// Moors the islands in the world rides use, and reads their routes back; tests keep a world of their own.
    @ObservationIgnored private let moor: ([ClimbData]) -> Void
    @ObservationIgnored private let routesIn: @Sendable ([ClimbData]) -> [Route]
    /// When each route last changed here and when routes were deleted here, for sync between the rider's Macs.
    @ObservationIgnored var stamps = Stamps()
    /// Called after the rider adds or deletes a route, so it syncs to their other Macs.
    @ObservationIgnored var onChange: (() -> Void)?

    struct Stamps: Codable, Equatable {
        var routes: [String: Double] = [:]
        var tombstones: [String: Double] = [:]
    }

    init(directory: URL?, tileCache: URL?, transport: any HTTPTransport, moor: @escaping ([ClimbData]) -> Void = WorldMap.moor,
         routes: @escaping @Sendable ([ClimbData]) -> [Route] = { _ in ImportedRoutes.all() }) {
        self.directory = directory
        self.moor = moor
        routesIn = routes
        tiles = MapTileSource(transport: transport, cache: tileCache)
        builder = IslandBuilder(source: tiles)
        climbs = Self.saved(in: directory)
        stamps = Self.savedStamps(in: directory, climbs: climbs)
        moor(climbs)
        if !climbs.isEmpty { refresh() }
    }

    static func live() -> ImportedRouteStore {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return ImportedRouteStore(directory: support.appendingPathComponent("Zephyr/Routes", isDirectory: true),
                                  tileCache: caches.appendingPathComponent("Zephyr/Tiles", isDirectory: true),
                                  transport: URLSessionTransport())
    }

    /// The mock stays offline and keeps nothing, unless `-ZephyrImportCache` (Debug) gives it a scratch folder: each
    /// rider's islands in a folder of their own there, the tiles shared.
    static func mock(rider: Rider? = nil) -> ImportedRouteStore {
        guard let folder = LaunchOptions.importCache else {
            return ImportedRouteStore(directory: nil, tileCache: nil, transport: OfflineTransport())
        }
        let routes = rider.map { folder.appendingPathComponent("Riders/\($0.storageKey)/Routes", isDirectory: true) }
            ?? folder.appendingPathComponent("Routes", isDirectory: true)
        return ImportedRouteStore(directory: routes, tileCache: folder.appendingPathComponent("Tiles", isDirectory: true),
                                  transport: URLSessionTransport())
    }

    func climb(for route: Route) -> ClimbData? { climbs.first { $0.id == route.id } }

    /// The moored islands' files in the order they're moored, for the ride engine to moor the same world.
    var islandFiles: [Data] { climbs.compactMap { routeFile(id: $0.id) } }

    /// Builds the file's route into an island and moors it; returns the route once it's rideable.
    @discardableResult
    func importGPX(from url: URL) async -> Route? {
        guard importing == nil else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        errorMessage = nil
        let track: GPXTrack
        do {
            track = try GPXTrack(Data(contentsOf: url)).validated()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? GPXError.unreadable.errorDescription
            return nil
        }
        return await build(track, name: url.deletingPathExtension().lastPathComponent)
    }

    /// Builds a route into an island, a file's or one drawn in the route builder, named `fallback` if it has no name,
    /// or with neither after the town it starts from. A drawn route keeps its `plan`; an edit replaces `replacing`.
    @discardableResult
    func build(_ track: GPXTrack, name fallback: String?, plan: DrawnRoute.Plan? = nil, replacing: String? = nil) async -> Route? {
        guard importing == nil else { return nil }
        errorMessage = nil
        importing = Importing(name: track.name ?? fallback ?? "Your route")
        let builder = builder
        let job = Task { [weak self] () -> Route? in
            do {
                let built = try await builder.build(track, name: fallback, plan: plan) { progress in
                    Task { @MainActor [weak self] in self?.importing?.progress = progress }
                }
                return await self?.add(built, replacing: replacing)
            } catch is CancellationError {
                return nil
            } catch {
                self?.errorMessage = (error as? LocalizedError)?.errorDescription ?? IslandBuildError.offline.errorDescription
                return nil
            }
        }
        self.job = job
        let route = await job.value
        importing = nil
        self.job = nil
        return route
    }

    /// Where the route builder opens: the last imported route's start, if there is one.
    var lastOrigin: RoadRouter.Point? {
        climbs.last?.origin.map { RoadRouter.Point(lat: $0.lat, lon: $0.lon) }
    }

    func cancelImport() { job?.cancel() }

    func dismissError() { errorMessage = nil }

    func delete(_ route: Route) {
        remove(id: route.id)
        stamp(deleted: route.id)
        onChange?()
    }

    /// Takes a route's island out, from the world and the disk.
    func remove(id: String) {
        climbs.removeAll { $0.id == id }
        if let file = directory?.appendingPathComponent("\(id).json") { try? FileManager.default.removeItem(at: file) }
        routes.removeAll { $0.id == id }
        moor(climbs)
        refresh()
    }

    private func add(_ built: ImportedClimb, replacing: String? = nil) async -> Route? {
        let route = await take(built, replacing: replacing)
        stamp(built.climb.id)
        if let replacing, replacing != built.climb.id { stamp(deleted: replacing) }
        onChange?()
        return route
    }

    /// Keeps an island and moors it, one built here or synced from another Mac.
    func take(_ built: ImportedClimb, replacing: String? = nil) async -> Route? {
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? built.json.write(to: directory.appendingPathComponent("\(built.climb.id).json"), options: .atomic)
        } else {
            files[built.climb.id] = built.json
        }
        // An edited route takes the place of the one it was edited from.
        if let replacing, replacing != built.climb.id, let k = climbs.firstIndex(where: { $0.id == replacing }) {
            climbs[k] = built.climb
            if let file = directory?.appendingPathComponent("\(replacing).json") { try? FileManager.default.removeItem(at: file) }
        }
        // The same file again replaces its island in place.
        if let k = climbs.firstIndex(where: { $0.id == built.climb.id }) { climbs[k] = built.climb } else { climbs.append(built.climb) }
        moor(climbs)
        await rebuild()
        return routes.first { $0.id == built.climb.id }
    }

    private func refresh() {
        isLoading = true
        loading = Task { await rebuild() }
    }

    /// The world takes seconds to rebuild with its islands, so it's built off the main actor.
    private func rebuild() async {
        isLoading = true
        let climbs = climbs, routesIn = routesIn
        routes = await Task.detached(priority: .userInitiated) { routesIn(climbs) }.value
        isLoading = false
    }

    /// The saved islands, oldest first.
    private static func saved(in directory: URL?) -> [ClimbData] {
        guard let directory, let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey]) else { return [] }
        func created(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        return files.filter { $0.pathExtension == "json" }.sorted { created($0) < created($1) }
            .compactMap { (try? Data(contentsOf: $0)).flatMap(ClimbData.read) }
    }
}
