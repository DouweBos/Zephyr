import AppKit
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The ride's minimap: where each zoom looks, and renders at both to `build/snapshots/world/`.
@MainActor
struct RideMinimapTests {
    private let size = CGSize(width: 220, height: 220)

    @Test func nearbyCentresTheRiderAndRouteFitsTheRoute() throws {
        let route = try #require(RouteLibrary.route(id: "three-walls"))
        let here = route.position(at: 2400)
        let nearby = MinimapFrame.nearby(x: here.x, y: here.y, size: size)
        let centre = nearby.point(here.x, here.y)
        #expect(abs(centre.x - 110) < 0.001 && abs(centre.y - 110) < 0.001)
        #expect(abs(nearby.metresPerPoint * size.width - MinimapFrame.nearbySpanM) < 0.001)
        // North is up: a point further north sits higher in the view.
        #expect(nearby.point(here.x, here.y + 100).y < centre.y)
        let whole = MinimapFrame.route(route, size: size)
        #expect(route.points.allSatisfy { whole.contains(whole.point($0.x, $0.y), inset: 5) })
        // The transform moves paths exactly as points move.
        let moved = CGPoint(x: here.x, y: here.y).applying(whole.transform), direct = whole.point(here.x, here.y)
        #expect(abs(moved.x - direct.x) < 0.001 && abs(moved.y - direct.y) < 0.001)
    }

    @Test func theMinimapRendersAtBothZooms() throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        let route = try #require(RouteLibrary.route(id: "three-walls"))
        let workout = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                   route: route, startM: 0)
        #expect(workout.placements.contains { $0.isHard })
        MinimapBackdrop.prepare()
        #expect(MinimapBackdrop.image != nil)
        let here = route.position(at: 1800)
        MinimapTiles.prepare(x: here.x, y: here.y)
        #expect(MinimapTiles.around(x: here.x, y: here.y).allSatisfy { MinimapTiles.images[$0] != nil })
        for zoom in MinimapFrame.Zoom.allCases {
            let map = RideMinimap(route: route, distance: 1800, zoom: zoom, pack: [1760, 1790, 1830, 1700, 1500],
                                  placements: workout.placements)
            let card = RideMinimapChrome(zoom: .constant(zoom), collapsed: .constant(false)) { map }
            try render("ride-minimap-\(zoom.rawValue)", card, CGSize(width: 290, height: 310))
        }
    }

    @Test func nearbyTilesCoverTheViewRoundTheRider() {
        let keys = MinimapTiles.around(x: 1234, y: -567)
        #expect(keys.count == 9 && keys.first == MinimapTiles.Key(x: 1, y: -1))
        // Nearby's 1.5 km never reaches past the 3 km the tiles span round any point.
        for key in keys { #expect(abs(Double(key.x) * 1000 + 500 - 1234) <= 1500 && abs(Double(key.y) * 1000 + 500 + 567) <= 1500) }
        #expect(MinimapFrame.nearbySpanM / 2 < MinimapTiles.sizeM)
        #expect(!MinimapPaths.towns.isEmpty)
    }

    private func render(_ name: String, _ view: some View, _ size: CGSize) throws {
        let host = NSHostingView(rootView: view.padding().background(Theme.World.sky).environment(\.colorScheme, .dark))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
    }
}
