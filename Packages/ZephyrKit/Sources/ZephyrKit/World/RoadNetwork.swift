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
  /// Half the carriageway's width, metres: main roads carry lanes and cycle lanes, country lanes are narrower.
  public internal(set) var halfWidth = WorldMap.roadHalfWidth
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
      var line: [(Double, Double)]
      switch plan.character {
      case .road:
        line = resample(spline(controls), spacing: Route.spacing)
      case let .grid(radius):
        line = resample(filleted(controls, radius: radius), spacing: Route.spacing)
      case let .winding(amplitude, wavelength):
        let smooth = resample(spline(controls), spacing: Route.spacing / 2)
        line = resample(winding(smooth, amplitude: amplitude, wavelength: wavelength, seed: index), spacing: Route.spacing)
      }
      let heights = plan.steady ? steadyProfile(line, start: a.elevationM, end: b.elevationM)
        : profile(line, start: a.elevationM, end: b.elevationM, maxGrade: plan.maxGrade, smoothing: plan.smoothing)
      let samples = zip(line, heights).map { RoadSample(x: $0.0.0, y: $0.0.1, elevationM: $0.1) }
      var road = Road(id: index, name: plan.name, from: plan.from, to: plan.to, samples: samples)
      road.halfWidth = plan.width.halfWidth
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
  static func profile(_ line: [(Double, Double)], start: Double, end: Double, maxGrade: Double = RoadBuilder.maxGrade,
                      smoothing: Int = RoadBuilder.smoothing) -> [Double] {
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
