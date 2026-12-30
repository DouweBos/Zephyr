import Foundation

/// Aeolia's ground shaped from its design: regions set the level and roll of the land, ridges and knolls rise over
/// it, rivers cut valleys and lakes fill hollows, towns sit on their flats, and the coast meets the sea as a beach,
/// a cliff, dunes or a dyke. The broad shape is computed once on a 40 m grid; channels and fine detail are read exactly.
nonisolated final class AeoliaLand: Sendable {
  static let shared = AeoliaLand(.aeolia)

  /// Grid channels: height, detail amplitude, metres inland of the coast, then a weight per biome and the forest share.
  enum Channel {
    static let height = 0, detail = 1, coast = 2, biomes = 3
    static let forest = biomes + AeoliaDesign.Biome.allCases.count
    static let count = forest + 1
  }

  static let extent = (minX: -25_000.0, minY: -12_500.0, maxX: 13_500.0, maxY: 12_500.0)
  static let step = 40.0
  static let seabed = -30.0
  static let seed: UInt64 = 0xAE0_11B

  struct Coast: Sendable {
    let shape: Polygon
    let kinds: [AeoliaDesign.CoastKind]
    let heights: [Double]
  }

  struct Region: Sendable {
    let plan: AeoliaDesign.Region
    let shape: Polygon?
    let biome: Int
  }

  struct Ridge: Sendable {
    let line: Polyline
    let crests: [Double]
    let slope: Double
    /// How far out its flanks reach before meeting sea level, metres.
    var reach: Double { (crests.max() ?? 0) / slope * 1000 }

    func crest(_ segment: Int, _ t: Double) -> Double {
      crests.withUnsafeBufferPointer { c in c[segment] + (c[min(c.count - 1, segment + 1)] - c[segment]) * t }
    }
  }

  struct Water: Sendable {
    let name: String
    let line: Polyline
    let levels: [Double]
    let widths: [Double]
    let canal: Bool
    let valley: (floor: Double, side: Double)?

    func level(_ segment: Int, _ t: Double) -> Double {
      levels[segment] + (levels[min(levels.count - 1, segment + 1)] - levels[segment]) * t
    }

    func width(_ segment: Int, _ t: Double) -> Double {
      widths[segment] + (widths[min(widths.count - 1, segment + 1)] - widths[segment]) * t
    }
  }

  struct Lake: Sendable {
    let shape: Polygon
    let level: Double
  }

  let design: AeoliaDesign
  let coast: Coast
  /// Offshore land, each islet a coast of its own.
  let islets: [Coast]
  let regions: [Region]
  let ridges: [Ridge]
  let waters: [Water]
  let lakes: [Lake]
  let clearings: [(x: Double, y: Double, r: Double)]
  /// The harbour towns' centres, metres: their fronts are quays.
  let harbours: [(x: Double, y: Double)]
  let grid: Field
  /// A harbour's front reaches this far from its town's centre, metres, fading over the outer 40%.
  static let harbourReach = 700.0
  /// The apron's level behind a quay and the basin's depth in front of it, metres: boats tie up at a wall.
  static let apronLevel = 1.4, basinDepth = -3.5
  /// How far inland of the coast line a flat shore reaches the sea, metres: where a harbour's wall stands.
  static let quayInland = 22.0

  /// `grid`, when given, is this design's grid as built before (the island editor keeps them on disk).
  init(_ design: AeoliaDesign, grid cached: Field? = nil) {
    self.design = design
    coast = Self.smoothCoast(design.coast)
    islets = design.islets.filter { $0.coast.count >= 3 }.map { Self.smoothCoast($0.coast) }
    let biomes = AeoliaDesign.Biome.allCases
    regions = design.regions.map {
      Region(plan: $0, shape: Polygon(km: $0.polygon), biome: biomes.firstIndex(of: $0.biome) ?? 0)
    }
    ridges = design.ridges.map { r in
      Ridge(line: Polyline(r.line.map { (x: $0[0] * 1000, y: $0[1] * 1000) }), crests: r.line.map { $0[2] }, slope: r.slope)
    }
    waters = design.rivers.map { r in
      Water(name: r.name, line: Polyline(r.line.map { (x: $0[0] * 1000, y: $0[1] * 1000) }), levels: r.line.map { $0[2] },
            widths: r.line.map { $0[3] }, canal: r.kind == .canal,
            valley: r.valley.count == 2 ? (r.valley[0], r.valley[1]) : nil)
    }
    lakes = design.lakes.map { Lake(shape: Polygon(km: $0.polygon), level: $0.level) }
    clearings = design.clearings.map { (x: $0[0] * 1000, y: $0[1] * 1000, r: $0[2] * 1000) }
    let harbourIDs = Set(design.towns.filter { $0.count > 1 && $0[1] == "harbour" }.map { $0[0] })
    harbours = design.junctions.filter { harbourIDs.contains($0.id) }.map { (x: $0.x * 1000, y: $0.y * 1000) }
    if let cached {
      grid = cached
      return
    }
    let e = Self.extent
    let shaper = Shaper(coast: coast, islets: islets, regions: regions, fallback: design.default, ridges: ridges,
                        waters: waters.filter { !$0.canal }, lakes: lakes, flats: design.flats)
    let flat = shaper.flatRegions(), shapes = regions.compactMap(\.shape)
    grid = Field(minX: e.minX, minY: e.minY, maxX: e.maxX, maxY: e.maxY, step: Self.step, channels: Channel.count) {
      shaper.cell($0, $1, into: $2, flat: flat, shapes: shapes)
    }
  }

  /// The coast as a smooth closed curve, each point keeping its stretch's kind and cliff height.
  static func smoothCoast(_ points: [AeoliaDesign.CoastPoint]) -> Coast {
    var shape: [(x: Double, y: Double)] = [], kinds: [AeoliaDesign.CoastKind] = [], heights: [Double] = []
    let n = points.count
    for i in 0..<n {
      let p0 = points[(i + n - 1) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
      // Dykes run straight; everything else curves through its points.
      let straight = p1.kind == .dyke && p2.kind == .dyke
      for k in 0..<8 {
        let t = Double(k) / 8
        func cr(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
          straight ? b + (c - b) * t
            : 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
        }
        shape.append((x: cr(p0.x, p1.x, p2.x, p3.x) * 1000, y: cr(p0.y, p1.y, p2.y, p3.y) * 1000))
        kinds.append(t < 0.5 ? p1.kind : p2.kind)
        heights.append(p1.height + (p2.height - p1.height) * t)
      }
    }
    return Coast(shape: Polygon(shape), kinds: kinds, heights: heights)
  }

  /// How far out to sea an islet still shapes the seabed, metres: past the deepest shelf (Shaper.shore).
  static let isletReach = 1_700.0

  /// The shore a point belongs to: the coast or islet it lies deepest inside (or nearest to, at sea), so the land is
  /// their union. Its signed distance, nearest edge and share along it, as `Polygon.signedDistance`.
  static func shoreline(_ x: Double, _ y: Double, coast: Coast, islets: [Coast])
    -> (ring: Coast, distance: Double, edge: Int, t: Double) {
    var ring = coast, best = coast.shape.signedDistance(x, y)
    let m = isletReach
    for islet in islets {
      let s = islet.shape
      guard x > s.minX - m, x < s.maxX + m, y > s.minY - m, y < s.maxY + m else { continue }
      let d = s.signedDistance(x, y)
      if d.distance > best.distance { best = d; ring = islet }
    }
    return (ring, best.distance, best.edge, best.t)
  }

  // MARK: Reading the ground

  /// The ground before any road is cut in: the grid's shape, its fine detail, and river and canal channels.
  func height(x: Double, y: Double) -> Double { harbourFront(x, y, channels(x, y, ground(x: x, y: y))) }

  /// In a harbour town the land runs flat at quay height to the water's edge and the sea is dredged deep in front,
  /// so its quays stand at a wall with boats alongside rather than on a beach.
  func harbourFront(_ x: Double, _ y: Double, _ h: Double) -> Double {
    let reach = Self.harbourReach
    for town in harbours where abs(town.x - x) < reach && abs(town.y - y) < reach {
      let w = smoothstep(reach, reach * 0.6, hypot(town.x - x, town.y - y))
      guard w > 0 else { continue }
      // The wall stands where the flat shore met the sea (Shaper.shore), so the waterline stays put.
      let d = inland(x: x, y: y) - Self.quayInland
      if d >= 0 {
        return h + (max(h, Self.apronLevel) - h) * w * smoothstep(-1, 3, d) * smoothstep(45, 15, d)
      }
      return h + (min(h, Self.basinDepth) - h) * w * smoothstep(-1, -9, d) * smoothstep(-240, -140, d)
    }
    return h
  }

  /// How much a point lies on a sea cliff's face or brink (0 to 1): near a cliff stretch of the coast.
  func seaCliff(x: Double, y: Double) -> Double {
    let inland = inland(x: x, y: y)
    guard inland < 170, inland > -40 else { return 0 }
    let (ring, _, edge, t) = Self.shoreline(x, y, coast: coast, islets: islets)
    let next = (edge + 1) % ring.kinds.count
    let steep = (ring.kinds[edge] == .cliff ? 1 - t : 0) + (ring.kinds[next] == .cliff ? t : 0)
    return steep * smoothstep(170, 100, inland)
  }

  /// The grid's shape and its fine detail, before the channels.
  func ground(x: Double, y: Double) -> Double {
    guard grid.contains(x, y) else { return Self.seabed }
    var h = grid.smooth(x, y)
    let amplitude = grid.value(x, y, channel: Channel.detail)
    if amplitude > 0.01 {
      h += Noise.fbm(x / 55, y / 55, octaves: 3, seed: Self.seed &+ 2) * amplitude
    }
    return h
  }

  /// Rivers and canals cut their beds below their water.
  func channels(_ x: Double, _ y: Double, _ ground: Double) -> Double {
    var h = ground
    for water in waters where !water.line.isFar(x, y, margin: 60) {
      let (d, segment, t) = water.line.nearest(x, y)
      let width = water.width(segment, t)
      guard width > 0, d < width / 2 + 40 else { continue }
      let level = water.level(segment, t)
      let bed = level - (water.canal ? 1.2 : min(2.5, 0.8 + width * 0.06))
      h = min(h, bed + max(0, d - width * 0.3) * 0.45)
    }
    return h
  }

  /// Metres out from the nearest lake's edge (negative in it), up to `beyond`.
  func lakeDistance(x: Double, y: Double, beyond: Double) -> Double {
    lakes.map { -$0.shape.distance(x, y, beyond: beyond) }.min() ?? beyond
  }

  /// The water's surface where a river, canal or lake lies, metres; nil on dry land and at sea.
  func waterLevel(x: Double, y: Double) -> Double? {
    for lake in lakes where lake.shape.distance(x, y, beyond: 60) > -40 { return lake.level }
    for water in waters where !water.line.isFar(x, y, margin: 40) {
      let (d, segment, t) = water.line.nearest(x, y)
      let width = water.width(segment, t)
      if width > 0, d < width / 2 + 6 { return water.level(segment, t) }
    }
    return nil
  }

  /// How much of each biome a point is, summing to 1.
  func biome(_ biome: AeoliaDesign.Biome, x: Double, y: Double) -> Double {
    let index = AeoliaDesign.Biome.allCases.firstIndex(of: biome) ?? 0
    return grid.value(x, y, channel: Channel.biomes + index)
  }

  /// Metres inland from the shore; negative out at sea.
  func inland(x: Double, y: Double) -> Double { grid.value(x, y, channel: Channel.coast) }

  /// How much of a point is woodland (0 to 1): the region's share, in clumps, thinning at the tree line, never in water
  /// or a clearing.
  func forest(x: Double, y: Double, elevationM: Double) -> Double {
    let share = grid.value(x, y, channel: Channel.forest)
    guard share > 0.005 else { return 0 }
    let clumps = Noise.fbm(x / 900, y / 900, octaves: 3, seed: Self.seed &+ 9) * 0.5 + 0.5
    var w = smoothstep(1.05 - share - 0.12, 1.05 - share + 0.12, clumps)
    w *= smoothstep(1250, 1050, elevationM) * smoothstep(3, 8, elevationM)
    for c in clearings where abs(c.x - x) < c.r && abs(c.y - y) < c.r { w *= smoothstep(c.r * 0.6, c.r, hypot(c.x - x, c.y - y)) }
    if waterLevel(x: x, y: y) != nil { return 0 }
    return w
  }
}
