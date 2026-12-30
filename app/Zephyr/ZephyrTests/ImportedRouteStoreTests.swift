import Foundation
import Testing
@testable import Zephyr
import ZephyrKit

/// The store over the recorded Mur de Huy tiles, built by the ride engine; moored only in a log, so other tests keep Aeolia's world.
@MainActor
struct ImportedRouteStoreTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../Packages/ZephyrKit/Tests/Fixtures/GPXImport").standardizedFileURL

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-routes-\(UUID().uuidString)")

    private func store(moored: MooredLog? = nil) -> ImportedRouteStore {
        let moored = moored ?? MooredLog()
        return ImportedRouteStore(directory: folder.appendingPathComponent("Routes"), tileCache: nil, transport: RecordedTiles(),
                                  moor: { moored.ids = $0.map(\.id) })
    }

    @Test func anImportedRouteIsRideableAndKeptBetweenLaunches() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let moored = MooredLog()
        let first = store(moored: moored)
        let route = try #require(await first.importGPX(from: Self.fixtures.appendingPathComponent("out-and-back.gpx")))
        #expect(route.name == "Mur de Huy" && route.isLoop)
        #expect(first.routes.map(\.id) == [route.id])
        #expect(moored.ids == [route.id])
        #expect(first.climb(for: route)?.side == "from Huy")
        #expect(route.segments.contains { $0.segment.kind == .climb })
        // Relaunched: the island is read back and moored before anything rides.
        let again = MooredLog()
        let second = store(moored: again)
        #expect(again.ids == [route.id])
        await second.loading?.value
        #expect(second.routes.map(\.id) == [route.id])
    }

    @Test func todaysWorkoutCanBeMatchedToAnImportedRoute() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let imported = try #require(await store().importGPX(from: Self.fixtures.appendingPathComponent("out-and-back.gpx")))
        let flat = try #require(EngineRoutes.route(id: "polder-ring"))
        let physics = RidePhysics(riderKg: 75)
        let hard = try #require(WorkoutLibrary.templates(in: .threshold).first)
        let easy = try #require(WorkoutLibrary.templates(in: .recovery).first)
        // Hard intervals go up the Mur rather than round the polders; an easy spin stays on the flat.
        #expect(RouteWorkout.best(for: hard, ftp: 250, physics: physics, routes: [flat, imported])?.route.id == imported.id)
        #expect(RouteWorkout.best(for: easy, ftp: 250, physics: physics, routes: [flat, imported])?.route.id == flat.id)
    }

    @Test func aFileThatCantBeImportedSaysWhyAndAddsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("notes.gpx")
        try Data("not a route".utf8).write(to: file)
        let store = store()
        #expect(await store.importGPX(from: file) == nil)
        #expect(store.errorMessage == "That file isn't a GPX track or route Zephyr can read.")
        #expect(store.routes.isEmpty && store.importing == nil)
    }

    @Test func deletingARouteTakesItsIslandAway() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let moored = MooredLog()
        let store = store(moored: moored)
        let route = try #require(await store.importGPX(from: Self.fixtures.appendingPathComponent("loop.gpx")))
        store.delete(route)
        await store.loading?.value
        #expect(store.routes.isEmpty)
        #expect(moored.ids.isEmpty)
        // No island left; only the tombstone that tells the rider's other Macs.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Routes").path) == [ImportedRouteStore.stampsFile])
        #expect(store.routeTombstones[route.id] != nil && store.routeStamps.isEmpty)
    }
}

@MainActor
final class MooredLog {
    var ids: [String] = []
}

/// The recorded tiles by URL; anything else is missing, as open sea is.
struct RecordedTiles: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let tiles = ImportedRouteStoreTests.fixtures.appendingPathComponent("tiles")
        let tail = url.pathComponents.suffix(3).joined(separator: "/")
        let file = url.path == "/planet" ? tiles.appendingPathComponent("planet.json")
            : tiles.appendingPathComponent((url.host == "tiles.openfreemap.org" ? "openfreemap/" : "terrarium/") + tail)
        let data = try? Data(contentsOf: file)
        return (data ?? Data(), HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }
}
