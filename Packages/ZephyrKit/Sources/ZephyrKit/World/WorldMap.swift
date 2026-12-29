import Foundation
import Synchronization

/// Which way to go at the next junction when riding free.
nonisolated public enum Turn: String, Codable, CaseIterable, Sendable {
  case left, straight, right
}

/// The nearest road to a point on the island.
nonisolated public struct RoadHit: Sendable {
  /// Horizontal distance to the road's centre line, metres.
  public let distanceM: Double
  public let elevationM: Double
  /// Which side: positive to the right of the road's direction of travel.
  public let side: Double
  /// The road's direction there, radians counter-clockwise from east.
  public let heading: Double
  /// Which road, by id.
  public let road: Int
  /// Half the road's width there, metres.
  public let halfWidth: Double
  /// What the road is made of there.
  public let surface: RoadSurface
  /// Whether the road is on a bridge there.
  public var bridge = false
  /// Metres along the road from its `from` end to the nearest point.
  public var alongM = 0.0
  /// How much further out the verge begins here for a fietspad beside the road (a polder road's right side).
  public var pathVergeM = 0.0

  /// Distance from the centre line as it would be beside a main road with the same verge, so verge, bank and scenery
  /// rules made for main roads fit lanes, tracks and the boardwalk too.
  public var roadsideM: Double {
    distanceM - surface.vergeM(halfWidth: halfWidth) - pathVergeM + RoadSurface.asphalt.vergeM(halfWidth: WorldMap.roadHalfWidth)
  }
}

/// Aeolia: the island's ground, roads and junctions, generated on the device the same way every time, with the
/// rider's imported routes moored off it.
nonisolated public final class WorldMap: Sendable {
  /// The world rides happen in, built on first use with the imported routes it was given.
  public static var aeolia: WorldMap {
    shared.withLock { state in
      if let world = state.world { return world }
      let world = WorldMap(imported: state.imported)
      state.world = world
      return world
    }
  }

  private static let shared = Mutex<(world: WorldMap?, imported: [ClimbData])>((nil, []))

  /// Moors these imported routes off Aeolia: the world is rebuilt with them on its next use. Rides under way keep the
  /// world they started in.
  public static func moor(_ imported: [ClimbData]) {
    shared.withLock { state in
      guard state.imported.map(\.id) != imported.map(\.id) else { return }
      state.imported = imported
      state.world = nil
    }
  }

  public let junctions: [Junction]
  public let roads: [Road]
  /// The classic climbs' islands off the coast, each joined to a coast junction by its bridge.
  public let islands: [ClimbIsland]
  /// Bridges carried in the air, by road id: the ground isn't raised to them.
  public let decks: [Int: BridgeKind]
  /// Timed sprints, climbs and sectors (`SegmentLayout`).
  public let segments: [Segment]
  /// Aeolia's ground shaped to its roads.
  let fit: RoadFit
  /// Grassy banks and cuttings beside the roads.
  let banks: RoadBanks
  private let index: [Int64: [SegmentRef]]

  struct SegmentRef: Sendable {
    let road: Int
    let sample: Int
  }

  /// Road surface half-width, metres: two lanes and a red cycle lane each side.
  public static let roadHalfWidth = 4.6
  /// Ground under the road and its verges is level with it out to here, then eases back to the hillside.
  public static let shoulderM = 9.0
  static let reachM = 90.0
  static let cellM = 64.0

  /// A world of its own with these imported routes moored off it; rides use `aeolia`.
  public init(imported: [ClimbData] = []) {
    let aeolia = RoadBuilder.junctions()
    islands = ClimbIsland.all + ClimbIsland.moored(imported, clearOf: ClimbIsland.all)
    junctions = aeolia + islands.flatMap(\.junctions)
    let local = RoadBuilder.roads(junctions: aeolia)
    fit = RoadFit(roads: local)
    let links = ClimbIsland.roads(islands, junctions: junctions, firstID: local.count)
    roads = local + links.roads
    decks = links.decks
    segments = SegmentLayout.place(roads: roads, islands: islands)
    banks = RoadBanks(junctions: junctions, roads: roads, islands: islands)
    var index: [Int64: [SegmentRef]] = [:]
    for road in roads {
      for i in 0..<(road.samples.count - 1) {
        let a = road.samples[i], b = road.samples[i + 1]
        let minX = Self.cell(min(a.x, b.x) - Self.reachM), maxX = Self.cell(max(a.x, b.x) + Self.reachM)
        let minY = Self.cell(min(a.y, b.y) - Self.reachM), maxY = Self.cell(max(a.y, b.y) + Self.reachM)
        for cx in minX...maxX {
          for cy in minY...maxY { index[Self.key(cx, cy), default: []].append(SegmentRef(road: road.id, sample: i)) }
        }
      }
    }
    self.index = index
  }

  static func cell(_ v: Double) -> Int { Int(floor(v / cellM)) }
  static func key(_ cx: Int, _ cy: Int) -> Int64 { Int64(cx) << 32 | Int64(UInt32(bitPattern: Int32(cy))) }

  public func junction(_ id: String) -> Junction? { junctions.first { $0.id == id } }

  /// The road nearest to a point, if one is within `reachM`.
  public func nearestRoad(x: Double, y: Double) -> RoadHit? {
    guard let refs = index[Self.key(Self.cell(x), Self.cell(y))] else { return nil }
    var best: RoadHit?
    for ref in refs {
      let samples = roads[ref.road].samples
      let a = samples[ref.sample], b = samples[ref.sample + 1]
      let ex = b.x - a.x, ey = b.y - a.y
      let length2 = max(1e-9, ex * ex + ey * ey)
      let t = min(1, max(0, ((x - a.x) * ex + (y - a.y) * ey) / length2))
      let px = a.x + ex * t, py = a.y + ey * t
      let distance = hypot(x - px, y - py)
      if distance < (best?.distanceM ?? Self.reachM) {
        let along = (Double(ref.sample) + t) * Route.spacing
        let side = ex * (y - a.y) - ey * (x - a.x) < 0 ? 1.0 : -1.0
        best = RoadHit(distanceM: distance, elevationM: a.elevationM + (b.elevationM - a.elevationM) * t, side: side,
                       heading: atan2(ey, ex), road: ref.road, halfWidth: roads[ref.road].halfWidth(at: along),
                       surface: roads[ref.road].surface(at: along), bridge: roads[ref.road].isBridge(at: along), alongM: along,
                       pathVergeM: roads[ref.road].pathVergeM(at: along, side: side))
      }
    }
    return best
  }

  /// The ground with the roads cut in: level beside them, then easing back to the hillside like a cutting or bank.
  public func height(x: Double, y: Double) -> Double {
    let raw = terrain(x: x, y: y)
    guard let road = nearestRoad(x: x, y: y) else { return raw }
    // Under a bridge the sea, the river or the valley floor stays where it is.
    if decks[road.road] != nil || road.bridge, raw < road.elevationM - 1.5 { return raw }
    let onClimb = islands.contains { $0.contains(x: x, y: y) }
    let banked = banks.bank(x, y, road: road, roadClass: roads[road.road].roadClass, raw: raw, onClimb: onClimb)
    let dz = abs(raw - road.elevationM)
    // Where a banked stretch runs below the hillside, the cutting's wall stands steeper (about 30 degrees at most).
    let easy = 12 + dz * 1.6, steep = 4 + dz * 1.8
    let cut = raw > road.elevationM ? banked.cut : 0
    let bank = Self.shoulderM + min(Self.reachM - Self.shoulderM, easy + (steep - easy) * cut)
    let w = smoothstep(bank, Self.shoulderM, road.roadsideM)
    // Beside the boardwalk the ground sinks under the marsh water.
    let sink = road.surface == .boardwalk ? 0.85 : 0.12
    // The harbours' basins again, so their wall stands at the quay's edge rather than down the road's bank.
    return harbourBasin(x: x, y: y, ground: raw + (road.elevationM - sink - raw) * w + banked.rise)
  }

  /// How fully a point lies in a polder road's roadside ditch (0 to 1).
  public func roadsideDitch(x: Double, y: Double) -> Double {
    guard let road = nearestRoad(x: x, y: y) else { return 0 }
    let onClimb = islands.contains { $0.contains(x: x, y: y) }
    return banks.ditch(x, y, road: road, roadClass: roads[road.road].roadClass, onClimb: onClimb)
  }

  /// Roadside metres (`RoadHit.roadsideM`) down the middle of a polder road's ditch, and its water over the bed.
  public static let ditchMiddleM = RoadBanks.ditchMiddleM
  public static let ditchWaterM = RoadBanks.ditchM.water

  /// The ground before any road is cut into it: Aeolia, or a climb island where one rises higher.
  public func terrain(x: Double, y: Double) -> Double {
    let land = AeoliaLand.shared
    var h = land.harbourFront(x, y, land.channels(x, y, fit.fit(x, y, ground: land.ground(x: x, y: y))))
    for island in islands { if let ih = island.height(x: x, y: y), ih > h { h = ih } }
    return harbourBasin(x: x, y: y, ground: h)
  }

  /// The climb island a point is on, if any.
  public func island(x: Double, y: Double) -> ClimbIsland? {
    islands.first { $0.contains(x: x, y: y) && ($0.height(x: x, y: y) ?? -1) > IslandTerrain.height(x: x, y: y) }
  }

  // MARK: - Getting around

  public func samples(_ traversal: Traversal) -> [RoadSample] {
    let samples = roads[traversal.road].samples
    return traversal.forward ? samples : samples.reversed()
  }

  public func end(of traversal: Traversal) -> String {
    traversal.forward ? roads[traversal.road].to : roads[traversal.road].from
  }

  public func start(of traversal: Traversal) -> String {
    traversal.forward ? roads[traversal.road].from : roads[traversal.road].to
  }

  /// Every way out of a junction.
  public func departures(from junction: String) -> [Traversal] {
    roads.flatMap { road -> [Traversal] in
      var out: [Traversal] = []
      if road.from == junction { out.append(Traversal(road: road.id, forward: true)) }
      if road.to == junction { out.append(Traversal(road: road.id, forward: false)) }
      return out
    }
  }

  /// The road taken at the end of `traversal` for a turn: the sharpest left, the straightest on, or the sharpest right.
  /// Going back the way you came is only for dead ends.
  public func next(after traversal: Traversal, turn: Turn) -> Traversal {
    let arriving = samples(traversal)
    let inHeading = heading(arriving[arriving.count - 1], from: arriving[max(0, arriving.count - 6)])
    let options = departures(from: end(of: traversal)).filter { $0.road != traversal.road }
    guard !options.isEmpty else { return Traversal(road: traversal.road, forward: !traversal.forward) }
    let scored = options.map { option -> (Traversal, Double) in
      let leaving = samples(option)
      let outHeading = heading(leaving[min(leaving.count - 1, 5)], from: leaving[0])
      return (option, remainder(outHeading - inHeading, 2 * .pi))
    }
    switch turn {
    case .left: return scored.max { $0.1 < $1.1 }!.0
    case .right: return scored.min { $0.1 < $1.1 }!.0
    case .straight: return scored.min { abs($0.1) < abs($1.1) }!.0
    }
  }

  /// Heading in radians, counter-clockwise from east.
  func heading(_ b: RoadSample, from a: RoadSample) -> Double { atan2(b.y - a.y, b.x - a.x) }

  /// A ride along these roads in order, as a route.
  public func route(id: String, name: String, style: RouteStyle, through traversals: [Traversal], isLoop: Bool) -> Route {
    var samples: [RoadSample] = []
    var laid: [SurfaceStretch] = []
    var joins: [Double] = []
    var roadM = 0.0
    for traversal in traversals {
      // Along the curve the road is drawn on, not its samples' chords.
      let curve = RoadCurve.dense(roads[traversal.road].samples, steps: RoadCurve.routeSteps)
      let next = traversal.forward ? curve : curve.reversed()
      let offset = roadM
      roadM += roads[traversal.road].lengthM
      joins.append(offset)
      let road = roads[traversal.road]
      for stretch in road.surfaces {
        let a = traversal.forward ? stretch.startM : road.lengthM - stretch.endM
        let b = traversal.forward ? stretch.endM : road.lengthM - stretch.startM
        laid.append(SurfaceStretch(startM: offset + a, endM: offset + b, surface: stretch.surface, name: stretch.name,
                                   halfWidth: stretch.halfWidth))
      }
      samples += samples.isEmpty ? next : Array(next.dropFirst())
    }
    var route = Route(id: id, name: name, style: style, samples: samples, isLoop: isLoop)
    // Road metres to route metres: along the curve, which runs longer than the chords round bends; a loop's points
    // are then spread evenly round it. Each dense sample is one road metre on.
    var arc = [0.0]
    arc.reserveCapacity(samples.count)
    for (a, b) in zip(samples, samples.dropFirst()) { arc.append(arc[arc.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
    let even = isLoop ? route.lengthM / max(1, arc[arc.count - 1]) : 1
    let perStep = Route.spacing / Double(RoadCurve.routeSteps)
    func scale(_ m: Double) -> Double {
      let u = min(Double(arc.count - 1), max(0, m / perStep)), i = min(arc.count - 2, max(0, Int(u)))
      guard arc.count > 1 else { return 0 }
      return min(route.lengthM, (arc[i] + (arc[i + 1] - arc[i]) * (u - Double(i))) * even)
    }
    let scaled = laid.sorted { $0.startM < $1.startM }.map {
      SurfaceStretch(startM: scale($0.startM), endM: scale($0.endM), surface: $0.surface, name: $0.name, halfWidth: $0.halfWidth)
    }
    route.surfaces = SurfaceLayout.cover(scaled, length: route.lengthM)
    route.junctionsM = (isLoop ? joins : Array(joins.dropFirst())).map(scale)
    // Where the route rides back down the road it came up: a dead end's turnaround.
    route.turnaroundsM = traversals.indices.compactMap { k in
      guard k > 0 || isLoop, traversals.count > 1 else { return nil }
      let before = traversals[(k - 1 + traversals.count) % traversals.count], after = traversals[k]
      return before.road == after.road && before.forward != after.forward ? scale(joins[k]) : nil
    }
    route.measureRoom(PavedRoads(Set(traversals.map(\.road)).sorted().map { roads[$0] }))
    route.segments = segments(along: traversals).map {
      RouteSegment(segment: $0.segment, startM: scale($0.startM), endM: scale($0.endM))
    }.sorted { $0.startM < $1.startM }
    return route
  }

  /// Junction ids in order round a loop, as the roads joining each to the next.
  public func traversals(through stops: [String]) -> [Traversal]? {
    var out: [Traversal] = []
    for (a, b) in zip(stops, stops.dropFirst()) {
      // Where two roads join the same junctions, a route takes the one it hasn't ridden yet: out one way, back the other.
      let joins = { (road: Road) in (road.from == a && road.to == b) || (road.from == b && road.to == a) }
      let used = Set(out.map(\.road))
      guard let road = roads.first(where: { joins($0) && !used.contains($0.id) }) ?? roads.first(where: joins) else { return nil }
      out.append(Traversal(road: road.id, forward: road.from == a))
    }
    return out
  }
}
