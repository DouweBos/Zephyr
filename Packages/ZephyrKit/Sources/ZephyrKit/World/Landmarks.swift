import Foundation

/// A building or banner you steer by: the Seven Mills, the lighthouse, the belfry, the fort, the beacon, the arches
/// over the sprint and the climbs, the boats in the harbours.
nonisolated public struct Landmark: Hashable, Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    case windmill, lighthouse, belfry, chapel, beacon, fort, refuge, marketHall, sprintBanner, climbBanner, boat

    /// Ground it covers, as a radius in metres: roads keep this far plus their verge from its middle.
    public var footprintM: Double {
      switch self {
      case .windmill: 6
      case .lighthouse: 4
      case .belfry: 15
      case .chapel: 8
      case .beacon: 5
      case .fort: 30
      case .refuge: 7
      case .marketHall: 11
      case .sprintBanner, .climbBanner, .boat: 0
      }
    }

    /// Spans the road, posts in its verges.
    public var spansRoad: Bool { self == .sprintBanner || self == .climbBanner }
  }

  public let kind: Kind
  public let name: String
  public let x: Double
  public let y: Double
  /// Radians counter-clockwise from east, along the road it stands by: its front, toward the road, is on the left.
  public let heading: Double
  /// For banners, the road's half-width there, metres.
  public var spanM = 0.0
}

extension Landmark {
  /// Every landmark on Aeolia.
  public static let aeolia = LandmarkLayout.place(on: .aeolia)
}

/// Where the landmarks go: by a road, a share of the way along it and to one side, pushed clear of every road.
enum LandmarkLayout {
  enum Spot {
    /// At a point, km, facing `heading`.
    case point(Double, Double, heading: Double)
    /// Beside a road, `fraction` of the way from its start, `side` metres right of it (negative: left).
    case road(String, Double, side: Double)
    /// Afloat off the coast at a point, km.
    case moored(Double, Double, heading: Double)
  }

  static let plan: [(Landmark.Kind, String, Spot)] = [
    // The Seven Mills: four in the polders, three in a row along the Long Dyke.
    (.windmill, "Polder mill", .point(-4.3, 0.55, heading: 0.6)),
    (.windmill, "Canal mill", .point(-6.9, -1.3, heading: 0.6)),
    (.windmill, "Dyke mill", .point(-7.0, 2.6, heading: 0.6)),
    (.windmill, "Marsh mill", .point(-5.9, -3.9, heading: 0.6)),
    (.windmill, "First of the Seven Mills", .road("Long Dyke", 0.3, side: 30)),
    (.windmill, "Second of the Seven Mills", .road("Long Dyke", 0.45, side: 30)),
    (.windmill, "Third of the Seven Mills", .road("Long Dyke", 0.6, side: 30)),
    (.lighthouse, "Lighthouse Point", .point(6.25, -7.05, heading: 0)),
    (.belfry, "St Aeolus", .road("Harbour Hill", 0.965, side: 26)),
    (.marketHall, "Market Hall", .road("Beech Road", 0.04, side: -20)),
    (.chapel, "Chapel Hill chapel", .road("Chapel Wall", 0.985, side: 16)),
    (.beacon, "Beacon Hill beacon", .road("Ridgeway", 0.99, side: 14)),
    (.fort, "Fort Havenmouth", .road("Ramparts", 0.18, side: -40)),
    (.refuge, "Col du Vent refuge", .road("Col du Vent, south side", 0.995, side: 16)),
    (.sprintBanner, "Havenmouth Sprint", .road("The Promenade", 0.2, side: 0)),
    (.sprintBanner, "Havenmouth Sprint finish", .road("The Promenade", 0.72, side: 0)),
    (.climbBanner, "Cobbler's Wall", .road("Canal Road", 0.53, side: 0)),
    (.climbBanner, "Cobbler's Wall top", .road("Canal Road", 0.83, side: 0)),
    (.climbBanner, "Chapel Wall", .road("Chapel Wall", 0.7, side: 0)),
    (.climbBanner, "Chapel Wall top", .road("Chapel Wall", 0.96, side: 0)),
    (.climbBanner, "Fort Street", .road("Fort Street", 0.08, side: 0)),
    (.climbBanner, "Fort Street top", .road("Fort Street", 0.96, side: 0)),
    (.climbBanner, "Beacon Hill", .road("Ridgeway", 0.55, side: 0)),
    (.climbBanner, "Beacon Hill top", .road("Ridgeway", 0.975, side: 0)),
    (.climbBanner, "Col du Vent", .road("Col du Vent, south side", 0.01, side: 0)),
    (.climbBanner, "Col du Vent summit", .road("Col du Vent, south side", 0.99, side: 0)),
    (.climbBanner, "Col du Vent, north side summit", .road("Col du Vent, north side", 0.01, side: 0)),
    // Fishing boats in the harbours.
    (.boat, "Havenmouth boat", .moored(0.22, -9.0, heading: 1.2)),
    (.boat, "Havenmouth boat", .moored(0.3, -9.12, heading: 1.9)),
    (.boat, "Havenmouth boat", .moored(0.19, -9.22, heading: 0.7)),
    (.boat, "North Bay boat", .moored(-1.13, 8.39, heading: 2.0)),
    (.boat, "North Bay boat", .moored(-0.88, 8.42, heading: 1.4)),
  ]

  /// Clear ground between a building's footprint and a road's verge, metres.
  static let clearanceM = 3.0

  static func place(on map: WorldMap) -> [Landmark] {
    plan.compactMap { kind, name, spot in
      switch spot {
      case let .point(x, y, heading):
        return clear(Landmark(kind: kind, name: name, x: x * 1000, y: y * 1000, heading: heading), on: map, push: nil)
      case let .moored(x, y, heading):
        return Landmark(kind: kind, name: name, x: x * 1000, y: y * 1000, heading: heading)
      case let .road(roadName, fraction, side):
        guard let road = map.roads.first(where: { $0.name == roadName }) else { return nil }
        let metres = fraction * road.lengthM
        let i = min(road.samples.count - 2, Int(metres / Route.spacing))
        let a = road.samples[i], b = road.samples[i + 1]
        let heading = atan2(b.y - a.y, b.x - a.x)
        // Right of the direction of travel.
        let right = (x: sin(heading), y: -cos(heading))
        var mark = Landmark(kind: kind, name: name, x: a.x + right.x * side, y: a.y + right.y * side, heading: heading)
        if kind.spansRoad {
          mark.spanM = road.halfWidth(at: metres)
          return mark
        }
        let sign = side < 0 ? -1.0 : 1.0
        // Turned to face the road from either side.
        if side < 0 { mark = Landmark(kind: kind, name: name, x: mark.x, y: mark.y, heading: heading + .pi) }
        return clear(mark, on: map, push: (right.x * sign, right.y * sign))
      }
    }
  }

  /// Moves a building out from the road, 2 m at a time, until its footprint is clear of every road's verge.
  private static func clear(_ mark: Landmark, on map: WorldMap, push: (x: Double, y: Double)?) -> Landmark {
    var mark = mark
    for _ in 0..<40 {
      guard let hit = map.nearestRoad(x: mark.x, y: mark.y),
            hit.distanceM < mark.kind.footprintM + hit.surface.vergeM(halfWidth: hit.halfWidth) + clearanceM else { break }
      // Away from the road that's in the way when there's no road to stand by.
      let away = push ?? (x: sin(hit.heading) * hit.side, y: -cos(hit.heading) * hit.side)
      mark = Landmark(kind: mark.kind, name: mark.name, x: mark.x + away.x * 2, y: mark.y + away.y * 2, heading: mark.heading)
    }
    return mark
  }
}
