import Foundation

/// A timed stretch of road: a sprint, a climb from foot to top, or a rough sector. Ridden one way along one road.
nonisolated public struct Segment: Hashable, Sendable, Identifiable {
  public enum Kind: String, Codable, CaseIterable, Sendable {
    case sprint, climb, sector

    public var title: String {
      switch self {
      case .sprint: "Sprint"
      case .climb: "Climb"
      case .sector: "Sector"
      }
    }

    public var symbol: String {
      switch self {
      case .sprint: "bolt.fill"
      case .climb: "mountain.2.fill"
      case .sector: "square.grid.3x3.fill"
      }
    }
  }

  public let id: String
  public let name: String
  public let kind: Kind
  /// The road, by id.
  public let road: Int
  /// Metres from the road's `from` end; the segment runs against the road when `endM` is before `startM`.
  public let startM: Double
  public let endM: Double
  public let gainM: Double
  public let averageGrade: Double
  /// The surface most of it is ridden on.
  public let surface: RoadSurface

  public var forward: Bool { endM > startM }
  public var lengthM: Double { abs(endM - startM) }
}

/// A segment where a route rides it, in route metres from the start of a lap.
nonisolated public struct RouteSegment: Hashable, Sendable, Identifiable {
  public let segment: Segment
  public let startM: Double
  public let endM: Double

  public var id: String { segment.id }
  public var lengthM: Double { endM - startM }
}

/// Aeolia's segments: the sprints on flat straights, often into a village, the signature climbs from foot to top, the
/// named rough sectors both ways, and each classic climb island from its foot (or its cobbles) to the summit.
nonisolated enum SegmentLayout {
  struct Plan {
    let id: String
    let name: String
    let kind: Segment.Kind
    let road: String
    /// Shares of the road from its `from` end, in the direction ridden.
    let from: Double
    let to: Double
    /// Timed the other way too, as "<name> reverse".
    var bothWays = false
  }

  static let plans: [Plan] = [
    Plan(id: "havenmouth-sprint", name: "Havenmouth Sprint", kind: .sprint, road: "The Promenade", from: 0.515, to: 0.76),
    // Past the Seven Mills on the dead-straight Mill Dyke.
    Plan(id: "mills-sprint", name: "Mills Sprint", kind: .sprint, road: "Mill Dyke", from: 0.657, to: 0.71, bothWays: true),
    Plan(id: "saltpans-sprint", name: "Saltpans Sprint", kind: .sprint, road: "Sluice Road", from: 0.235, to: 0.28),
    Plan(id: "north-bay-sprint", name: "North Bay Sprint", kind: .sprint, road: "Dune Road", from: 0.738, to: 0.765),
    // Newland Polder's dead-straight boulevard into Westgate.
    Plan(id: "westgate-sprint", name: "Westgate Sprint", kind: .sprint, road: "Westgate Road", from: 0.8, to: 0.891, bothWays: true),
    // Along the Cove's head behind the beach, into West Hook.
    Plan(id: "cove-sprint", name: "Cove Sprint", kind: .sprint, road: "Cove Road", from: 0.5, to: 0.59),
    Plan(id: "cobblers-wall", name: "Cobbler's Wall", kind: .climb, road: "Cobbler's Wall", from: 0.33, to: 0.53),
    Plan(id: "chapel-wall", name: "Chapel Wall", kind: .climb, road: "Chapel Wall", from: 0.6, to: 0.96),
    Plan(id: "fort-street", name: "Fort Street", kind: .climb, road: "Fort Street", from: 0.02, to: 0.4),
    Plan(id: "beacon-hill", name: "Beacon Hill", kind: .climb, road: "Beacon Road", from: 0.5, to: 0.98),
    Plan(id: "isle-hill", name: "Isle Hill", kind: .climb, road: "Isle Hill", from: 0.22, to: 0.51),
    // Up the headland from West Hook's harbour, the hairpins in its steeper top half, to the light.
    Plan(id: "gull-head", name: "Gull Head", kind: .climb, road: "Gull Head Road", from: 0.02, to: 0.99),
    Plan(id: "col-du-vent-south", name: "Col du Vent, south side", kind: .climb, road: "Col du Vent, south side",
         from: 0.01, to: 0.99),
    Plan(id: "col-du-vent-north", name: "Col du Vent, north side", kind: .climb, road: "Col du Vent, north side",
         from: 0.996, to: 0.004),
    Plan(id: "col-du-vent-east", name: "Col du Vent, east side", kind: .climb, road: "Col du Vent, east side",
         from: 0.99, to: 0.01),
    Plan(id: "harbour-setts", name: "Harbour Setts", kind: .sector, road: "Vale Road", from: 0.8, to: 0.95, bothWays: true),
    Plan(id: "salters-pave", name: "Salters' Pavé", kind: .sector, road: "Old Salt Road", from: 0.28, to: 0.48, bothWays: true),
    Plan(id: "marsh-boardwalk", name: "Marsh Boardwalk", kind: .sector, road: "Saltmarsh Lane", from: 0.42, to: 0.68,
         bothWays: true),
    Plan(id: "pinewood-gravel", name: "Pinewood Gravel", kind: .sector, road: "Pine Road", from: 0.08, to: 0.92, bothWays: true),
    Plan(id: "ridgeway-strade", name: "Ridgeway Strade", kind: .sector, road: "Ridgeway", from: 0.3, to: 0.52, bothWays: true),
  ]

  static func place(roads: [Road], islands: [ClimbIsland]) -> [Segment] {
    var out: [Segment] = []
    for plan in plans {
      guard let road = roads.first(where: { $0.name == plan.road }) else { continue }
      let a = plan.from * road.lengthM, b = plan.to * road.lengthM
      out.append(segment(id: plan.id, name: plan.name, kind: plan.kind, road: road, from: a, to: b))
      if plan.bothWays {
        out.append(segment(id: "\(plan.id)-reverse", name: "\(plan.name) reverse", kind: plan.kind, road: road, from: b, to: a))
      }
    }
    for island in islands {
      guard let road = roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { continue }
      // An imported route times each climb its gradient finds.
      if island.climb.isImported {
        let climbs = ImportedClimbs.detect(road.samples)
        // The map's names are by tops along the surveyed road, which the world respaces a fraction.
        let scale = road.lengthM / max(1, ClimbIsland.length(island.climb.road))
        for (k, climb) in climbs.enumerated() {
          let named = island.climb.climbNames.map { ($0.name, abs($0.topM * scale - climb.endM)) }
            .filter { $0.1 <= ImportedClimbs.namedTopM }.min { $0.1 < $1.1 }?.0
          out.append(segment(id: "\(island.id)-climb-\(k + 1)", name: named ?? ImportedClimbs.name(k, of: climbs.count, route: island.climb.name),
                             kind: .climb, road: road, from: climb.startM, to: climb.endM))
        }
        continue
      }
      // A cobbled climb (the Koppenberg) is timed over its named cobbles, not along the lanes either side.
      let cobbles = road.surfaces.first { $0.surface == .cobbles && $0.name != nil }
      out.append(segment(id: island.id, name: island.climb.name, kind: .climb, road: road, from: cobbles?.startM ?? 0,
                         to: cobbles?.endM ?? road.lengthM))
    }
    return out
  }

  static func segment(id: String, name: String, kind: Segment.Kind, road: Road, from: Double, to: Double) -> Segment {
    let rise = road.elevation(at: to) - road.elevation(at: from), length = abs(to - from)
    var metres: [RoadSurface: Double] = [:]
    for stretch in road.surfaces {
      metres[stretch.surface, default: 0] += max(0, min(stretch.endM, max(from, to)) - max(stretch.startM, min(from, to)))
    }
    let surface = metres.max { $0.value < $1.value }?.key ?? .asphalt
    return Segment(id: id, name: name, kind: kind, road: road.id, startM: from, endM: to, gainM: max(0, rise),
                   averageGrade: length > 0 ? rise / length : 0, surface: surface)
  }
}

extension Road {
  /// Height at `metres` from the `from` end, between samples.
  func elevation(at metres: Double) -> Double {
    let d = min(lengthM, max(0, metres)) / Route.spacing
    let i = min(samples.count - 2, Int(d)), f = d - Double(i)
    return samples[i].elevationM + (samples[i + 1].elevationM - samples[i].elevationM) * f
  }
}

extension WorldMap {
  /// The segments on a route built from these traversals, in its (unscaled) metres: each where a traversal rides its
  /// road the segment's way.
  func segments(along traversals: [Traversal]) -> [RouteSegment] {
    var out: [RouteSegment] = [], offset = 0.0
    for traversal in traversals {
      let road = roads[traversal.road]
      for segment in segments where segment.road == road.id && segment.forward == traversal.forward {
        let along = { (m: Double) in traversal.forward ? m : road.lengthM - m }
        out.append(RouteSegment(segment: segment, startM: offset + along(segment.startM), endM: offset + along(segment.endM)))
      }
      offset += road.lengthM
    }
    return out
  }
}

extension Route {
  /// The segment the rider is in, by route metres.
  public func segment(at distanceM: Double) -> RouteSegment? {
    let d = wrap(distanceM)
    return segments.first { d >= $0.startM && d < $0.endM }
  }
}
