// Domain/ImportedRouteStore.swift
// Zephyr
//
// The rider's imported GPX routes and the routes they draw in the route builder: built into islands on the device by
// the ride engine (EngineImports), kept in Application Support and moored in the world at launch, before anything rides.

import Foundation
import Observation
import RideEngineC
import ZephyrKit

@MainActor
@Observable
final class ImportedRouteStore {
    struct Importing: Equatable {
        let name: String
        var progress: ImportProgress?
    }

    /// An island's file and what the picker shows of it (ride_imports_island).
    nonisolated struct Island: Equatable, Sendable {
        let id: String
        let name: String
        let side: String
        let isLoop: Bool
        let origin: GeoPoint?
        /// A drawn route's points, to reopen it in the builder.
        let plan: RoutePlan?
        let file: Data

        init?(file: Data) {
            let info = file.withUnsafeBytes { bytes in
                ride_imports_island(bytes.bindMemory(to: UInt8.self).baseAddress, file.count).map { String(cString: $0) }
            }
            guard let info, let o = try? JSONSerialization.jsonObject(with: Data(info.utf8)) as? [String: Any],
                  let id = o["id"] as? String else { return nil }
            self.id = id
            name = o["name"] as? String ?? id
            side = o["side"] as? String ?? ""
            isLoop = o["isLoop"] as? Bool ?? false
            origin = GeoPoint(o["origin"])
            plan = (o["plan"] as? [String: Any]).map { p in
                RoutePlan(points: GeoPoint.list(p["points"]), shape: RouteShape(rawValue: p["shape"] as? String ?? "") ?? .outAndBack,
                          name: p["name"] as? String)
            }
            self.file = file
        }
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
    /// The engine's imports: the islands' builds, and the route builder's map and roads from the same tiles and cache.
    @ObservationIgnored let imports: EngineImports
    @ObservationIgnored private var climbs: [Island] = []
    @ObservationIgnored private var job: Task<Route?, Never>?
    /// Setting the saved routes up at launch, awaited by tests.
    @ObservationIgnored private(set) var loading: Task<Void, Never>?
    /// Moors the islands in the world rides use, and reads their routes back; tests keep a world of their own.
    @ObservationIgnored private let moor: ([Island]) -> Void
    @ObservationIgnored private let routesIn: @Sendable ([Island]) -> [Route]
    /// When each route last changed here and when routes were deleted here, for sync between the rider's Macs.
    @ObservationIgnored var stamps = Stamps()
    /// Called after the rider adds or deletes a route, so it syncs to their other Macs.
    @ObservationIgnored var onChange: (() -> Void)?

    struct Stamps: Codable, Equatable {
        var routes: [String: Double] = [:]
        var tombstones: [String: Double] = [:]
    }

    init(directory: URL?, tileCache: URL?, transport: any HTTPTransport, moor: @escaping ([Island]) -> Void = ImportedRouteStore.moor,
         routes: @escaping @Sendable ([Island]) -> [Route] = { EngineImports.routes(for: $0.map(\.file)) }) {
        self.directory = directory
        self.moor = moor
        routesIn = routes
        imports = EngineImports(tileCache: tileCache, transport: transport)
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

    func climb(for route: Route) -> Island? { climbs.first { $0.id == route.id } }

    /// Whether a route rides on one of these islands.
    func isImported(_ route: Route) -> Bool { climbs.contains { $0.id == route.id } }

    /// The moored islands' files in the order they're moored, for the ride engine to moor the same world.
    var islandFiles: [Data] { climbs.map(\.file) }

    /// Moors the islands in the engine's world, and in ZephyrKit's, which the minimap still paints from.
    static func moor(_ islands: [Island]) {
        EngineImports.moor(islands.map(\.file))
        WorldMap.moor(islands.compactMap { ClimbData.read($0.file) })
    }

    /// Builds the file's route into an island and moors it; returns the route once it's rideable.
    @discardableResult
    func importGPX(from url: URL) async -> Route? {
        guard importing == nil else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        errorMessage = nil
        guard let gpx = try? Data(contentsOf: url) else {
            errorMessage = Self.unreadable
            return nil
        }
        let fallback = url.deletingPathExtension().lastPathComponent
        return await build(named: fallback) { imports in
            gpx.withUnsafeBytes { ride_imports_build_gpx(imports, $0.bindMemory(to: UInt8.self).baseAddress, gpx.count, fallback) }
        }
    }

    /// Builds the route builder's drawing into an island, keeping its points; an edit replaces `replacing`.
    @discardableResult
    func build(_ drawing: RouteBuilderModel, replacing: String? = nil) async -> Route? {
        let builder = drawing.engine, name = drawing.name
        return await build(named: name.isEmpty ? "Your route" : name, replacing: replacing) { imports in
            ride_imports_build_drawn(imports, builder.handle, name)
        }
    }

    static let unreadable = "Zephyr couldn't read that file as a GPX route."

    /// Builds an island with an engine job, shown as `name` while it builds.
    private func build(named name: String, replacing: String? = nil, _ start: @escaping (OpaquePointer) -> UInt64) async -> Route? {
        guard importing == nil else { return nil }
        errorMessage = nil
        importing = Importing(name: name)
        let imports = imports
        let job = Task { [weak self] () -> Route? in
            do {
                let built = try await imports.object(progress: { progress in
                    Task { @MainActor [weak self] in self?.importing?.progress = progress }
                }, start)
                guard let file = (built["file"] as? String).map({ Data($0.utf8) }), let island = Island(file: file) else { return nil }
                return await self?.add(island, replacing: replacing)
            } catch let error as EngineImportError where error.isCancelled {
                return nil
            } catch {
                self?.errorMessage = error.localizedDescription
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
    var lastOrigin: GeoPoint? { climbs.last?.origin }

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

    private func add(_ built: Island, replacing: String? = nil) async -> Route? {
        let route = await take(built, replacing: replacing)
        stamp(built.id)
        if let replacing, replacing != built.id { stamp(deleted: replacing) }
        onChange?()
        return route
    }

    /// Keeps an island and moors it, one built here or synced from another Mac.
    func take(_ built: Island, replacing: String? = nil) async -> Route? {
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? built.file.write(to: directory.appendingPathComponent("\(built.id).json"), options: .atomic)
        } else {
            files[built.id] = built.file
        }
        // An edited route takes the place of the one it was edited from.
        if let replacing, replacing != built.id, let k = climbs.firstIndex(where: { $0.id == replacing }) {
            climbs[k] = built
            if let file = directory?.appendingPathComponent("\(replacing).json") { try? FileManager.default.removeItem(at: file) }
        }
        // The same file again replaces its island in place.
        if let k = climbs.firstIndex(where: { $0.id == built.id }) { climbs[k] = built } else { climbs.append(built) }
        moor(climbs)
        await rebuild()
        return routes.first { $0.id == built.id }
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
        RouteBook.installImported(routes)
        isLoading = false
    }

    /// The saved islands, oldest first.
    private static func saved(in directory: URL?) -> [Island] {
        guard let directory, let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey]) else { return [] }
        func created(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        return files.filter { $0.pathExtension == "json" }.sorted { created($0) < created($1) }
            .compactMap { (try? Data(contentsOf: $0)).flatMap(Island.init(file:)) }
    }
}
