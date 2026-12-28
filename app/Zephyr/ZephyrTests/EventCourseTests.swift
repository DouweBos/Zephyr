import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// An event's start and finish in Zephyr World: the arches, lines and pen sent over WorldLink, and recordings of the
/// pen and a summit finish for `world/tools/render-recordings.sh event-*`.
@MainActor
struct EventCourseTests {
    // swiftlint:disable large_tuple
    /// A race as the app joins it: you in the pen behind the route's start.
    private func race(_ routeID: String, finish: RideEvent.Finish? = nil) throws -> (RideEvent, Route, GroupRide) {
        let route = try #require(RouteLibrary.route(id: routeID))
        let event = RideEvent(id: "course", kind: .race, name: finish == .summit ? "Summit Showdown" : "Harbour Crit City", start: .now,
                              routeID: routeID, laps: finish == .summit ? 1 : 2, fieldSize: 24, finish: finish)
        let pen = GroupRide.penAheadM(count: event.fieldSize)
        return (event, route, GroupRide(event: event, route: route, yourKg: 72, yourFTP: 230, at: -pen, seed: 7))
    }
    // swiftlint:enable large_tuple

    @Test func aLoopRaceSharesOneArchAndLinesItsPenWithBarriers() throws {
        let (_, route, group) = try race("harbour-crit")
        let course = EventCourse(run: try #require(group.run), route: route, riders: group.riders.count)
        #expect(course.placed.filter { $0.piece == .startFinish }.count == 1)
        #expect(!course.placed.contains { $0.piece == .start || $0.piece == .finish })
        // Barriers down both verges behind the line, as deep as the field's rows.
        let barriers = course.placed.filter { $0.piece == .barrier }
        #expect(barriers.count >= 12)
        // The line is at the route's start, the whole field behind it.
        #expect(group.run?.startM == 0)
        #expect(group.riders.allSatisfy { $0.distance < 0 })
        // Each stands off the road, near the line, even round the corner the crit starts on.
        let start = route.position(at: 0)
        for barrier in barriers {
            let p = barrier.transform.columns.3
            #expect(hypot(Double(p.x) - start.x, Double(-p.z) - start.y) < 40)
            for metres in stride(from: -40.0, through: 10, by: 1) {
                let road = route.position(at: metres)
                #expect(hypot(Double(p.x) - road.x, Double(-p.z) - road.y) >= route.halfWidth(at: metres))
            }
        }
    }

    @Test func aSummitFinishHasItsOwnArchAtTheTop() throws {
        let (event, route, group) = try race("alpe-dhuez", finish: .summit)
        let course = EventCourse(run: try #require(group.run), route: route, riders: group.riders.count)
        let finish = try #require(course.placed.first { $0.piece == .finish })
        #expect(course.placed.contains { $0.piece == .start })
        let top = route.position(at: event.distanceM)
        #expect(abs(Double(finish.transform.columns.3.y) - top.elevationM) < 0.5)
        // The message: type, length, name, count, then piece, half-width and transform each.
        let data = WorldLink.course(course)
        #expect(data[0] == WorldLink.Message.course.rawValue)
        #expect(data.count == 5 + 1 + course.name.utf8.count + 4 + course.placed.count * (1 + 4 + 48))
    }

    @Test func theSceneSendsTheCourseOnceItsGroupIsAnEvent() throws {
        let (_, route, group) = try race("harbour-crit")
        let scene = WorldScene()
        scene.update(route: route, distance: group.you.distance, cadence: 0, speed: 0, group: group, dt: 1)
        #expect(scene.course?.name == "Harbour Crit City")
        let free = WorldScene()
        free.update(route: route, distance: 0, cadence: 0, speed: 0, dt: 1)
        #expect(free.course == nil)
    }

    /// In the pen behind the arch, and just short of the Alpe's summit arch.
    @Test(.enabled(if: WorldLinkTests.recordsWorld)) func courseRecordings() throws {
        let (_, crit, pen) = try race("harbour-crit")
        try record(crit, group: pen, at: nil, name: "event-pen", camera: .high)
        let (event, alpe, summit) = try race("alpe-dhuez", finish: .summit)
        try record(alpe, group: summit, at: event.distanceM - 25, name: "event-summit", camera: .chase)
    }

    /// The pen as the race lines up; with `distance`, riding alone further on with the course still standing.
    private func record(_ route: Route, group: GroupRide, at distance: Double?, name: String, camera: WorldScene.CameraMode) throws {
        let scene = WorldScene()
        scene.cameraMode = camera
        scene.update(route: route, distance: group.you.distance, cadence: 0, speed: 0, group: group, dt: 1)
        if let distance { scene.update(route: route, distance: distance, cadence: 85, speed: 4, dt: 1) }
        let distance = distance ?? group.you.distance
        var data = WorldLink.hello()
        WorldLink.models.forEach { data += $0 }
        data += WorldLink.landCover()
        for (k, rider) in scene.riders.enumerated() { data += WorldLink.rider(k, rider) }
        let here = route.position(at: distance)
        for key in TileKey.wanted(around: here.x, here.y).sorted(by: { $0.level > $1.level }) {
            data += WorldLink.tile(TerrainTiles.build(key))
        }
        if let course = scene.course { data += WorldLink.course(course) }
        data += WorldLink.frame(scene.linkFrame)
        try WorldLinkTests.save(data, name: name)
    }
}
