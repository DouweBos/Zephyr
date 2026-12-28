import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The island's life in the tiles, and recordings of it for Zephyr World to replay (`life-*.zwl.gz` beside the others in
/// `build/snapshots/world-godot/`): a summit crowd close up and its runner, a sprint finish, a village, grazing cows, the harbour, a mill.
@MainActor
@Suite(.serialized)
struct LifeRecordingTests {
    /// world/scripts/life/life.gd keys its models by these raw values.
    @Test func lifeKindsKeepTheRawValuesZephyrWorldReads() {
        let kinds: [SceneryKind] = [.boat, .quay, .fan, .cow, .sheep, .sailboat, .flag, .bunting, .sails, .horse]
        #expect(kinds.map(\.rawValue) == [26, 31, 37, 38, 39, 40, 41, 42, 43, 44])
    }

    @Test func tilesCarryTheLifeWorldLifePlaces() throws {
        let route = try #require(RouteLibrary.route(id: "ventoux-bedoin"))
        let top = try #require(route.segments.first { $0.segment.kind == .climb })
        let here = route.position(at: top.endM)
        let key = TileKey(level: 0, x: Int(floor(here.x / 256)), y: Int(floor(here.y / 256)))
        let fans = TerrainTiles.build(key).scenery.instances.filter { $0.kind == .fan }
        let placed = WorldLife.spots(minX: key.minX, minY: key.minY, size: key.size, animals: true).filter { $0.kind == .fan }
        #expect(!fans.isEmpty)
        #expect(fans.count == placed.count)
    }

    @Test func millsCarryTheirSailsApart() {
        let mills = Landmark.aeolia.filter { $0.kind == .windmill }
        let sails = mills.reduce(0) { count, mark in
            let key = TileKey(level: 0, x: Int(floor(mark.x / 256)), y: Int(floor(mark.y / 256)))
            return count + (count == 0 ? TerrainTiles.build(key).scenery.instances.filter { $0.kind == .sails }.count : 0)
        }
        #expect(sails > 0)
    }

    @Test(.enabled(if: WorldLinkTests.recordsWorld)) func recordings() throws {
        let climb = try #require(RouteLibrary.route(id: "ventoux-bedoin"))
        let top = try #require(climb.segments.first { $0.segment.kind == .climb })
        try summit(climb, top: top.endM)
        let crit = try #require(RouteLibrary.route(id: "harbour-crit"))
        if let sprint = crit.segments.first(where: { $0.segment.kind == .sprint }) {
            try record(crit, at: sprint.endM - 60, name: "life-sprint", camera: .chase)
        }
        let harbour = try #require(RouteLibrary.route(id: "harbour-loop"))
        if let boat = Landmark.aeolia.first(where: { $0.kind == .boat }), let at = closest(harbour, x: boat.x, y: boat.y) {
            try record(harbour, at: at, name: "life-harbour", camera: .high, look: look(at: (boat.x, boat.y), lift: 2, back: 26, up: 7))
        }
        if let group = WorldLife.aeolia.first(where: { $0.kind == .bunting }), let at = closest(harbour, x: group.x, y: group.y) {
            let street = look(at: (group.x, group.y), lift: 3, back: 30, up: 3, from: group.heading + .pi)
            try record(harbour, at: at, name: "life-village", camera: .chase, look: street)
        }
        if let boat = Landmark.aeolia.first(where: { $0.kind == .boat }), let at = closest(harbour, x: boat.x, y: boat.y) {
            try record(harbour, at: at, name: "life-gulls", camera: .high, look: look(at: (boat.x, boat.y), lift: 13, back: 38, up: 3))
        }
        let polder = try #require(RouteLibrary.route(id: "polder-loop"))
        let field = polder.position(at: 3000)
        let meadow = (field.x + sin(field.heading) * 40, field.y - cos(field.heading) * 40)
        try record(polder, at: 3000, name: "life-flock", camera: .chase, look: look(at: meadow, lift: 9, back: 22, up: 3))
        for kind in [LifeSpot.Kind.cow, .sheep, .horse] {
            if let (at, animal) = nearest(polder, to: kind, within: 90) {
                try record(polder, at: at, name: "life-\(kind)", camera: .high, look: look(at: (animal.x, animal.y), lift: 0.8, back: 11, up: 2.6))
            }
        }
        let mills = try #require(RouteLibrary.route(id: "windmill-run"))
        if let mill = Landmark.aeolia.first(where: { $0.kind == .windmill }), let at = closest(mills, x: mill.x, y: mill.y) {
            try record(mills, at: at, name: "life-mill", camera: .chase, look: look(at: (mill.x, mill.y), lift: 16, back: 70, up: 6))
        }
        if let boat = WorldLife.aeolia.first(where: { $0.kind == .sailboat }) {
            try record(harbour, at: 200, name: "life-sailboat", camera: .high, look: look(at: (boat.x, boat.y), lift: 5, back: 38, up: 6))
        }
        let alpe = try #require(RouteLibrary.route(id: "alpe-dhuez"))
        if let fan = WorldLife.aeolia.filter({ $0.kind == .fan && $0.crowd == 0 && WorldMap.aeolia.island(x: $0.x, y: $0.y)?.id == "alpe-dhuez" })
            .dropFirst(60).first, let at = closest(alpe, x: fan.x, y: fan.y) {
            try record(alpe, at: at - 25, name: "life-alpe", camera: .chase, look: look(at: (fan.x, fan.y), lift: 1, back: 30, up: 14))
        }
    }

    /// Ventoux's top from the rider's wheel, a front row close up, and its runner setting off beside the rider.
    private func summit(_ climb: Route, top topM: Double) throws {
        try record(climb, at: topM - 35, name: "life-summit", camera: .chase)
        let ventoux = WorldLife.aeolia.filter {
            $0.kind == .fan && WorldMap.aeolia.island(x: $0.x, y: $0.y)?.id == "ventoux-bedoin"
        }
        // On the way up: the route comes back down past them.
        let up = (topM - 400)...topM
        if let fan = ventoux.first(where: { $0.crowd > 0.9 && $0.pose == .film }), let at = closest(climb, x: fan.x, y: fan.y, in: up) {
            let row = look(at: (fan.x, fan.y), lift: 1.3, back: 4.5, up: 1.7, from: fan.heading + 0.35)
            try record(climb, at: at - 40, name: "life-fans", camera: .chase, look: row)
        }
        if let runner = ventoux.first(where: { $0.pose == .run }), let at = closest(climb, x: runner.x, y: runner.y, in: up) {
            let ahead = (runner.x + cos(runner.heading) * 5, runner.y + sin(runner.heading) * 5)
            try record(climb, at: at + 3, name: "life-runner", camera: .chase,
                       look: look(at: ahead, lift: 1.1, back: 7, up: 1.8, from: runner.heading + 1.0))
        }
    }

    /// A still's camera for Zephyr World (`--life-look`): `back` metres off a spot (south-west, or `from` an angle), `up` above it,
    /// looking at it `lift` metres up; in Zephyr World's frame (x, height, -y).
    private func look(at spot: (x: Double, y: Double), lift: Double, back: Double, up: Double, from angle: Double = -3 * .pi / 4) -> String {
        let ground = WorldMap.aeolia.height(x: spot.x, y: spot.y)
        let at = [spot.x, max(ground, 0) + lift, -spot.y]
        let from = [spot.x + cos(angle) * back, max(ground, 0) + up, -(spot.y + sin(angle) * back)]
        return (from + at).map { String(format: "%.2f", $0) }.joined(separator: ",")
    }

    /// Route metres where an animal of `kind` grazes within `within` metres of the road, and the animal.
    private func nearest(_ route: Route, to kind: LifeSpot.Kind, within: Double) -> (Double, LifeSpot)? {
        for d in stride(from: 200.0, to: route.lengthM, by: 100) {
            let p = route.position(at: d)
            let spots = WorldLife.spots(minX: p.x - within, minY: p.y - within, size: within * 2, animals: true)
            if let animal = spots.first(where: { $0.kind == kind && $0.variant % 4 < 2 }) { return (d, animal) }
        }
        return nil
    }

    private func closest(_ route: Route, x: Double, y: Double, in range: ClosedRange<Double>? = nil) -> Double? {
        let span = range ?? 0...route.lengthM
        return stride(from: span.lowerBound, to: span.upperBound, by: 2).min { a, b in
            let p = route.position(at: a), q = route.position(at: b)
            return hypot(p.x - x, p.y - y) < hypot(q.x - x, q.y - y)
        }
    }

    private func record(_ route: Route, at distance: Double, name: String, camera: WorldScene.CameraMode, look: String? = nil) throws {
        // TEST_RUNNER_LIFE_RECORDINGS=harbour,cow records only those: each recording is a few hundred MB.
        if let only = ProcessInfo.processInfo.environment["LIFE_RECORDINGS"]?.split(separator: ","),
           !only.contains(where: { "life-\($0)" == name }) { return }
        let scene = WorldScene()
        scene.cameraMode = camera
        scene.update(route: route, distance: distance, cadence: 85, speed: 8, dt: 1)
        var data = WorldLink.hello()
        WorldLink.models.forEach { data += $0 }
        data += WorldLink.landCover()
        for (k, rider) in scene.riders.enumerated() { data += WorldLink.rider(k, rider) }
        let here = route.position(at: distance)
        for key in TileKey.wanted(around: here.x, here.y).sorted(by: { $0.level > $1.level }) {
            data += WorldLink.tile(TerrainTiles.build(key))
        }
        data += WorldLink.frame(scene.linkFrame)
        try WorldLinkTests.save(data, name: name)
        if let look { try look.write(to: WorldLinkTests.folder.appendingPathComponent("\(name).look"), atomically: true, encoding: .utf8) }
    }
}
