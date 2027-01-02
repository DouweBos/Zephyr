import CryptoKit
import Foundation
import RideEngineC
import Testing
import ZephyrKit
@testable import Zephyr

/// The level streamed as world tiles (spec/composites/world-tiles.md): the mock's server, the offline route filter,
/// the silent fetch when a route is picked and the free ride's turn-round.
@MainActor @Suite(.serialized)
struct WorldTilesTests {
    private func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    private func scratch(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WorldTilesTests-\(name)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Streams from an empty cache and no bundle, every file from the mock, for worlds and fetches from now on.
    private func streamFromNothing(_ cache: URL) async {
        _ = EngineRoutes.loadDesign()
        #expect(ride_tiles_configure(cache.path, nil) == 0, "a fresh cache has no manifest")
        await EngineTiles.refreshManifest()
        #expect(ride_tiles_manifest_version() == 1)
    }

    /// Back to the launch's cache and the checkout's level as the bundle.
    private func restore(_ cache: URL) async {
        _ = ride_tiles_configure(EngineTiles.cacheDirectory.path, WorldResources.levelDirectory?.path)
        await EngineTiles.refreshManifest()
        try? FileManager.default.removeItem(at: cache)
    }

    @Test func theMockServesTheCheckoutsLevelAsTiles() async throws {
        let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.invalid")!, transport: MockWorldTiles.shared) { nil }
        let manifest = try #require(try await api.worldManifest())
        #expect(manifest.head.version == 1 && manifest.head.level == "aeolia")
        let files = try #require((try JSONSerialization.jsonObject(with: manifest.data) as? [String: Any])?["files"] as? [String: String])
        #expect(files.count > 3000 && files["level.json"] != nil)
        let hash = try #require(files["roads.json"])
        let tile = try await api.worldTile(hash: hash)
        #expect(tile.status == 200 && hex(tile.data) == hash)
        #expect(try await api.worldManifest(etag: manifest.etag) == nil, "unchanged, it answers 304")
        #expect(try await api.worldTile(hash: String(repeating: "0", count: 64)).status == 404)
        // Packs too: the level-wide files' pack unzips to its members' bytes.
        let packs = try #require((try JSONSerialization.jsonObject(with: manifest.data) as? [String: Any])?["packs"] as? [String: [[Any]]])
        let (id, members) = try #require(packs.first { $0.value.contains { $0.first as? String == "roads.json" } })
        let pack = try await api.worldPack(id: id)
        #expect(pack.status == 200 && pack.data.starts(with: [0x1f, 0x8b]), "gzip")
        #expect(members.count >= 5 && packs.count > 20)
    }

    @Test func offlineOnlyRoutesWhoseTilesAreHereAreOffered() async throws {
        EngineRoutes.install()
        let library = EngineRoutes.all
        let here = try #require(library.first), away = library[1]
        EngineTiles.setAvailability(streaming: true, online: false, onDevice: [here.id])
        let libraryIDs = Set(library.map(\.id))
        #expect(EngineRoutes.offered.map(\.id).filter(libraryIDs.contains) == [here.id])
        #expect(EngineTiles.status.isOffered(here) && !EngineTiles.status.isOffered(away))
        #expect(!EngineTiles.isOffered(away.id))
        // Online, or with the level bundled and not streamed, every route is offered.
        EngineTiles.setAvailability(streaming: true, online: true, onDevice: [here.id])
        #expect(EngineTiles.status.isOffered(away) && EngineRoutes.offered.filter { libraryIDs.contains($0.id) }.count == library.count)
        EngineTiles.setAvailability(streaming: false, online: false, onDevice: nil)
        #expect(EngineTiles.status.isOffered(away))
        await EngineTiles.refreshAvailability()
    }

    @Test func pickingARouteFetchesItsTilesBehindTheLoadingCard() async throws {
        let app = AppSession.mock()
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
        let cache = scratch("pick")
        await streamFromNothing(cache)
        #expect(EngineTiles.mayNeedFetch(route))
        // `-ZephyrRoute` picks before the first availability is worked out: it still fetches first.
        EngineTiles.setAvailability(streaming: false, online: true, onDevice: nil)
        #expect(EngineTiles.mayNeedFetch(route))
        var sawCard = false
        let watcher = Task { @MainActor in
            while !Task.isCancelled {
                if app.zephyrRideStarting != nil { sawCard = true }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        #expect(await app.readyToRide(route))
        watcher.cancel()
        #expect(sawCard, "the loading card shows while the tiles come")
        #expect(app.zephyrRideStarting == nil)
        #expect(EngineTiles.status.onDevice?.contains(route.id) == true)
        let fetched = (try? FileManager.default.contentsOfDirectory(atPath: cache.appendingPathComponent("tiles").path)) ?? []
        #expect(fetched.count > 100 && fetched.allSatisfy { $0.count == 64 })
        #expect(!EngineTiles.mayNeedFetch(route), "picked again, it starts at once")
        await restore(cache)
    }

    @Test func offlineTheRidersFreeRideSaysItTurnsRound() async throws {
        let cache = scratch("free-session")
        await streamFromNothing(cache)
        UserDefaults.standard.set(true, forKey: "ZephyrMockOffline")
        ride_tiles_set_online(0)
        defer { UserDefaults.standard.removeObject(forKey: "ZephyrMockOffline") }
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 300)
        ride.start()
        var said: RideAnnouncement?
        for _ in 1...(20 * 60 * 10) where said == nil {
            ride.tick(dt: 0.05)
            if ride.announcement?.kind == .turnRound { said = ride.announcement }
        }
        #expect(said?.message == "Turning round: the road ahead isn't on this device yet. Connect to ride on.")
        ride_tiles_set_online(1)
        await restore(cache)
    }

    @Test func offlineTheFreeRideTurnsRoundWithAWarning() async throws {
        let cache = scratch("free")
        await streamFromNothing(cache)
        // Offline for these lines only (the mock's fetches fail), with nothing of the island on the device.
        UserDefaults.standard.set(true, forKey: "ZephyrMockOffline")
        ride_tiles_set_online(0)
        let ride = try #require(EngineFreeRide())
        let first = try #require(ride.traversals.first)
        let extended = ride.extendIfNeeded(at: ride.route.lengthM - 100)
        UserDefaults.standard.removeObject(forKey: "ZephyrMockOffline")
        ride_tiles_set_online(1)
        #expect(extended)
        #expect(ride.warning == "Turning round: the road ahead isn't on this device yet. Connect to ride on.")
        #expect(ride.traversals.last == Traversal(road: first.road, forward: !first.forward))
        await restore(cache)
    }
}
