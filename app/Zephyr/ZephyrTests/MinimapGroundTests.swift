import Observation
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
        let deadline = Date.now.addingTimeInterval(60)
        // Two tiles paint at a time; asked again each beat, as a redraw would, until this one's turn comes.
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
        #expect(ride.isInPen && ride.distance < 0)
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
}
