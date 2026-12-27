import Foundation

/// The classic climbs as routes: from the bridgehead on Aeolia, over the bridge, up the climb, then back down and
/// home, so every lap is the whole climb.
nonisolated public enum ClimbRoutes {
  public static let all: [Route] = WorldMap.aeolia.islands.compactMap { route(for: $0) }

  static func route(for island: ClimbIsland, world: WorldMap = .aeolia) -> Route? {
    guard let bridge = world.roads.first(where: { $0.from == island.bridgehead && $0.to == island.footJunction }),
          let climb = world.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction })
    else { return nil }
    let traversals = [Traversal(road: bridge.id, forward: true), Traversal(road: climb.id, forward: true),
                      Traversal(road: climb.id, forward: false), Traversal(road: bridge.id, forward: false)]
    var route = world.route(id: island.id, name: island.climb.name, style: .classic, through: traversals, isLoop: true)
    route.traversals = traversals
    return route
  }

  /// The island a classic-climb route rides to.
  public static func island(for route: Route, world: WorldMap = .aeolia) -> ClimbIsland? {
    world.islands.first { $0.id == route.id }
  }
}
