import Foundation

/// How a climb island's bridge crosses the sea from Aeolia.
nonisolated public enum BridgeKind: String, Sendable, CaseIterable {
  /// Stone arches on tall piers off the cliffs.
  case viaduct
  /// A deck hung from cables off two tall pylons.
  case cableStayed
  /// A long, low girder bridge on regular piers.
  case girder
  /// An embankment across shallows: the ground is raised to the road.
  case causeway

  public var title: String {
    switch self {
    case .viaduct: "Viaduct"
    case .cableStayed: "Cable-stayed bridge"
    case .girder: "Bridge"
    case .causeway: "Causeway"
    }
  }

  /// A deck in the air rather than an embankment.
  public var isDeck: Bool { self != .causeway }
}

/// A real climb laid in the sea off Aeolia as an island of its own, its real ground round its road, fading to the
/// seabed further out, reached by a bridge from one of Aeolia's coast junctions. Its gradients are real; its heights
/// are shifted by `elevationShift` so its foot meets the sea.
nonisolated public struct ClimbIsland: Sendable, Identifiable {
  public let id: String
  public let climb: ClimbData
  /// The Aeolia junction the bridge leaves from.
  public let bridgehead: String
  public let bridge: BridgeKind
  public let bridgeName: String
  /// Where the climb's foot is on Aeolia's map, metres.
  public let footX: Double, footY: Double
  /// Added to real heights; zero keeps them real.
  public let elevationShift: Double
  let cosR: Double, sinR: Double
  /// The way the climb sets off, on the real map: ground behind the foot gives way to the sea the bridge crosses.
  let setOffX: Double, setOffY: Double
  let roadDistance: Grid<Float>
  /// How far the surveyed road sits above the DEM nearby, so the ground rises with it rather than banking up to it.
  let roadLift: Grid<Float>
  /// The island's extent on Aeolia's map.
  public let minX: Double, minY: Double, maxX: Double, maxY: Double

  /// Real ground stays within this far of the road, give or take the coastline's wander, then falls to the seabed.
  static let landM = 1500.0, shoreM = 2300.0
  static let seabedM = -30.0

  struct Placement {
    let id: String, bridgehead: String, bridge: BridgeKind, bridgeName: String
    /// The foot, in kilometres on Aeolia's map.
    let foot: (Double, Double)
    /// Which way the climb sets off on Aeolia's map, degrees counter-clockwise from east: away from the bridge.
    let heading: Double
    let footElevationM: Double?
    /// Ground behind the foot falls away to the sea the bridge crosses; an imported island has no bridge.
    var fadesBehind = true
  }

  /// The islands and their bridges, at the bridgeheads `spec/composites/aeolia-world-design.md` reserves.
  static let placements = [
    Placement(id: "ventoux-bedoin", bridgehead: "east-bay", bridge: .viaduct, bridgeName: "Vent Viaduct",
              foot: (13.6, 7.0), heading: 20, footElevationM: nil),
    Placement(id: "alpe-dhuez", bridgehead: "east-cross", bridge: .cableStayed, bridgeName: "Oisans Bridge",
              foot: (15.4, -2.6), heading: -10, footElevationM: 140),
    Placement(id: "stelvio-prato", bridgehead: "north-bay", bridge: .girder, bridgeName: "North Bay Bridge",
              foot: (-1.2, 13.2), heading: 90, footElevationM: 18),
    Placement(id: "koppenberg", bridgehead: "saltpans", bridge: .causeway, bridgeName: "Saltpans Causeway",
              foot: (-9.0, -10.6), heading: -150, footElevationM: nil),
  ]

  public static let all: [ClimbIsland] = placements.compactMap { p in
    ClimbData.load(p.id).map { ClimbIsland(p, climb: $0) }
  }

  init(_ p: Placement, climb: ClimbData) {
    id = p.id
    self.climb = climb
    bridgehead = p.bridgehead
    bridge = p.bridge
    bridgeName = p.bridgeName
    footX = p.foot.0 * 1000
    footY = p.foot.1 * 1000
    let road = climb.road
    elevationShift = p.footElevationM.map { $0 - road[0].elevationM } ?? 0
    // The climb's first kilometre sets off along `heading`.
    let ahead = road[min(road.count - 1, 100)]
    let real = atan2(ahead.y - road[0].y, ahead.x - road[0].x)
    setOffX = p.fadesBehind ? cos(real) : 0
    setOffY = p.fadesBehind ? sin(real) : 0
    let rotation = p.heading * .pi / 180 - real
    cosR = cos(rotation)
    sinR = sin(rotation)
    let field = RoadField(road, ground: climb.height, bounds: climb.bounds)
    roadDistance = field.distance
    roadLift = field.lift
    let b = climb.bounds
    var xs: [Double] = [], ys: [Double] = []
    for (lx, ly) in [(b.minX, b.minY), (b.maxX, b.minY), (b.minX, b.maxY), (b.maxX, b.maxY)] {
      let w = Self.toWorld(lx, ly, origin: road[0], foot: (footX, footY), cos: cosR, sin: sinR)
      xs.append(w.0)
      ys.append(w.1)
    }
    minX = xs.min()!
    maxX = xs.max()!
    minY = ys.min()!
    maxY = ys.max()!
  }

  static func toWorld(_ x: Double, _ y: Double, origin: RoadSample, foot: (Double, Double), cos c: Double,
                      sin s: Double) -> (Double, Double) {
    let dx = x - origin.x, dy = y - origin.y
    return (foot.0 + dx * c - dy * s, foot.1 + dx * s + dy * c)
  }

  /// A point on the real climb's map, on Aeolia's.
  public func world(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
    let w = Self.toWorld(x, y, origin: climb.road[0], foot: (footX, footY), cos: cosR, sin: sinR)
    return (w.0, w.1)
  }

  /// A point on Aeolia's map, on the real climb's.
  func local(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
    let dx = x - footX, dy = y - footY, o = climb.road[0]
    return (o.x + dx * cosR + dy * sinR, o.y - dx * sinR + dy * cosR)
  }

  public func contains(x: Double, y: Double) -> Bool { x >= minX && x <= maxX && y >= minY && y <= maxY }

  /// The island's ground: real near the road, then down a shore to the seabed. Nil off its extent.
  public func height(x: Double, y: Double) -> Double? {
    guard contains(x: x, y: y) else { return nil }
    let p = local(x, y)
    guard let real = climb.height(x: p.x, y: p.y), let distance = roadDistance.bilinear(x: p.x, y: p.y) else { return nil }
    let wander = Noise.fbm(x / 1400, y / 1400, octaves: 3, seed: 0xC11B) * 700
    let o = climb.road[0]
    let behind = (p.x - o.x) * setOffX + (p.y - o.y) * setOffY
    let lift = (roadLift.bilinear(x: p.x, y: p.y) ?? 0) * smoothstep(900, 60, distance)
    let land = smoothstep(Self.shoreM, Self.landM, distance + wander) * smoothstep(-1300, -250, behind + wander * 0.3)
    return Self.seabedM + (real + lift + elevationShift - Self.seabedM) * land
  }

  /// The real ground at a point, shifted as the road is, without the shore falling to the seabed: maps shade the
  /// island's relief from this, so its coast doesn't read as a cliff. Nil off its survey.
  public func groundHeight(x: Double, y: Double) -> Double? {
    guard contains(x: x, y: y) else { return nil }
    let p = local(x, y)
    return climb.height(x: p.x, y: p.y).map { $0 + elevationShift }
  }

  public func cover(x: Double, y: Double) -> ClimbCover {
    guard contains(x: x, y: y) else { return .unknown }
    let p = local(x, y)
    return climb.coverClass(x: p.x, y: p.y)
  }

  /// The climb's road on Aeolia's map, foot to top, shifted heights.
  public var road: [RoadSample] {
    climb.road.map { s in
      let w = world(s.x, s.y)
      return RoadSample(x: w.x, y: w.y, elevationM: s.elevationM + elevationShift)
    }
  }
}
