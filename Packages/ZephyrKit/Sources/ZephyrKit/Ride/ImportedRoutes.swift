import Foundation
import Synchronization

/// Imported GPX routes as rides: a loop round and round, anything else out to its end and back, so every lap is the
/// whole route, as the classic climbs ride.
nonisolated public enum ImportedRoutes {
  /// The imported routes in the world, in the order they were moored.
  public static func all(in world: WorldMap = .aeolia) -> [Route] {
    memo.value(for: world) { world in world.islands.filter(\.climb.isImported).compactMap { route(for: $0, world: world) } }
  }

  private static let memo = WorldMemo<[Route]>()

  static func route(for island: ClimbIsland, world: WorldMap) -> Route? {
    guard let road = world.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { return nil }
    let traversals = island.climb.isLoop
      ? [Traversal(road: road.id, forward: true)]
      : [Traversal(road: road.id, forward: true), Traversal(road: road.id, forward: false)]
    var route = world.route(id: island.id, name: island.climb.name, style: style(road), through: traversals, isLoop: true)
    route.traversals = traversals
    return route
  }

  /// By climbing per kilometre: flats under 5 m, hills under 15 m, alpine above.
  static func style(_ road: Road) -> RouteStyle {
    let s = road.samples
    let gain = zip(s, s.dropFirst()).reduce(0) { $0 + max(0, $1.1.elevationM - $1.0.elevationM) }
    let perKm = gain / max(0.1, road.lengthM / 1000)
    return perKm < 5 ? .flats : perKm < 15 ? .hills : .alpine
  }

  /// The island an imported route rides on.
  public static func island(for route: Route, world: WorldMap = .aeolia) -> ClimbIsland? {
    world.islands.first { $0.id == route.id && $0.climb.isImported }
  }
}

/// A value worked out once per world and kept until the world is rebuilt with other imported routes.
nonisolated public final class WorldMemo<Value: Sendable>: Sendable {
  private let state = Mutex<(world: WorldMap, value: Value)?>(nil)

  public init() {}

  public func value(for world: WorldMap, build: (WorldMap) -> Value) -> Value {
    if let kept = state.withLock({ $0 }), kept.world === world { return kept.value }
    let value = build(world)
    state.withLock { $0 = (world, value) }
    return value
  }
}
