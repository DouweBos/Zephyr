import Foundation

/// Shapes one point of Aeolia's ground from its design, for `AeoliaLand`'s grid: regions, then ridges, valleys, lakes
/// and flats, then the coast.
nonisolated struct Shaper: Sendable {
  let coast: AeoliaLand.Coast
  let islets: [AeoliaLand.Coast]
  let regions: [AeoliaLand.Region]
  let fallback: AeoliaDesign.Region
  let ridges: [AeoliaLand.Ridge]
  let waters: [AeoliaLand.Water]
  let lakes: [AeoliaLand.Lake]
  let flats: [AeoliaDesign.Flat]

  /// Regions blend into each other over this far either side of their edge, metres.
  static let regionBlend = 700.0
  static let biomes = AeoliaDesign.Biome.allCases
  /// Fine relief by biome, metres: flat polders and marsh, hummocky dunes, broken rock up high.
  static let detail: [AeoliaDesign.Biome: Double] = [
    .meadow: 2.5, .polder: 0.12, .dunes: 2.0, .marsh: 0.15, .fields: 2.5, .heath: 3, .vineyard: 2.5, .forest: 6, .alpine: 16,
  ]

  /// The regions' numbers laid out flat, so the hot loop copies nothing that's reference counted.
  struct Flat: Sendable {
    let base: Double, relief: Double, scale: Double, forest: Double, detail: Double, biome: Int, weight: Double
  }

  func flatRegions() -> [Flat] {
    regions.map { Flat(base: $0.plan.base, relief: $0.plan.relief, scale: $0.plan.scale * 1000, forest: $0.plan.forest,
                       detail: Self.detail[$0.plan.biome] ?? 2, biome: $0.biome, weight: $0.plan.weight) }
  }

  func cell(_ x: Double, _ y: Double, into out: UnsafeMutablePointer<Float>, flat: [Flat], shapes: [Polygon]) {
    let seed = AeoliaLand.seed
    // Regions: each one's level and roll, weighted by how far inside it the point is.
    var total = 0.0, h = 0.0, detail = 0.0, forest = 0.0
    flat.withUnsafeBufferPointer { flat in
      for k in 0..<flat.count {
        let d = shapes[k].distance(x, y, beyond: Self.regionBlend * 2)
        let r = flat[k]
        let w = smoothstep(-Self.regionBlend, Self.regionBlend, d) * r.weight
        guard w > 0 else { continue }
        let roll = Noise.fbm(x / r.scale, y / r.scale, octaves: 4, seed: seed &+ 1 &+ UInt64(k)) * 0.5 + 0.5
        h += w * (r.base + r.relief * roll)
        detail += w * r.detail
        forest += w * r.forest
        out[AeoliaLand.Channel.biomes + r.biome] += Float(w)
        total += w
      }
    }
    if total < 1 {
      let w = 1 - total, r = fallback
      let roll = Noise.fbm(x / (r.scale * 1000), y / (r.scale * 1000), octaves: 4, seed: seed &+ 1) * 0.5 + 0.5
      h += w * (r.base + r.relief * roll)
      detail += w * (Self.detail[r.biome] ?? 2)
      forest += w * r.forest
      out[AeoliaLand.Channel.biomes] += Float(w)
      total = 1
    }
    h /= total
    detail /= total
    forest /= total
    for b in 0..<Self.biomes.count { out[AeoliaLand.Channel.biomes + b] /= Float(total) }
    // Ridges and knolls: cones from their crests, their flanks wandering so they don't read as drawn lines.
    let wander = 1 + 0.28 * Noise.fbm(x / 650, y / 650, octaves: 3, seed: seed &+ 3)
    for ridge in ridges {
      guard !ridge.line.isFar(x, y, margin: ridge.reach) else { continue }
      let (d, segment, t) = ridge.line.nearest(x, y)
      let crest = ridge.crest(segment, t)
      let cone = crest - ridge.slope * d * wander / 1000
      guard cone > h - 60 else { continue }
      let rough = Noise.ridged(x / 900, y / 900, seed: seed &+ 4) * min(1, crest / 900) * 90
      h = Shapes.smoothMax(h, cone + rough * smoothstep(crest, crest * 0.5, crest - cone), k: 60)
    }
    h = valleys(x, y, h)
    h = lakesAndFlats(x, y, h)
    let (shaped, inland) = shore(x, y, h)
    out[AeoliaLand.Channel.height] = Float(shaped)
    out[AeoliaLand.Channel.detail] = Float(detail * smoothstep(-20, 120, inland))
    out[AeoliaLand.Channel.coast] = Float(inland)
    out[AeoliaLand.Channel.forest] = Float(forest)
  }

  /// Rivers cut valleys down to just above their water, the sides easing back to the land.
  func valleys(_ x: Double, _ y: Double, _ ground: Double) -> Double {
    var h = ground
    for water in waters {
      guard let valley = water.valley, !water.line.isFar(x, y, margin: valley.floor + valley.side) else { continue }
      let (d, segment, t) = water.line.nearest(x, y)
      let floor = water.level(segment, t) + 1.5
      guard h > floor else { continue }
      h = floor + (h - floor) * smoothstep(valley.floor, valley.floor + valley.side, d)
    }
    return h
  }

  func lakesAndFlats(_ x: Double, _ y: Double, _ ground: Double) -> Double {
    var h = ground
    for lake in lakes {
      let d = lake.shape.distance(x, y, beyond: 300)
      guard d > -300 else { continue }
      if d > 0 {
        h = min(h, lake.level - 1 - 6 * smoothstep(0, 220, d))
      } else {
        // A shore that rises from the water, holding it in, steepening away from it so the lake shows from the land above.
        h = min(max(h, lake.level + 0.5 - d * 0.02), lake.level + 0.8 + d * d * 0.0011)
      }
    }
    let wander = 1 + Noise.fbm(x / 770, y / 770, octaves: 3, seed: 0xBA75) * 0.35
    for flat in flats {
      let d = hypot(x / 1000 - flat.x, y / 1000 - flat.y) * wander
      h += (flat.level - h) * smoothstep(flat.outer, flat.inner, d)
    }
    return h
  }

  /// The land meeting the sea by the nearest stretch of coast's kind (the island's or an islet's), and how far inland
  /// the point is, metres.
  func shore(_ x: Double, _ y: Double, _ ground: Double) -> (Double, Double) {
    let (coast, raw, edge, t) = AeoliaLand.shoreline(x, y, coast: coast, islets: islets)
    let n = coast.kinds.count
    let next = (edge + 1) % n
    let dyke = coast.kinds[edge] == .dyke && coast.kinds[next] == .dyke
    let d = raw + (dyke ? 0 : Noise.fbm(x / 900, y / 900, octaves: 3, seed: AeoliaLand.seed &+ 5) * 60)
    let cliff = coast.heights[edge] + (coast.heights[next] - coast.heights[edge]) * t
    func land(_ kind: AeoliaDesign.CoastKind) -> Double {
      switch kind {
      case .beach: return ground + (1.4 - ground) * smoothstep(900, 60, d)
      case .flat: return ground + (0.9 - ground) * smoothstep(500, 30, d)
      case .dune: return ground + (2.5 - ground) * smoothstep(250, 20, d)
      case .dyke: return ground
      case .cliff:
        // A cliff top at its height out to the edge, then a sheer drop over the last 70 m.
        let top = max(ground * smoothstep(0, 600, d), cliff * smoothstep(1200, 400, d))
        return max(ground, top) * smoothstep(0, 70, d) + (-1) * (1 - smoothstep(0, 70, d))
      }
    }
    let a = land(coast.kinds[edge]), b = land(coast.kinds[next])
    let onLand = a + (b - a) * (t < 0.5 ? 0 : (t - 0.5) * 2)
    // Steepness blends along the edge so the seabed has no seams where coast kinds meet.
    let steep = (coast.kinds[edge] == .cliff ? 1 - t : 0) + (coast.kinds[next] == .cliff ? t : 0)
    if d >= 0 {
      // The last few tens of metres slope into the water.
      return (-1 + (onLand + 1) * smoothstep(0, 50 - 42 * steep, d), d)
    }
    let depth = smoothstep(0, 1600 - 1200 * steep, -d)
    return (-1 + (AeoliaLand.seabed + 1) * depth, d)
  }
}
