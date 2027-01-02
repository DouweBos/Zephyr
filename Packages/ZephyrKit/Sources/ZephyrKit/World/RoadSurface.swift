import Foundation

/// What a stretch of road is made of: how much it holds the tyres back and how hard it shakes the bike.
nonisolated public enum RoadSurface: UInt8, Codable, CaseIterable, Sendable, Identifiable {
  /// `gravel` is fine loose gravel; hardpack, chunky, sand and forest dirt are gravel's other grades, in the engine's
  /// order.
  case asphalt = 0, worn, cobbles, gravel, bricks, boardwalk, concrete, hardpack, chunky, sand, forest

  /// Any of gravel's grades: the route picker's Gravel chip counts them all.
  public var isGravel: Bool { [.gravel, .hardpack, .chunky, .sand, .forest].contains(self) }

  /// What the tyres sound like on it: every gravel grade crunches as gravel.
  public var soundSurface: RoadSurface { isGravel ? .gravel : self }

  public var id: UInt8 { rawValue }

  public var title: String {
    switch self {
    case .asphalt: "Asphalt"
    case .worn: "Rough asphalt"
    case .cobbles: "Cobbles"
    case .gravel: "Fine gravel"
    case .hardpack: "Hardpack"
    case .chunky: "Chunky gravel"
    case .sand: "Sand"
    case .forest: "Forest dirt"
    case .bricks: "Bricks"
    case .boardwalk: "Boardwalk"
    case .concrete: "Concrete slabs"
    }
  }

  public var symbol: String {
    switch self {
    case .asphalt: "road.lanes"
    case .worn: "road.lanes"
    case .cobbles: "square.grid.3x3.fill"
    case .gravel: "circle.dotted"
    case .hardpack: "square.dotted"
    case .chunky: "circle.hexagongrid.fill"
    case .sand: "aqi.medium"
    case .forest: "leaf"
    case .bricks: "square.grid.3x2.fill"
    case .boardwalk: "rectangle.split.3x1"
    case .concrete: "square.split.2x2"
    }
  }

  /// Gravel tracks and the boardwalk are narrower than any road they're laid on: half their width, metres.
  public var narrowHalfWidth: Double? {
    switch self {
    case .gravel, .hardpack, .chunky, .sand, .forest: 2.1
    case .boardwalk: 2.2
    default: nil
    }
  }

  /// Metres from the centre line to where the verge begins on a road of this half-width: past a main road's footpath,
  /// a lane's tarmac or a village lane's footpath, a gravel track's loose edge, or the marsh beside the boardwalk.
  public func vergeM(halfWidth: Double) -> Double {
    let main = halfWidth > WorldMap.roadHalfWidth - 0.5, kerbed = halfWidth > 2.95
    switch self {
    case .gravel, .hardpack, .chunky, .sand, .forest: return halfWidth + 0.5
    case .boardwalk: return 6.0
    case .asphalt, .worn, .concrete: return main ? halfWidth + 2.7 : halfWidth + 0.3
    case .cobbles, .bricks: return main ? halfWidth + 2.7 : kerbed ? halfWidth + 1.8 : halfWidth + 0.3
    }
  }

  /// Coefficient of rolling resistance for 25–28 mm road tyres at 27.5 km/h, vibration included: what the trainer
  /// gets in SIM (spec/engine/ride-simulation.md, Parameters).
  public var crr: Double {
    switch self {
    case .asphalt: 0.004
    case .boardwalk, .concrete: 0.005
    case .worn: 0.006
    case .bricks: 0.006
    case .cobbles: 0.011
    case .hardpack: 0.008
    case .gravel: 0.012
    case .forest: 0.013
    case .chunky: 0.020
    case .sand: 0.060
    }
  }

  /// The share of `crr` lost to vibration rather than the tyre: everything a rough surface adds over asphalt. It grows
  /// with speed in `RidePhysics`; the boardwalk's joints are left to the road feel.
  public var vibrationCrr: Double {
    switch self {
    case .asphalt, .boardwalk: 0
    case .worn, .bricks, .cobbles, .gravel, .concrete, .hardpack, .chunky, .forest: crr - RoadSurface.asphalt.crr
    // Sand loses most to the tyre sinking in, not to shaking.
    case .sand: (crr - RoadSurface.asphalt.crr) * 0.2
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

/// Where Aeolia's roads aren't smooth asphalt, as its design lays them: paved village centres, cobbled climbs and
/// pavé, gravel tracks, a boardwalk over the saltmarsh, and rough patches on the quieter roads, the same every time.
nonisolated enum SurfaceLayout {
  /// Village centres paved round their junctions, out to this far along each road.
  static let villageCentres: [String: (surface: RoadSurface, metres: Double)] = Dictionary(
    uniqueKeysWithValues: AeoliaDesign.aeolia.centres.compactMap { row in
      RoadSurface.named(row[1]).map { (row[0], ($0, Double(row[2]) ?? 0)) }
    })

  /// A road's surfaces from its `from` end, covering it end to end with no gaps.
  static func stretches(for road: Road, plan: AeoliaDesign.RoadPlan) -> [SurfaceStretch] {
    cover(laid(on: road, plan: plan), length: road.lengthM, halfWidth: road.halfWidth).map {
      SurfaceStretch(startM: $0.startM, endM: $0.endM, surface: $0.surface, name: $0.name,
                     halfWidth: min($0.halfWidth, $0.surface.narrowHalfWidth ?? .infinity))
    }
  }

  /// Through a village the narrower roads open out to a street with kerbs and footpaths.
  static let villageHalfWidth = RoadClass.country.halfWidth

  static func laid(on road: Road, plan: AeoliaDesign.RoadPlan) -> [SurfaceStretch] {
    let length = road.lengthM
    var laid: [SurfaceStretch] = []
    if plan.patched {
      var rng = SeededRandom(seed: 0x5EED_0000 &+ UInt64(road.id))
      var at = Double.random(in: 300...900, using: &rng)
      while at < length - 400 {
        let span = Double.random(in: 150...450, using: &rng)
        laid.append(SurfaceStretch(startM: at, endM: min(length, at + span), surface: .worn, halfWidth: road.halfWidth))
        at += span + Double.random(in: 800...2200, using: &rng)
      }
    }
    for sector in plan.sectors {
      guard let from = Double(sector[0]), let to = Double(sector[1]), let surface = RoadSurface.named(sector[2]) else { continue }
      laid.append(SurfaceStretch(startM: from * length, endM: to * length, surface: surface,
                                 name: sector.count > 3 ? sector[3] : nil, halfWidth: road.halfWidth))
    }
    if let centre = villageCentres[road.from] {
      laid.append(SurfaceStretch(startM: 0, endM: min(length / 2, centre.metres), surface: centre.surface,
                                 halfWidth: max(road.halfWidth, villageHalfWidth)))
    }
    if let centre = villageCentres[road.to] {
      laid.append(SurfaceStretch(startM: max(length / 2, length - centre.metres), endM: length, surface: centre.surface,
                                 halfWidth: max(road.halfWidth, villageHalfWidth)))
    }
    return laid
  }

  /// Later stretches win where they overlap; asphalt fills the rest.
  static func cover(_ laid: [SurfaceStretch], length: Double, halfWidth: Double = WorldMap.roadHalfWidth) -> [SurfaceStretch] {
    let cuts = Set([0, length] + laid.flatMap { [$0.startM, $0.endM] }).filter { $0 >= 0 && $0 <= length }.sorted()
    var out: [SurfaceStretch] = []
    for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 0.01 {
      let mid = (a + b) / 2
      let top = laid.last { $0.startM <= mid && mid < $0.endM }
      let surface = top?.surface ?? .asphalt, name = top?.name, width = top?.halfWidth ?? halfWidth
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

nonisolated extension Route {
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

  /// Half the road's width, averaged over 40 m either side so the road narrows rather than steps, and the riders'
  /// lanes move across smoothly with it (five samples once stepped them half a metre at a time).
  public func halfWidth(at distanceM: Double) -> Double {
    let from = distanceM - Self.widthEaseM, to = distanceM + Self.widthEaseM
    var d = from, total = 0.0
    while d < to - 1e-9 {
      let here = stretch(at: d)
      // To the end of this stretch, or the next metre where none is laid.
      var end = here.map { d + (wrapEnd($0, from: d) - d) } ?? d + 1
      end = min(to, max(end, d + 1e-3))
      total += (here?.halfWidth ?? WorldMap.roadHalfWidth) * (end - d)
      d = end
    }
    return total / (to - from)
  }

  /// Where `stretch` (holding `d`) ends, in the same lap's metres as `d`.
  private func wrapEnd(_ stretch: SurfaceStretch, from d: Double) -> Double {
    let local = wrap(d)
    return d + max(1e-3, stretch.endM - local)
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
