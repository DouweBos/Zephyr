import Foundation

/// Zephyr Ride's named routes: loops through Aeolia's junctions. Built on the device, so the big screen works offline.
nonisolated public enum RouteLibrary {
  struct Plan {
    let id: String
    let name: String
    let style: RouteStyle
    let stops: [String]
  }

  static let plans: [Plan] = [
    // Dead flat, for recovery and endurance: no climb anywhere.
    Plan(id: "polder-ring", name: "Polder Ring", style: .flats, stops: ["polder-cross", "north-dyke", "polder-cross"]),
    Plan(id: "saltpans-and-sluices", name: "Saltpans and Sluices", style: .flats,
         stops: ["saltpans", "polder-cross", "north-dyke", "polder-cross", "saltpans"]),
    Plan(id: "polder-loop", name: "Polder Loop", style: .flats,
         stops: ["windmill-corner", "polder-cross", "north-dyke", "windmill-corner"]),
    Plan(id: "dyke-and-saltpans", name: "Dyke and Saltpans", style: .flats,
         stops: ["market", "windmill-corner", "polder-cross", "saltpans", "market"]),
    Plan(id: "windmill-run", name: "Windmill Run", style: .flats,
         stops: ["market", "windmill-corner", "north-dyke", "polder-cross", "saltpans", "havenmouth", "fort-hill", "market"]),
    // The mills along the dyke, then out over the marsh boardwalk to the salt flats and back.
    Plan(id: "mills-and-marsh", name: "Mills and Marsh", style: .flats,
         stops: ["windmill-corner", "north-dyke", "polder-cross", "saltpans", "polder-cross", "windmill-corner"]),
    // A short crit round Havenmouth: the promenade sprint, Fort Street, the Ramparts.
    Plan(id: "harbour-crit", name: "Harbour Crit", style: .coast, stops: ["havenmouth", "quay", "fort-hill", "havenmouth"]),
    Plan(id: "harbour-loop", name: "Harbour Loop", style: .coast,
         stops: ["havenmouth", "saltpans", "market", "fort-hill", "havenmouth"]),
    Plan(id: "lighthouse-loop", name: "Lighthouse Loop", style: .coast,
         stops: ["havenmouth", "quay", "lighthouse", "east-cross", "market", "fort-hill", "havenmouth"]),
    Plan(id: "north-coast", name: "North Coast", style: .coast,
         stops: ["windmill-corner", "north-dyke", "north-bay", "windmill-corner"]),
    Plan(id: "two-bays", name: "Two Bays", style: .coast,
         stops: ["havenmouth", "saltpans", "polder-cross", "north-dyke", "north-bay", "windmill-corner", "market", "fort-hill",
                 "havenmouth"]),
    Plan(id: "beech-hills", name: "Beech Hills", style: .hills,
         stops: ["market", "beech-crossing", "ridge-foot", "east-cross", "market"]),
    Plan(id: "ridgeway", name: "Ridgeway", style: .hills,
         stops: ["market", "beech-crossing", "beacon", "north-bay", "windmill-corner", "market"]),
    Plan(id: "valley-circuit", name: "Valley Circuit", style: .hills,
         stops: ["havenmouth", "fort-hill", "market", "beech-crossing", "ridge-foot", "east-cross", "lighthouse", "quay",
                 "havenmouth"]),
    // Beacon Hill, the island's KOM, every lap.
    Plan(id: "beacon-loop", name: "Beacon Loop", style: .hills, stops: ["beech-crossing", "beacon", "ridge-foot", "beech-crossing"]),
    Plan(id: "chapel-circuit", name: "Chapel Circuit", style: .hills,
         stops: ["market", "chapel-hill", "vintners-cross", "east-cross", "market"]),
    Plan(id: "vineyard-lanes", name: "Vineyard Lanes", style: .hills,
         stops: ["market", "chapel-hill", "vintners-cross", "lighthouse", "quay", "fort-hill", "market"]),
    Plan(id: "col-du-vent", name: "Col du Vent", style: .alpine,
         stops: ["beech-crossing", "ridge-foot", "col", "north-bay", "beacon", "beech-crossing"]),
    Plan(id: "high-passes", name: "High Passes", style: .alpine,
         stops: ["ridge-foot", "col", "east-bay", "east-cross", "ridge-foot"]),
    // From sea level at North Bay to the col, the island's longest climb.
    Plan(id: "the-long-road", name: "The Long Road", style: .alpine,
         stops: ["north-bay", "col", "ridge-foot", "beacon", "north-bay"]),
    Plan(id: "island-tour", name: "Island Tour", style: .alpine,
         stops: ["havenmouth", "saltpans", "polder-cross", "north-dyke", "north-bay", "col", "east-bay", "east-cross",
                 "lighthouse", "quay", "havenmouth"]),
    Plan(id: "tour-of-aeolia", name: "Tour of Aeolia", style: .alpine,
         stops: ["havenmouth", "saltpans", "polder-cross", "north-dyke", "windmill-corner", "market", "chapel-hill",
                 "vintners-cross", "east-cross", "ridge-foot", "col", "north-bay", "beacon", "beech-crossing", "market",
                 "fort-hill", "havenmouth"]),
    // Surface routes: a cobbled classic through the polders, a gravel loop through the pines, and the three walls.
    Plan(id: "polder-classic", name: "Polder Classic", style: .coast,
         stops: ["polder-cross", "windmill-corner", "market", "fort-hill", "havenmouth", "saltpans", "polder-cross"]),
    Plan(id: "pinewood-gravel", name: "Pinewood Gravel", style: .hills,
         stops: ["beech-crossing", "ridge-foot", "east-cross", "market", "beech-crossing"]),
    Plan(id: "three-walls", name: "Three Walls", style: .hills,
         stops: ["polder-cross", "windmill-corner", "market", "chapel-hill", "fort-hill", "havenmouth", "quay", "fort-hill",
                 "market", "saltpans", "polder-cross"]),
  ]

  public static let all: [Route] = aeolia + ClimbRoutes.all

  /// The loops round Aeolia itself, without the classic climbs.
  public static let aeolia: [Route] = plans.compactMap { plan in
    let world = WorldMap.aeolia
    guard let traversals = world.traversals(through: plan.stops) else { return nil }
    var route = world.route(id: plan.id, name: plan.name, style: plan.style, through: traversals, isLoop: true)
    route.traversals = traversals
    return route
  }

  public static func route(id: String) -> Route? { all.first { $0.id == id } }
}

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
