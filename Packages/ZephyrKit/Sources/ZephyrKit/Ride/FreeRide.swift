import Foundation

/// A free ride: an open road that grows at each junction the way the rider chose to turn.
nonisolated public struct FreeRide: Hashable, Sendable {
  public private(set) var traversals: [Traversal]
  public private(set) var route: Route
  /// The turn taken at the next junction; changeable until the rider gets there.
  public var turn: Turn = .straight

  public static let routeID = "free-ride"
  /// Roads are added this far before the rider reaches the end of the known road.
  public static let lookaheadM = 400.0

  public init(start: Traversal, world: WorldMap = .aeolia) {
    traversals = [start]
    route = world.route(id: Self.routeID, name: "Free ride", style: .hills, through: [start], isLoop: false)
    route.traversals = traversals
  }

  /// The road a free ride had taken when its checkpoint was written, to resume it at the same place.
  public init(traversals: [Traversal], world: WorldMap = .aeolia) {
    self.init(start: traversals.first ?? Traversal(road: world.roads[0].id, forward: true), world: world)
    guard traversals.count > 1 else { return }
    self.traversals = traversals
    route = world.route(id: Self.routeID, name: "Free ride", style: .hills, through: traversals, isLoop: false)
    route.traversals = traversals
  }

  /// Where the road ahead ends, so the HUD can count down to the junction.
  public func metresToJunction(from distanceM: Double) -> Double { route.lengthM - distanceM }

  /// The junction coming up.
  public func nextJunction(world: WorldMap = .aeolia) -> Junction? {
    traversals.last.flatMap { world.junction(world.end(of: $0)) }
  }

  /// Adds the next road once the rider is within `lookaheadM` of the junction. Returns whether the road grew.
  @discardableResult
  public mutating func extendIfNeeded(at distanceM: Double, world: WorldMap = .aeolia) -> Bool {
    guard let last = traversals.last, route.lengthM - distanceM < Self.lookaheadM else { return false }
    traversals.append(world.next(after: last, turn: turn))
    turn = .straight
    route = world.route(id: Self.routeID, name: "Free ride", style: .hills, through: traversals, isLoop: false)
    route.traversals = traversals
    return true
  }
}
