import Observation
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

    private func rgb(_ image: CGImage, _ column: Int, _ row: Int) -> SIMD3<Double> {
        let data = image.dataProvider!.data! as Data, k = row * image.bytesPerRow + column * 4
        return SIMD3(Double(data[k]), Double(data[k + 1]), Double(data[k + 2])) / 255
    }

    /// The Alpe's foot, where the engine moors its island behind Summit Isle's gate.
    private func alpeFoot() throws -> RoutePoint {
        try #require(EngineRoutes.route(id: "alpe-dhuez")?.points.first)
    }

    @Test func aClimbsIslandIsPaintedWhereTheEngineMoorsItOverTheSea() throws {
        let palette = MinimapBackdrop.Palette(), foot = try alpeFoot()
        // The backdrop reaches the island, with sea round it rather than nothing.
        let painted = try #require(MinimapBackdrop.paint(palette))
        let extent = painted.extent, backdrop = try #require(painted.image)
        #expect(extent.maxY > foot.y + 1000 && extent.minX < foot.x)
        let pixel = { (x: Double, y: Double) in
            self.rgb(backdrop, Int((x - extent.minX) / MinimapBackdrop.metresPerPixel), Int((extent.maxY - y) / MinimapBackdrop.metresPerPixel))
        }
        #expect(simd_distance(pixel(foot.x, foot.y), palette.sea) > 0.1, "land at the Alpe's foot")
        #expect(simd_distance(pixel(foot.x, extent.maxY - 500), palette.sea) < 0.02, "open sea north of the islands")
        // The sharp tiles there are land too, never the old bridged islands' empty sea.
        let tile = try #require(MinimapBackdrop.paint(palette, minX: foot.x - 50, maxY: foot.y + 50, width: 20, height: 20,
                                                      metresPerPixel: 5, detail: true))
        #expect(simd_distance(rgb(tile, 10, 10), palette.sea) > 0.1)
    }

    @Test func aSharpTilePaintsQuickly() throws {
        let foot = try alpeFoot(), palette = MinimapBackdrop.Palette()
        _ = MinimapBackdrop.paint(palette, minX: foot.x, maxY: foot.y, width: 4, height: 4, metresPerPixel: 5, detail: true)
        let started = Date.now
        let image = MinimapBackdrop.paint(palette, minX: foot.x - 500, maxY: foot.y + 500, width: 400, height: 400, metresPerPixel: 2.5,
                                          detail: true)
        // A flat view's card wants a dozen of these as the ride starts; each took over five seconds when every pixel
        // worked out its own ground.
        #expect(image != nil && Date.now.timeIntervalSince(started) < 1.5)
    }
}
