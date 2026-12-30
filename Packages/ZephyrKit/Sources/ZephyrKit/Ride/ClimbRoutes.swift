import Foundation

/// The classic climbs as routes: from the bridgehead on Aeolia, over the bridge, up the climb, then back down and
/// home, so every lap is the whole climb. The routes come from the engine's library (`RouteBook.classics`).
nonisolated public enum ClimbRoutes {
  /// The island a classic-climb route rides to.
  public static func island(for route: Route, world: WorldMap = .aeolia) -> ClimbIsland? {
    world.islands.first { $0.id == route.id }
  }
}
