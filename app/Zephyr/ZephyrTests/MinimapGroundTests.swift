import Observation
import RideEngineC
import simd
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The minimap's ground lands off the main actor; a map standing still (a rider in a race's pen) must still pick it up.
@MainActor
struct MinimapGroundTests {
    /// Out at sea off Aeolia, at a scale no map draws, so no other test has painted it.
    private func freshKey() -> MinimapTiles.Key {
        MinimapTiles.Key(x: -15, y: -16, metresPerPixel: 30 + Double.random(in: 0..<10).rounded(.down) + 0.5)
    }

    @Test func aTileLandingOffTheMainActorBumpsTheGroundRevision() async throws {
        let key = freshKey(), before = MinimapTiles.revision.count
        // Generous: with the whole suite drawing at once, the painters and the main actor are slow to come round.
        let deadline = Date.now.addingTimeInterval(300)
        // A few tiles paint at a time; asked again each beat, as a redraw would, until this one's turn comes.
        while MinimapTiles.images[key] == nil, Date.now < deadline {
            _ = MinimapTiles.tiles([key])
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(MinimapTiles.images[key] != nil)
        #expect(MinimapTiles.revision.count > before)
    }

    @Test func aMapInThePenRedrawsWhenItsGroundLandsThoughNothingMoved() throws {
        let app = AppSession.mock()
        let race = RideEvent(id: "pen", kind: .race, name: "Harbour Crit City", start: .now.addingTimeInterval(300),
                             routeID: "harbour-crit", laps: 3, fieldSize: 20)
        app.joinEvent(race, penSeconds: 60)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        // On a loop the pen lines up where the road has room for it, which needn't be behind the route's start.
        #expect(ride.isInPen && ride.phase == .ready)
        // The same map at the same distance: only the ground landing can make SwiftUI draw it again, so its body
        // has to depend on the ground's revision.
        let map = RideMinimap(route: ride.route, distance: ride.distance, style: .flat)
        var redraws = false
        withObservationTracking { _ = map.body } onChange: { redraws = true }
        #expect(!redraws)
        MinimapTiles.prepare([freshKey()])
        #expect(redraws, "the ground landed, so the map draws again to pick it up")
        var backdropRedraws = false
        withObservationTracking { _ = map.body } onChange: { backdropRedraws = true }
        MinimapTiles.revision.bump()
        #expect(backdropRedraws)
        app.closeZephyrRide()
    }

    /// The Mur de Huy built by the ride engine from the recorded tiles, moored in a world of its own.
    private func importedWorld() async throws -> (WorldMap, ClimbIsland) {
        let gpx = try Data(contentsOf: ImportedRouteStoreTests.fixtures.appendingPathComponent("out-and-back.gpx"))
        let imports = EngineImports(tileCache: nil, transport: RecordedTiles())
        let built = try await imports.object { handle in
            gpx.withUnsafeBytes { ride_imports_build_gpx(handle, $0.bindMemory(to: UInt8.self).baseAddress, gpx.count, "Mur") }
        }
        let file = try #require((built["file"] as? String).map { Data($0.utf8) })
        let world = WorldMap(imported: [try #require(ClimbData.read(file))])
        return (world, try #require(world.islands.first { $0.climb.isImported }))
    }

    private func rgb(_ image: CGImage, _ column: Int, _ row: Int) -> SIMD3<Double> {
        let data = image.dataProvider!.data! as Data, k = row * image.bytesPerRow + column * 4
        return SIMD3(Double(data[k]), Double(data[k + 1]), Double(data[k + 2])) / 255
    }

    /// The colour is `expected` shaded: every channel scaled alike.
    private func isShaded(_ c: SIMD3<Double>, _ expected: SIMD3<Double>) -> Bool {
        let ratio = c / expected, k = (ratio.x + ratio.y + ratio.z) / 3
        return (0.55...1.15).contains(k) && [ratio.x, ratio.y, ratio.z].allSatisfy { abs($0 - k) < 0.08 }
    }

    @Test func anImportedIslandsGroundIsPaintedFromItsCoverOverTheSea() async throws {
        let (world, island) = try await importedWorld()
        let palette = MinimapBackdrop.Palette()
        // The backdrop reaches the island, with sea round it rather than nothing.
        let extent = MinimapBackdrop.extent(of: world)
        #expect(extent.minY <= island.minY - MinimapBackdrop.seaMarginM && extent.minX <= island.minX)
        let backdrop = try #require(MinimapBackdrop.paint(palette, world: world).image)
        let offshore = (x: island.minX - 1000, y: island.minY - 1000)
        let column = Int((offshore.x - extent.minX) / MinimapBackdrop.metresPerPixel)
        let row = Int((extent.maxY - offshore.y) / MinimapBackdrop.metresPerPixel)
        #expect(simd_distance(rgb(backdrop, column, row), palette.sea) < 0.02)
        // Woods and villages where the map has them, from points whose whole neighbourhood is that cover.
        func uniform(_ cover: ClimbCover) -> (x: Double, y: Double)? {
            for x in stride(from: island.minX, through: island.maxX, by: 100) {
                for y in stride(from: island.minY, through: island.maxY, by: 100) where world.terrain(x: x, y: y) > 10 {
                    let reach = [-90.0, -45, 0, 45, 90]
                    if reach.allSatisfy({ dx in reach.allSatisfy { island.cover(x: x + dx, y: y + $0) == cover } }) { return (x, y) }
                }
            }
            return nil
        }
        let wood = try #require(uniform(.forest)), town = try #require(uniform(.village))
        for (p, cover) in [(wood, ClimbCover.forest), (town, .village)] {
            let image = try #require(MinimapBackdrop.paint(palette, world: world, minX: p.x - 50, maxY: p.y + 50, width: 20, height: 20,
                                                           metresPerPixel: 5, detail: true))
            let h = world.terrain(x: p.x, y: p.y)
            let dried = simd_mix(palette.grass, palette.dry, SIMD3(repeating: min(1, h / 600) * 0.6))
            let expected = cover == .forest ? palette.forest : simd_mix(dried, palette.village, SIMD3(repeating: 0.3))
            #expect(isShaded(rgb(image, 10, 10), expected), "\(cover) is painted as \(cover)")
        }
    }

    @Test func aSharpTilePaintsQuickly() async throws {
        let (world, island) = try await importedWorld()
        let foot = island.road[island.road.count / 2], palette = MinimapBackdrop.Palette()
        let started = Date.now
        let image = MinimapBackdrop.paint(palette, world: world, minX: foot.x - 500, maxY: foot.y + 500, width: 400, height: 400,
                                          metresPerPixel: 2.5, detail: true)
        // A flat view's card wants a dozen of these as the ride starts; each took over five seconds when every pixel
        // worked out its own ground.
        #expect(image != nil && Date.now.timeIntervalSince(started) < 1.5)
    }
}
