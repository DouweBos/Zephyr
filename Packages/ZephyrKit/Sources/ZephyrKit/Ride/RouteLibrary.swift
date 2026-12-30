import Foundation

/// Zephyr Ride's named routes: loops through Aeolia's junctions. Built on the device, so the big screen works offline.
nonisolated public enum RouteLibrary {
  struct Plan {
    let id: String
    let name: String
    let style: RouteStyle
    let stops: [String]
  }

  // spec/composites/aeolia-world-design.md, Route portfolio: each with a reason to ride it.
  static let plans: [Plan] = [
    // Flats: the polders, dead level behind the dykes, for recovery, endurance and steady tempo.
    Plan(id: "polder-ring", name: "Polder Ring", style: .flats, stops: ["dyke-gate", "polder-cross", "sea-sluice", "dyke-gate"]),
    Plan(id: "polder-loop", name: "Polder Loop", style: .flats,
         stops: ["dyke-gate", "north-dyke", "windmill-corner", "polder-cross", "dyke-gate"]),
    Plan(id: "windmill-run", name: "Windmill Run", style: .flats,
         stops: ["dyke-gate", "north-dyke", "windmill-corner", "polder-cross", "sea-sluice", "dyke-gate"]),
    Plan(id: "dyke-and-saltpans", name: "Dyke and Saltpans", style: .flats,
         stops: ["dyke-gate", "sea-sluice", "saltpans", "sea-sluice", "polder-cross", "dyke-gate"]),
    Plan(id: "saltpans-and-sluices", name: "Saltpans and Sluices", style: .flats,
         stops: ["saltpans", "sea-sluice", "dyke-gate", "polder-cross", "sea-sluice", "saltpans"]),
    Plan(id: "mills-and-marsh", name: "Mills and Marsh", style: .flats,
         stops: ["polder-cross", "windmill-corner", "north-dyke", "dyke-gate", "sea-sluice", "saltpans", "sea-sluice",
                 "polder-cross"]),
    // Newland Polder, the west's one reclaimed piece: straight dykes and a boulevard for steady power, packs and points.
    Plan(id: "newland-ring", name: "Newland Ring", style: .flats,
         stops: ["sea-sluice", "newland", "westgate", "hook-sluice", "south-cross", "marsh-gate", "sea-sluice"]),
    Plan(id: "outer-dyke", name: "Outer Dyke", style: .flats,
         stops: ["sea-sluice", "newland", "south-cross", "hook-sluice", "west-hook", "westgate", "newland", "sea-sluice"]),
    // Coast: harbours, cliffs and dunes.
    Plan(id: "harbour-crit", name: "Harbour Crit", style: .coast, stops: ["havenmouth", "quay", "fort-hill", "havenmouth"]),
    Plan(id: "harbour-loop", name: "Harbour Loop", style: .coast, stops: ["havenmouth", "saltpans", "market", "havenmouth"]),
    Plan(id: "cliffs-and-vines", name: "Cliffs and Vines", style: .coast,
         stops: ["havenmouth", "quay", "lighthouse", "vintners-cross", "chapel-hill", "fort-hill", "havenmouth"]),
    Plan(id: "lighthouse-loop", name: "Lighthouse Loop", style: .coast,
         stops: ["havenmouth", "quay", "lighthouse", "east-cross", "market", "havenmouth"]),
    Plan(id: "north-coast", name: "North Coast", style: .coast, stops: ["windmill-corner", "north-dyke", "north-bay", "windmill-corner"]),
    Plan(id: "two-bays", name: "Two Bays", style: .coast,
         stops: ["havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "north-bay", "beacon", "mere-end", "market",
                 "havenmouth"]),
    // Cobbles, bricks and the boardwalk: the Cobbler's Wall, the Salters' Pavé and the marsh.
    Plan(id: "polder-classic", name: "Polder Classic", style: .coast,
         stops: ["polder-cross", "hawthorn", "market", "saltpans", "sea-sluice", "polder-cross"]),
    // The north-west: the Old Isle's cliff tops, out along North Hook's causeway and once round Tern Isle, home over Isle Hill past Isle Mere.
    Plan(id: "tern-isle", name: "Tern Isle", style: .coast,
         stops: ["dyke-gate", "north-dyke", "north-hook", "tern-isle", "tern-isle", "north-hook", "isleby", "dyke-gate"]),
    // Hills: hedgerows, the Ridgeway, the Vale and the vineyards.
    Plan(id: "beech-hills", name: "Hedgerow Hills", style: .hills,
         stops: ["hawthorn", "windmill-corner", "north-bay", "beacon", "hawthorn"]),
    Plan(id: "ridgeway", name: "Ridgeway", style: .hills, stops: ["market", "hawthorn", "beacon", "mere-end", "market"]),
    Plan(id: "valley-circuit", name: "Valley Circuit", style: .hills,
         stops: ["havenmouth", "market", "mere-end", "ridge-foot", "beacon", "hawthorn", "market", "havenmouth"]),
    Plan(id: "pinewood-gravel", name: "Pinewood Gravel", style: .hills,
         stops: ["mere-end", "ridge-foot", "east-cross", "market", "mere-end"]),
    Plan(id: "beacon-loop", name: "Beacon Loop", style: .hills, stops: ["mere-end", "beacon", "ridge-foot", "mere-end"]),
    Plan(id: "chapel-circuit", name: "Chapel Circuit", style: .hills,
         stops: ["market", "chapel-hill", "vintners-cross", "east-cross", "market"]),
    Plan(id: "vineyard-lanes", name: "Vineyard Lanes", style: .hills,
         stops: ["market", "chapel-hill", "vintners-cross", "lighthouse", "quay", "havenmouth", "market"]),
    Plan(id: "three-walls", name: "Three Walls", style: .hills,
         stops: ["polder-cross", "hawthorn", "market", "chapel-hill", "fort-hill", "havenmouth", "quay", "fort-hill", "havenmouth",
                 "saltpans", "sea-sluice", "polder-cross"]),
    // The Old Isle: moraine hills above the polders, over Isle Hill to North Hook and home through the dunes and the heath.
    Plan(id: "old-isle", name: "Old Isle", style: .hills,
         stops: ["newland", "isleby", "north-hook", "seal-bay", "westholt", "westgate", "newland"]),
    Plan(id: "isle-circuit", name: "Isle Circuit", style: .hills,
         stops: ["newland", "sea-sluice", "dyke-gate", "polder-cross", "windmill-corner", "north-dyke", "isleby", "north-hook", "seal-bay",
                 "westholt", "westgate", "newland"]),
    // Gull Head: round the Cove from West Hook's harbour up the headland's hairpins to the light, down to Seal Bay.
    Plan(id: "gull-head", name: "Gull Head", style: .hills, stops: ["westgate", "west-hook", "gull-head", "seal-bay", "westholt", "westgate"]),
    // Alpine: the Col du Vent's three sides.
    Plan(id: "col-du-vent", name: "Col du Vent", style: .alpine,
         stops: ["mere-end", "ridge-foot", "col", "north-bay", "beacon", "mere-end"]),
    Plan(id: "high-passes", name: "High Passes", style: .alpine, stops: ["ridge-foot", "col", "east-bay", "east-cross", "ridge-foot"]),
    // From sea level at North Bay to the col, the island's longest climb.
    Plan(id: "the-long-road", name: "The Long Road", style: .alpine, stops: ["north-bay", "col", "ridge-foot", "beacon", "north-bay"]),
    Plan(id: "island-tour", name: "Island Tour", style: .alpine,
         stops: ["havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "north-bay", "col", "east-bay", "east-cross",
                 "lighthouse", "quay", "havenmouth"]),
    // West and back: the marsh dykes, the Cove, Gull Head, the dunes, the Old Isle's cliffs, Beacon Hill, the Ridgeway and the Chapel Wall.
    Plan(id: "grand-tour", name: "Grand Tour", style: .hills,
         stops: ["havenmouth", "saltpans", "marsh-gate", "south-cross", "hook-sluice", "west-hook", "gull-head", "seal-bay", "north-hook",
                 "north-dyke", "north-bay", "beacon", "hawthorn", "market", "chapel-hill", "fort-hill", "havenmouth"]),
    Plan(id: "tour-of-aeolia", name: "Tour of Aeolia", style: .alpine,
         stops: ["havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "windmill-corner", "hawthorn", "market",
                 "chapel-hill", "vintners-cross", "east-cross", "ridge-foot", "col", "north-bay", "beacon", "mere-end", "market",
                 "havenmouth"]),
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

  /// Every route there is to ride: Aeolia's, the classic climbs and the imported routes.
  public static var rideable: [Route] { all + ImportedRoutes.all() }

  public static func route(id: String) -> Route? { all.first { $0.id == id } ?? ImportedRoutes.all().first { $0.id == id } }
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
