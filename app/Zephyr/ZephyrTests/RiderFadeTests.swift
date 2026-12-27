import RealityKit
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RiderFadeTests {
    @Test func ridersFadeAsTheCameraNears() {
        #expect(Pack.opacity(atCameraDistance: 1.2) == 0)
        #expect(Pack.opacity(atCameraDistance: 2.0) > 0.4 && Pack.opacity(atCameraDistance: 2.0) < 0.6)
        #expect(Pack.opacity(atCameraDistance: 3.0) == 1)
    }

    @Test func aRiderBetweenTheChaseCameraAndYoursFadesButYoursNever() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let distance = 3000.0
        let probe = GroupRide(yourKg: 72, yourFTP: 250, at: 0)
        let wheel = try #require(probe.bots.filter { $0.role == .group && $0.isOnRoad }.min { abs($0.lane - GroupRide.yourLane) < abs($1.lane - GroupRide.yourLane) })
        let index = try #require(probe.bots.firstIndex(of: wheel)) - probe.bots.startIndex
        let group = GroupRide(yourKg: 72, yourFTP: 250, at: distance - 1.4 - wheel.distance)
        let scene = WorldScene()
        scene.update(route: route, distance: distance, cadence: 85, speed: 8, group: group, dt: 1)
        let opacity = { (avatar: RiderAvatar) in avatar.root.components[OpacityComponent.self]?.opacity ?? 1 }
        #expect(opacity(scene.pack.riders[index].avatar) < 0.5)
        #expect(opacity(scene.avatar) == 1)
        let whole = scene.pack.riders.indices.filter { $0 != index }.map { opacity(scene.pack.riders[$0].avatar) }
        #expect(whole.contains(1))
    }
}
