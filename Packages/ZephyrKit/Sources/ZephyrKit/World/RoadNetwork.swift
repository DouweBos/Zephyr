import Foundation

/// Where roads meet. Positions in metres on the island (x east, y north).
nonisolated public struct Junction: Hashable, Sendable, Identifiable {
  public let id: String
  public let name: String
  public let x: Double
  public let y: Double
  public let elevationM: Double
}

/// A point along a road's centre line.
nonisolated public struct RoadSample: Hashable, Sendable {
  public let x: Double
  public let y: Double
  public let elevationM: Double

  public init(x: Double, y: Double, elevationM: Double) {
    self.x = x
    self.y = y
    self.elevationM = elevationM
  }
}

/// A road between two junctions, sampled every `Route.spacing` metres from `from` to `to`.
nonisolated public struct Road: Hashable, Sendable, Identifiable {
  public let id: Int
  public let name: String
  public let from: String
  public let to: String
  public let samples: [RoadSample]
  /// What it's made of, end to end from `from`, in metres (sample index × `Route.spacing`).
  public internal(set) var surfaces: [SurfaceStretch] = []
  public var lengthM: Double { Double(samples.count - 1) * Route.spacing }
}

/// One way along a road.
nonisolated public struct Traversal: Hashable, Sendable, Codable {
  public let road: Int
  public let forward: Bool
  public init(road: Int, forward: Bool) {
    self.road = road
    self.forward = forward
  }
}

/// The island's roads as drawn: junctions and the bends between them, in kilometres.
nonisolated enum RoadLayout {
  struct Plan {
    let name: String
    let from: String
    let to: String
    let via: [(Double, Double)]
    /// Climbs at an even grade between its junctions, as a pass road does, rather than following the ground.
    var steady = false
  }

  static let junctions: [(id: String, name: String, x: Double, y: Double)] = [
    ("havenmouth", "Havenmouth", 0.0, -8.4),
    ("saltpans", "Saltpans", -5.5, -7.0),
    ("polder-cross", "Polder Cross", -7.5, -2.0),
    ("north-dyke", "North Dyke", -6.5, 4.0),
    ("windmill-corner", "Windmill Corner", -3.8, 1.0),
    ("market", "Market Square", 0.0, -2.5),
    ("beech-crossing", "Beech Crossing", 2.5, 1.5),
    ("north-bay", "North Bay", -1.0, 7.8),
    ("ridge-foot", "Ridge Foot", 4.6, 3.2),
    ("col", "Col du Vent", 6.3, 5.7),
    ("east-bay", "East Bay", 8.9, 3.9),
    ("east-cross", "East Cross", 8.3, -1.0),
    ("lighthouse", "Lighthouse Point", 6.0, -6.6),
  ]

  static let plans: [Plan] = [
    Plan(name: "Harbour Road", from: "havenmouth", to: "saltpans", via: [(-1.6, -8.5), (-3.6, -8.1)]),
    Plan(name: "Saltmarsh Lane", from: "saltpans", to: "polder-cross", via: [(-6.8, -5.4), (-7.0, -3.6)]),
    Plan(name: "Long Dyke", from: "polder-cross", to: "north-dyke", via: [(-8.4, -0.4), (-8.3, 1.6), (-7.6, 3.0)]),
    Plan(name: "Mill Road", from: "north-dyke", to: "windmill-corner", via: [(-5.4, 3.0), (-4.6, 2.0)]),
    Plan(name: "Canal Road", from: "polder-cross", to: "windmill-corner", via: [(-6.2, -1.2), (-5.0, -0.2)]),
    Plan(name: "Market Road", from: "windmill-corner", to: "market", via: [(-2.6, 0.0), (-1.3, -1.4)]),
    Plan(name: "Old Salt Road", from: "saltpans", to: "market", via: [(-4.2, -5.6), (-2.4, -4.6), (-1.0, -3.4)]),
    Plan(name: "Harbour Hill", from: "havenmouth", to: "market", via: [(0.6, -7.0), (-0.2, -5.6), (0.5, -4.0)]),
    Plan(name: "Beech Road", from: "market", to: "beech-crossing", via: [(1.2, -1.6), (1.5, -0.2)]),
    Plan(name: "North Coast Road", from: "north-dyke", to: "north-bay", via: [(-5.6, 5.6), (-3.8, 6.8), (-2.2, 7.5)]),
    Plan(name: "Bay Road", from: "windmill-corner", to: "north-bay", via: [(-3.2, 2.8), (-2.4, 4.6), (-1.8, 6.2)]),
    Plan(name: "Ridgeway", from: "beech-crossing", to: "north-bay", via: [(2.0, 3.2), (1.6, 5.0), (0.4, 6.6)]),
    Plan(name: "Valley Road", from: "beech-crossing", to: "ridge-foot", via: [(3.4, 2.0), (4.0, 2.4)]),
    Plan(name: "Col du Vent, south side", from: "ridge-foot", to: "col",
         via: switchbacks(from: (4.6, 3.2), to: (6.3, 5.7), legs: 18, width: 0.5), steady: true),
    Plan(name: "Col du Vent, east side", from: "col", to: "east-bay",
         via: switchbacks(from: (6.3, 5.7), to: (8.9, 3.9), legs: 14, width: 0.45), steady: true),
    Plan(name: "Col du Vent, north side", from: "col", to: "north-bay",
         via: switchbacks(from: (6.3, 5.7), to: (4.4, 7.6), legs: 14, width: 0.45, flip: true) + [(2.6, 8.0), (1.0, 8.0)],
         steady: true),
    Plan(name: "Pine Road", from: "ridge-foot", to: "east-cross", via: [(5.8, 2.4), (7.0, 1.2), (7.9, 0.2)]),
    Plan(name: "East Coast Road", from: "east-bay", to: "east-cross", via: [(9.8, 2.6), (9.8, 0.6)]),
    Plan(name: "Cross Island Road", from: "market", to: "east-cross", via: [(1.8, -3.0), (3.8, -2.4), (6.0, -1.8)]),
    Plan(name: "Cliff Road", from: "east-cross", to: "lighthouse", via: [(8.8, -2.8), (8.4, -4.6), (7.3, -5.8)]),
    Plan(name: "South Cliffs", from: "lighthouse", to: "havenmouth", via: [(4.6, -7.4), (2.8, -7.9), (1.3, -8.3)]),
  ]

  /// Hairpins up a slope: legs across the fall line, each a little higher than the last.
  static func switchbacks(from a: (Double, Double), to b: (Double, Double), legs: Int, width: Double,
                          flip: Bool = false) -> [(Double, Double)] {
    let dx = b.0 - a.0, dy = b.1 - a.1
    let length = (dx * dx + dy * dy).squareRoot()
    let px = -dy / length, py = dx / length
    return (1..<legs).map { leg in
      let t = Double(leg) / Double(legs)
      let side = (leg % 2 == 0) != flip ? -0.5 : 0.5
      return (a.0 + dx * t + px * width * side, a.1 + dy * t + py * width * side)
    }
  }
}

nonisolated enum RoadBuilder {
  /// Steepest a road may be: the island's passes stay rideable.
  static let maxGrade = 0.10
  /// Ground under a road is averaged over this many samples each way, so roads roll rather than follow every bump.
  static let smoothing = 20

  static func junctions() -> [Junction] {
    RoadLayout.junctions.map { j in
      let x = j.x * 1000, y = j.y * 1000
      // A junction sits on the average ground around it, so every road meeting there arrives at one height.
      var sum = 0.0, count = 0.0
      for dx in stride(from: -150.0, through: 150, by: 50) {
        for dy in stride(from: -150.0, through: 150, by: 50) {
          sum += IslandTerrain.height(x: x + dx, y: y + dy)
          count += 1
        }
      }
      return Junction(id: j.id, name: j.name, x: x, y: y, elevationM: max(3, sum / count))
    }
  }

  static func roads(junctions: [Junction]) -> [Road] {
    let byID = Dictionary(uniqueKeysWithValues: junctions.map { ($0.id, $0) })
    return RoadLayout.plans.enumerated().compactMap { index, plan in
      guard let a = byID[plan.from], let b = byID[plan.to] else { return nil }
      let controls = [(a.x, a.y)] + plan.via.map { ($0.0 * 1000, $0.1 * 1000) } + [(b.x, b.y)]
      let line = resample(spline(controls), spacing: Route.spacing)
      let heights = plan.steady ? steadyProfile(line, start: a.elevationM, end: b.elevationM)
        : profile(line, start: a.elevationM, end: b.elevationM)
      let samples = zip(line, heights).map { RoadSample(x: $0.0.0, y: $0.0.1, elevationM: $0.1) }
      var road = Road(id: index, name: plan.name, from: plan.from, to: plan.to, samples: samples)
      road.surfaces = SurfaceLayout.stretches(for: road)
      return road
    }
  }

  /// Centripetal Catmull-Rom through the control points, densely sampled: smooth bends with no overshoot.
  static func spline(_ points: [(Double, Double)]) -> [(Double, Double)] {
    guard points.count > 1 else { return points }
    let first = points[0], second = points[1], last = points[points.count - 1], beforeLast = points[points.count - 2]
    let padded = [(2 * first.0 - second.0, 2 * first.1 - second.1)] + points
      + [(2 * last.0 - beforeLast.0, 2 * last.1 - beforeLast.1)]
    var out: [(Double, Double)] = []
    for i in 1..<(padded.count - 2) {
      let p0 = padded[i - 1], p1 = padded[i], p2 = padded[i + 1], p3 = padded[i + 2]
      func knot(_ t: Double, _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        t + max(1e-3, pow((b.0 - a.0) * (b.0 - a.0) + (b.1 - a.1) * (b.1 - a.1), 0.25))
      }
      let t0 = 0.0, t1 = knot(t0, p0, p1), t2 = knot(t1, p1, p2), t3 = knot(t2, p2, p3)
      let steps = max(8, Int(hypot(p2.0 - p1.0, p2.1 - p1.1) / 4))
      for s in 0..<steps {
        let t = t1 + (t2 - t1) * Double(s) / Double(steps)
        func lerp(_ a: (Double, Double), _ b: (Double, Double), _ ta: Double, _ tb: Double) -> (Double, Double) {
          let w = (t - ta) / (tb - ta)
          return (a.0 + (b.0 - a.0) * w, a.1 + (b.1 - a.1) * w)
        }
        let a1 = lerp(p0, p1, t0, t1), a2 = lerp(p1, p2, t1, t2), a3 = lerp(p2, p3, t2, t3)
        let b1 = lerp(a1, a2, t0, t2), b2 = lerp(a2, a3, t1, t3)
        out.append(lerp(b1, b2, t1, t2))
      }
    }
    out.append(last)
    return out
  }

  /// Evenly spaced points along a polyline, as close to `spacing` apart as divides its length, ending at its end.
  static func resample(_ line: [(Double, Double)], spacing: Double) -> [(Double, Double)] {
    let lengths = zip(line, line.dropFirst()).map { hypot($1.0 - $0.0, $1.1 - $0.1) }
    let total = lengths.reduce(0, +)
    let count = max(1, Int((total / spacing).rounded()))
    let step = total / Double(count)
    var out: [(Double, Double)] = []
    var segment = 0, walked = 0.0
    for k in 0..<count {
      let target = Double(k) * step
      while segment < lengths.count - 1, walked + lengths[segment] < target {
        walked += lengths[segment]
        segment += 1
      }
      let w = lengths[segment] > 0 ? (target - walked) / lengths[segment] : 0
      let a = line[segment], b = line[segment + 1]
      out.append((a.0 + (b.0 - a.0) * w, a.1 + (b.1 - a.1) * w))
    }
    if let end = line.last { out.append(end) }
    return out
  }

  /// An even grade from one junction to the next, easing in and out over the first and last few hundred metres.
  static func steadyProfile(_ line: [(Double, Double)], start: Double, end: Double) -> [Double] {
    let n = line.count, ease = min(0.15, 300 / (Double(n) * Route.spacing))
    return (0..<n).map { i in
      let t = Double(i) / Double(max(1, n - 1))
      let shaped = t < ease ? t * t / (2 * ease)
        : t > 1 - ease ? 1 - ease - (1 - t) * (1 - t) / (2 * ease) : t - ease / 2
      return start + (end - start) * shaped / (1 - ease)
    }
  }

  /// The road's height: the ground smoothed, pinned to its junctions and held under `maxGrade`.
  static func profile(_ line: [(Double, Double)], start: Double, end: Double) -> [Double] {
    let n = line.count
    let ground = line.map { max(2.5, IslandTerrain.height(x: $0.0, y: $0.1)) }
    var h = Route.smooth(ground, radius: smoothing, wrapping: false)
    let e0 = start - h[0], e1 = end - h[n - 1]
    for i in 0..<n {
      let t = Double(i) / Double(max(1, n - 1))
      h[i] += e0 * (1 - t) + e1 * t
    }
    let step = zip(line, line.dropFirst()).map { hypot($1.0 - $0.0, $1.1 - $0.1) }.max() ?? Route.spacing
    // Grade changes ease in: the clamped profile is smoothed and clamped again until it settles.
    let rise = maxGrade * step * 0.97
    for pass in 0..<4 {
      if pass > 0 { h = Route.smooth(h, radius: 5, wrapping: false) }
      h[0] = start
      for i in 1..<n { h[i] = min(h[i - 1] + rise, max(h[i - 1] - rise, h[i])) }
      h[n - 1] = end
      for i in stride(from: n - 2, through: 0, by: -1) { h[i] = min(h[i + 1] + rise, max(h[i + 1] - rise, h[i])) }
    }
    return h.map { max(2.5, $0) }
  }
}
