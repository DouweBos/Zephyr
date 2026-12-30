import Foundation
import ZephyrKit
@testable import Zephyr

/// Points on the classic climbs, for tests that pose riders there.
enum WorldViews {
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
