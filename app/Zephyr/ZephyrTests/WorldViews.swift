import Foundation
import ZephyrKit
@testable import Zephyr

/// Places round the island to record Zephyr World at: the road, the coast and the classic climbs, with a camera each.
enum WorldViews {
    struct View {
        let name: String, route: String, distance: Double, camera: WorldScene.CameraMode
        init(_ name: String, _ route: String, _ distance: Double, _ camera: WorldScene.CameraMode) {
            self.name = name
            self.route = route
            self.distance = distance
            self.camera = camera
        }
    }

    static let views: [View] = [
        View("polder", "polder-loop", 3000, .chase),
        View("hills", "beech-hills", 6000, .chase),
        View("alpine-switchbacks", "col-du-vent", 9500, .high),
        View("alpine-climb", "col-du-vent", 11_000, .chase),
        View("coast", "lighthouse-loop", 9000, .chase),
        View("village", "harbour-loop", 200, .side),
        View("hairpin", "col-du-vent", 9500, .chase),
        View("cobbles", "polder-classic", 2000, .chase),
        View("bricks", "polder-classic", 100, .chase),
        View("boardwalk", "polder-classic", 19_000, .chase),
        View("gravel", "pinewood-gravel", 7000, .chase),
        View("gravel-side", "pinewood-gravel", 7000, .side),
        View("harbour", "harbour-crit", 500, .chase),
        View("fort-street", "harbour-crit", 1500, .chase),
        View("chapel-wall", "chapel-circuit", 2300, .chase),
        View("vine-lane", "vineyard-lanes", 4000, .chase),
        View("beacon", "beacon-loop", 3400, .chase),
        View("north-bay", "the-long-road", 400, .chase),
        View("polder-corner", "polder-loop", 8300, .high),
        View("belfry", "three-walls", 9100, .chase),
        View("market-hall", "valley-circuit", 6080, .chase),
        View("chapel", "three-walls", 11_800, .chase),
        View("beacon-tower", "ridgeway", 12_120, .chase),
        View("fort", "harbour-crit", 2450, .chase),
        View("refuge", "high-passes", 8900, .chase),
        View("sprint", "harbour-crit", 560, .chase),
        View("seven-mills", "mills-and-marsh", 7000, .chase),
        View("windmill-corner", "polder-loop", 11_700, .chase),
        View("polder-path", "polder-ring", 4000, .chase),
        View("north-bay-street", "the-long-road", 120, .side),
        View("sprint-board", "harbour-crit", 680, .chase),
        View("mills-sprint", "polder-loop", 9550, .chase),
        View("climb-arch", "beacon-loop", 2450, .chase),
        View("climb-finish", "beacon-loop", 4850, .chase),
        View("lake", "beacon-loop", 11_000, .chase),
        View("river-bridge", "pinewood-gravel", 20_100, .chase),
        View("dunes", "north-coast", 11_700, .chase),
        View("col-north-traverse", "the-long-road", 3000, .chase),
        View("col-east", "high-passes", 11_900, .high),
        View("vent-shoulder", "high-passes", 15_000, .chase),
        View("quay", "harbour-crit", 600, .high),
        View("promenade-side", "harbour-crit", 700, .side),
        View("aeolia-77", "tour-of-aeolia", 77_000, .chase),
        View("newland-polder", "newland-ring", 5500, .chase),
        View("west-dyke", "newland-ring", 8500, .high),
        View("cove", "outer-dyke", 12_700, .chase),
        View("west-hook", "outer-dyke", 14_250, .side),
        View("gull-head-hairpins", "gull-head", 7350, .high),
        View("gull-head-top", "gull-head", 9650, .chase),
        View("seal-bay", "gull-head", 13_500, .chase),
        View("isle-hill", "old-isle", 10_480, .chase),
        View("high-dunes", "old-isle", 17_600, .chase),
        View("cliff-top", "tern-isle", 12_000, .chase),
        View("tern-causeway", "tern-isle", 17_500, .chase),
        View("isle-mere", "tern-isle", 31_500, .chase),
        View("rider-eye", "beech-hills", 6000, .firstPerson),
        View("roadside", "beech-hills", 6000, .roadside),
        View("drone", "beech-hills", 6000, .drone),
        View("rider-eye-village", "harbour-loop", 200, .firstPerson),
        View("roadside-village", "harbour-loop", 200, .roadside)
    ] + climbViews

    /// The classic climbs: their bridges, feet, hairpins and tops, by kilometres up the climb (negative: on the bridge).
    static let climbViews: [View] = [
        View("ventoux-bridgehead", "ventoux-bedoin", 400, .chase),
        View("ventoux-viaduct", "ventoux-bedoin", up("ventoux-bedoin", -3), .high),
        View("ventoux-foot", "ventoux-bedoin", up("ventoux-bedoin", 0.5), .chase),
        View("ventoux-forest", "ventoux-bedoin", up("ventoux-bedoin", 10), .chase),
        View("ventoux-summit", "ventoux-bedoin", up("ventoux-bedoin", 21.2), .chase),
        View("alpe-bridge", "alpe-dhuez", up("alpe-dhuez", -3.5), .high),
        View("alpe-hairpins", "alpe-dhuez", up("alpe-dhuez", 4), .high),
        View("stelvio-bridge", "stelvio-prato", up("stelvio-prato", -2.5), .high),
        View("stelvio-hairpins", "stelvio-prato", up("stelvio-prato", 21.5), .high),
        View("stelvio-top", "stelvio-prato", up("stelvio-prato", 24.8), .chase),
        View("koppenberg-causeway", "koppenberg", up("koppenberg", -2), .chase),
        View("koppenberg-cobbles", "koppenberg", up("koppenberg", 1.4), .chase),
        View("ventoux-kilometre", "ventoux-bedoin", up("ventoux-bedoin", 11.56), .chase),
        View("ventoux-chalet", "ventoux-bedoin", up("ventoux-bedoin", 15.6), .chase),
        View("ventoux-moonscape", "ventoux-bedoin", up("ventoux-bedoin", 18.5), .chase),
        View("ventoux-top", "ventoux-bedoin", up("ventoux-bedoin", 21.5), .chase),
        View("ventoux-bedoin-terrace", "ventoux-bedoin", up("ventoux-bedoin", 0.1), .chase),
        View("alpe-foot", "alpe-dhuez", up("alpe-dhuez", 0.3), .chase),
        View("alpe-hairpin-sign", "alpe-dhuez", up("alpe-dhuez", 1.095), .chase),
        View("alpe-la-garde", "alpe-dhuez", up("alpe-dhuez", 3.36), .chase),
        View("alpe-huez", "alpe-dhuez", up("alpe-dhuez", 9.25), .chase),
        View("alpe-chapel", "alpe-dhuez", up("alpe-dhuez", 3.47), .high),
        View("alpe-top", "alpe-dhuez", up("alpe-dhuez", 13.2), .chase),
        View("stelvio-foot", "stelvio-prato", up("stelvio-prato", 0.5), .chase),
        View("stelvio-snow", "stelvio-prato", up("stelvio-prato", 23.6), .high),
        View("stelvio-glacier", "stelvio-prato", up("stelvio-prato", 25.59), .chase),
        View("koppenberg-lane", "koppenberg", up("koppenberg", 0.6), .chase),
        View("koppenberg-steep", "koppenberg", up("koppenberg", 1.25), .chase),
        View("alpe-drone", "alpe-dhuez", up("alpe-dhuez", 4), .drone)
    ]

    /// Route metres `km` up a classic climb's road from its foot (negative: back toward the bridgehead), where its route
    /// first passes that point of the road.
    static func up(_ id: String, _ km: Double) -> Double {
        let map = WorldMap.aeolia
        guard let island = map.islands.first(where: { $0.id == id }), let route = RouteLibrary.route(id: id),
              let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { return 0 }
        let target = road.samples[min(road.samples.count - 1, Int(max(0, km) * 1000 / Route.spacing))]
        let reached = route.points.first { hypot($0.x - target.x, $0.y - target.y) < 15 }?.distanceM ?? 0
        return reached + min(0, km) * 1000
    }
}
