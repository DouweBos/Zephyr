import Foundation

/// Where a free ride stopped: the road it was on, which way, and how far along, so the next one carries on from there.
nonisolated public struct FreeRideSpot: Hashable, Sendable, Codable {
  public let traversal: Traversal
  public let metres: Double

  public init(traversal: Traversal, metres: Double) {
    self.traversal = traversal
    self.metres = max(0, metres)
  }

  /// Market Square, heading up Market Lane along the brook towards the Downs: where free rides start by default.
  public static func marketSquare(world: WorldMap = .aeolia) -> FreeRideSpot {
    let road = world.roads.first { $0.name == "Market Lane" } ?? world.roads[0]
    return FreeRideSpot(traversal: Traversal(road: road.id, forward: road.from == "market"), metres: 0)
  }

  public func roadName(world: WorldMap = .aeolia) -> String? {
    world.roads.indices.contains(traversal.road) ? world.roads[traversal.road].name : nil
  }

  /// A free ride from here, and how far along its first road the rider starts.
  public func freeRide(world: WorldMap = .aeolia) -> (ride: FreeRide, startM: Double) {
    let ride = FreeRide(start: traversal, world: world)
    // Never on the junction itself, so the first turn can still be chosen.
    return (ride, min(metres, max(0, ride.route.lengthM - FreeRide.lookaheadM - 50)))
  }
}

extension FreeRide {
  /// Where on the island the rider is, `distanceM` into this free ride.
  public func spot(at distanceM: Double) -> FreeRideSpot {
    let passed = route.junctionsM.filter { $0 <= distanceM }
    let index = min(passed.count, traversals.count - 1)
    return FreeRideSpot(traversal: traversals[index], metres: distanceM - (index == 0 ? 0 : route.junctionsM[index - 1]))
  }
}
