import Foundation

/// What a stretch of road is made of: how much it holds the tyres back and how hard it shakes the bike.
nonisolated public enum RoadSurface: UInt8, Codable, CaseIterable, Sendable, Identifiable {
  case asphalt = 0, worn, cobbles, gravel, bricks, boardwalk

  public var id: UInt8 { rawValue }

  public var title: String {
    switch self {
    case .asphalt: "Asphalt"
    case .worn: "Rough asphalt"
    case .cobbles: "Cobbles"
    case .gravel: "Gravel"
    case .bricks: "Bricks"
    case .boardwalk: "Boardwalk"
    }
  }

  public var symbol: String {
    switch self {
    case .asphalt: "road.lanes"
    case .worn: "road.lanes"
    case .cobbles: "square.grid.3x3.fill"
    case .gravel: "circle.dotted"
    case .bricks: "square.grid.3x2.fill"
    case .boardwalk: "rectangle.split.3x1"
    }
  }

  /// Gravel tracks and the boardwalk are narrower than any road they're laid on: half their width, metres.
  public var narrowHalfWidth: Double? {
    switch self {
    case .gravel: 2.1
    case .boardwalk: 2.2
    default: nil
    }
  }

  /// Metres from the centre line to where the verge begins on a road of this half-width: past a main road's footpath,
  /// a lane's tarmac or a village lane's footpath, a gravel track's loose edge, or the marsh beside the boardwalk.
  public func vergeM(halfWidth: Double) -> Double {
    let lane = halfWidth < WorldMap.roadHalfWidth - 0.5
    switch self {
    case .gravel: return 2.6
    case .boardwalk: return 6.0
    case .asphalt, .worn: return lane ? 3.3 : halfWidth + 2.7
    case .cobbles, .bricks: return lane ? 4.8 : halfWidth + 2.7
    }
  }

  /// Coefficient of rolling resistance for 25–28 mm road tyres (spec/engine/ride-simulation.md, Parameters).
  public var crr: Double {
    switch self {
    case .asphalt: 0.004
    case .boardwalk: 0.005
    case .worn: 0.006
    case .bricks: 0.006
    case .cobbles: 0.011
    case .gravel: 0.012
    }
  }
}

/// A stretch of one surface along a road or route, in metres.
nonisolated public struct SurfaceStretch: Hashable, Sendable {
  public let startM: Double
  public let endM: Double
  public let surface: RoadSurface
  /// A sector's own name, as famous cobbled climbs and gravel sectors have.
  public let name: String?
  /// Half the width of the road here, metres: a main road, a lane, or the narrower gravel track or boardwalk.
  public let halfWidth: Double

  public init(startM: Double, endM: Double, surface: RoadSurface, name: String? = nil,
              halfWidth: Double = WorldMap.roadHalfWidth) {
    self.startM = startM
    self.endM = endM
    self.surface = surface
    self.name = name
    self.halfWidth = halfWidth
  }

  public var lengthM: Double { endM - startM }
}

/// Where Aeolia's roads aren't smooth asphalt: paved village centres, a cobbled climb, gravel through the pines, a
/// boardwalk over the saltmarsh, and rough patches on the quieter roads, the same every time.
nonisolated enum SurfaceLayout {
  /// Village centres paved round their junctions, out to this far along each road.
  static let villageCentres: [String: (surface: RoadSurface, metres: Double)] = [
    "market": (.cobbles, 260), "havenmouth": (.cobbles, 220), "windmill-corner": (.bricks, 240),
    "polder-cross": (.bricks, 200), "north-bay": (.bricks, 180), "vintners-cross": (.cobbles, 160),
  ]

  struct Sector {
    /// Share of the road from its `from` end.
    let from: Double
    let to: Double
    let surface: RoadSurface
    var name: String?
  }

  static let sectors: [String: [Sector]] = [
    "Harbour Hill": [Sector(from: 0.66, to: 0.92, surface: .cobbles, name: "Harbour Setts")],
    "Fort Street": [Sector(from: 0.12, to: 0.95, surface: .cobbles, name: "Fort Street")],
    "Chapel Wall": [Sector(from: 0.62, to: 1, surface: .cobbles, name: "Chapel Wall")],
    "Old Salt Road": [Sector(from: 0.28, to: 0.48, surface: .cobbles, name: "Salters' Pavé")],
    "Saltmarsh Lane": [Sector(from: 0.36, to: 0.58, surface: .boardwalk, name: "Marsh Boardwalk")],
    // The polders' steepest wall: a cobbled climb out of the canal.
    "Canal Road": [Sector(from: 0.14, to: 0.5, surface: .bricks), Sector(from: 0.53, to: 0.83, surface: .cobbles, name: "Cobbler's Wall")],
    "Pine Road": [Sector(from: 0.08, to: 0.92, surface: .gravel, name: "Pinewood Gravel")],
    "Ridgeway": [Sector(from: 0.2, to: 0.48, surface: .gravel, name: "Ridgeway Strade"),
                 Sector(from: 0.6, to: 0.86, surface: .gravel, name: "Beacon Track")],
    "Valley Road": [Sector(from: 0.3, to: 0.7, surface: .gravel)],
  ]

  /// Roads keep their asphalt where nothing else is laid; quieter roads get rough patches from the seed.
  static let patchedRoads: Set<String> = ["North Coast Road", "Long Dyke", "Cliff Road", "East Coast Road", "Bay Road",
                                          "Harbour Road"]

  /// A road's surfaces from its `from` end, covering it end to end with no gaps.
  static func stretches(for road: Road) -> [SurfaceStretch] {
    cover(laid(on: road), length: road.lengthM).map {
      SurfaceStretch(startM: $0.startM, endM: $0.endM, surface: $0.surface, name: $0.name,
                     halfWidth: min(road.halfWidth, $0.surface.narrowHalfWidth ?? .infinity))
    }
  }

  static func laid(on road: Road) -> [SurfaceStretch] {
    let length = road.lengthM
    var laid: [SurfaceStretch] = []
    if patchedRoads.contains(road.name) {
      var rng = SeededRandom(seed: 0x5EED_0000 &+ UInt64(road.id))
      var at = Double.random(in: 300...900, using: &rng)
      while at < length - 400 {
        let span = Double.random(in: 150...450, using: &rng)
        laid.append(SurfaceStretch(startM: at, endM: min(length, at + span), surface: .worn))
        at += span + Double.random(in: 800...2200, using: &rng)
      }
    }
    for sector in sectors[road.name] ?? [] {
      laid.append(SurfaceStretch(startM: sector.from * length, endM: sector.to * length, surface: sector.surface,
                                 name: sector.name))
    }
    if let centre = villageCentres[road.from] {
      laid.append(SurfaceStretch(startM: 0, endM: min(length / 2, centre.metres), surface: centre.surface))
    }
    if let centre = villageCentres[road.to] {
      laid.append(SurfaceStretch(startM: max(length / 2, length - centre.metres), endM: length, surface: centre.surface))
    }
    return laid
  }

  /// Later stretches win where they overlap; asphalt fills the rest.
  static func cover(_ laid: [SurfaceStretch], length: Double) -> [SurfaceStretch] {
    let cuts = Set([0, length] + laid.flatMap { [$0.startM, $0.endM] }).filter { $0 >= 0 && $0 <= length }.sorted()
    var out: [SurfaceStretch] = []
    for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 0.01 {
      let mid = (a + b) / 2
      let top = laid.last { $0.startM <= mid && mid < $0.endM }
      let surface = top?.surface ?? .asphalt, name = top?.name, width = top?.halfWidth ?? WorldMap.roadHalfWidth
      if let last = out.last, last.surface == surface, last.name == name, last.halfWidth == width {
        out[out.count - 1] = SurfaceStretch(startM: last.startM, endM: b, surface: surface, name: name, halfWidth: width)
      } else {
        out.append(SurfaceStretch(startM: a, endM: b, surface: surface, name: name, halfWidth: width))
      }
    }
    return out
  }
}

extension Road {
  /// Half the width at `metres` from the road's `from` end.
  public func halfWidth(at metres: Double) -> Double { stretch(at: metres)?.halfWidth ?? halfWidth }

  /// The surface at `metres` from the road's `from` end.
  public func surface(at metres: Double) -> RoadSurface { stretch(at: metres)?.surface ?? .asphalt }

  public func stretch(at metres: Double) -> SurfaceStretch? {
    surfaces.first { metres >= $0.startM && metres < $0.endM } ?? (metres >= lengthM ? surfaces.last : nil)
  }
}

extension Route {
  /// The stretch under the rider.
  public func stretch(at distanceM: Double) -> SurfaceStretch? {
    let d = wrap(distanceM)
    var low = 0, high = surfaces.count - 1
    while low <= high {
      let mid = (low + high) / 2
      if d < surfaces[mid].startM { high = mid - 1 } else if d >= surfaces[mid].endM { low = mid + 1 } else { return surfaces[mid] }
    }
    return nil
  }

  public func surface(at distanceM: Double) -> RoadSurface { stretch(at: distanceM)?.surface ?? .asphalt }

  /// Half the road's width, eased over 40 m either side of a change so the road narrows rather than steps.
  public func halfWidth(at distanceM: Double) -> Double {
    let sides = stride(from: -Self.widthEaseM, through: Self.widthEaseM, by: Self.widthEaseM / 2)
    return sides.map { stretch(at: distanceM + $0)?.halfWidth ?? WorldMap.roadHalfWidth }.reduce(0, +) / 5
  }

  /// How far the riders' lanes move towards the centre line where the road is narrower than a main road, so the
  /// group stays on a lane or a gravel track.
  public func laneShift(at distanceM: Double) -> Double { max(0, WorldMap.roadHalfWidth - halfWidth(at: distanceM)) * 0.95 }

  static let widthEaseM = 40.0

  /// Metres of each surface round the route, roughest first; asphalt left out.
  public var surfaceShares: [(surface: RoadSurface, metres: Double)] {
    var total: [RoadSurface: Double] = [:]
    for stretch in surfaces where stretch.surface != .asphalt { total[stretch.surface, default: 0] += stretch.lengthM }
    return total.map { ($0.key, $0.value) }.sorted { $0.metres > $1.metres }
  }
}
