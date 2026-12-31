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
        let route = try #require(EngineRoutes.route(id: "three-walls"))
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
        let route = try #require(EngineRoutes.route(id: "three-walls"))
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

    @Test func theCompanionsNearbyLooksUpTheRoadAndNamesWhatsComing() throws {
        let route = try #require(EngineRoutes.route(id: "beech-hills"))
        let size = CGSize(width: 345, height: 300), style = RideMinimap.Style.companion
        for distance in stride(from: 0.0, to: route.lengthM, by: 750) {
            let frame = MinimapFrame.nearby(route: route, distance: distance, style: style, size: size)
            #expect(abs(frame.metresPerPoint * size.width - style.nearbySpanM) < 0.001)
            // The rider and the road the look-ahead reaches both show, the rider off-centre towards what's been ridden.
            let here = route.position(at: distance), ahead = route.position(at: distance + style.lookAheadM)
            #expect(frame.contains(frame.point(here.x, here.y), inset: 20))
            #expect(frame.contains(frame.point(ahead.x, ahead.y), inset: 20))
            // The 5 × 5 tiles round the centre cover the whole view.
            #expect(style.nearbySpanM / 2 < MinimapTiles.sizeM * (Double(style.tileRing) + 0.5))
        }
        // The HUD's stays centred on the rider.
        let here = route.position(at: 1200), hud = MinimapFrame.nearby(route: route, distance: 1200, style: .hud, size: size)
        #expect(abs(hud.centerX - here.x) < 0.001 && abs(hud.centerY - here.y) < 0.001)
        // The marks run nearest first, and come round again on a loop.
        let marks = RideMinimap(route: route, distance: 1200, style: style).upcomingMarks
        #expect(!marks.isEmpty && marks.map(\.metresAhead) == marks.map(\.metresAhead).sorted())
        #expect(marks.allSatisfy { $0.metresAhead >= -50 && $0.metresAhead < route.lengthM })
        #expect(marks.count == route.segments.count + route.climbs.filter { climb in
            !route.segments.contains { $0.segment.kind == .climb && abs($0.startM - climb.startM) < 300 }
        }.count)
    }

    @Test func theFlatViewsMapLooksUpTheRoadAtItsCardsScaleAndStaysSharp() throws {
        let route = try #require(EngineRoutes.route(id: "polder-classic"))
        let style = RideMinimap.Style.flat
        for size in [CGSize(width: 900, height: 480), CGSize(width: 1700, height: 700)] {
            let map = RideMinimap(route: route, distance: 3000, pack: [2980, 3010, 3040, 2900], style: style)
            let frame = map.mapFrame(in: size)
            // The companion's 3.5 km on a card up to 1400 pt wide, then 2.5 m a point, looking as far ahead for its width.
            let span = frame.metresPerPoint * size.width
            #expect(abs(span - max(3_500, 2.5 * size.width)) < 0.001)
            let here = route.position(at: 3000), ahead = route.position(at: 3000 + style.lookAheadM * span / style.nearbySpanM)
            #expect(frame.contains(frame.point(here.x, here.y), inset: 20) && frame.contains(frame.point(ahead.x, ahead.y), inset: 20))
            // The ground's tiles cover the card at no coarser than a pixel a point, both zooms.
            for zoom in MinimapFrame.Zoom.allCases {
                var zoomed = map
                zoomed.zoom = zoom
                let zoomedFrame = zoomed.mapFrame(in: size), keys = zoomed.groundTiles(for: zoomedFrame)
                #expect(keys.allSatisfy { $0.metresPerPixel <= max(MinimapTiles.scales[0], zoomedFrame.metresPerPoint) })
                for corner in [(0.0, 0.0), (size.width, 0), (0, size.height), (size.width, size.height)] {
                    let x = zoomedFrame.centerX + (corner.0 - size.width / 2) * zoomedFrame.metresPerPoint
                    let y = zoomedFrame.centerY - (corner.1 - size.height / 2) * zoomedFrame.metresPerPoint
                    #expect(keys.contains { Double($0.x) * 1000 <= x && x <= Double($0.x + 1) * 1000 && Double($0.y) * 1000 <= y
                        && y <= Double($0.y + 1) * 1000 }, "\(zoom) \(size): the corner at \(x), \(y) is covered")
                }
            }
        }
        // The companion's keeps its 5 m tiles round the centre; the HUD's clean map has none.
        let companion = RideMinimap(route: route, distance: 3000, style: .companion)
        #expect(companion.groundTiles(for: companion.mapFrame(in: size)).count == 25)
        #expect(companion.groundTiles(for: companion.mapFrame(in: size)).allSatisfy { $0.metresPerPixel == MinimapTiles.metresPerPixel })
        MinimapBackdrop.prepare()
        let card = CGSize(width: 900, height: 480)
        let map = RideMinimap(route: route, distance: 3000, pack: [2980, 3010, 3040, 2900], style: style)
        map.prepareGround(size: card)
        try render("ride-minimap-flat", map.frame(width: card.width, height: card.height), CGSize(width: card.width + 32, height: card.height + 32))
    }

    @Test func theHUDsMapIsTheIslandsShapeWithoutItsTiles() throws {
        let route = try #require(EngineRoutes.route(id: "three-walls"))
        let hud = RideMinimap(route: route, distance: 2400)
        #expect(RideMinimap.Style.hud.clean && !RideMinimap.Style.companion.clean && !RideMinimap.Style.flat.clean)
        let tiles = hud.groundTiles(for: hud.mapFrame(in: size))
        #expect(tiles.count == 25 && tiles.allSatisfy(\.clean), "Nearby's clean tiles, none painted in the biomes")
        #expect(RideMinimap(route: route, distance: 2400, zoom: .route).groundTiles(for: hud.mapFrame(in: size)).isEmpty)
        let frame = hud.mapFrame(in: size)
        #expect(abs(frame.metresPerPoint * size.width - RideMinimap.Style.hudNearbySpanM) < 0.001)
        // A clean tile is white land with water pale blue: never the painted fields' greens.
        let here = route.position(at: 2400)
        let tile = try #require(MinimapTiles.paint(MinimapTiles.Key(x: Int(floor(here.x / 1000)), y: Int(floor(here.y / 1000)),
                                                                     clean: true), MinimapBackdrop.Palette()))
        let pixels = try #require(tile.dataProvider?.data as Data?)
        #expect(stride(from: 0, to: pixels.count, by: 4).allSatisfy { pixels[$0 + 2] >= pixels[$0 + 1] && pixels[$0 + 3] == 255 })
        MinimapBackdrop.prepare()
        let shape = try #require(MinimapBackdrop.shape)
        #expect(shape.width == MinimapBackdrop.image?.width && shape.height == MinimapBackdrop.image?.height)
        // The open sea past the islands is clear, so the panel's pale sea shows through.
        let data = try #require(shape.dataProvider?.data as Data?)
        #expect(data[3] == 0, "the top-left corner is sea")
        #expect(stride(from: 3, to: data.count, by: 4).contains { data[$0] == 255 }, "and there's land")
        let card = RideMinimapChrome(zoom: .constant(.route), collapsed: .constant(false)) {
            RideMinimap(route: route, distance: 2400, zoom: .route, pack: [2380, 2410, 2440], rivals: [2440])
        }
        try render("ride-minimap-hud", card, CGSize(width: 300, height: 300))
        let hereNow = route.position(at: 2400)
        MinimapTiles.prepare(MinimapTiles.around(x: hereNow.x, y: hereNow.y, ring: 2).map { MinimapTiles.Key(x: $0.x, y: $0.y, clean: true) })
        let nearby = RideMinimapChrome(zoom: .constant(.nearby), collapsed: .constant(false)) {
            RideMinimap(route: route, distance: 2400, pack: [2380, 2410, 2440])
        }
        try render("ride-minimap-hud-nearby", nearby, CGSize(width: 300, height: 300))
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
