import Foundation

/// Where roads meet. Positions in metres on the island (x east, y north).
nonisolated public struct Junction: Hashable, Sendable, Identifiable {
  public let id: String
  public let name: String
  public let x: Double
  public let y: Double
  public let elevationM: Double

  public init(id: String, name: String, x: Double, y: Double, elevationM: Double) {
    self.id = id
    self.name = name
    self.x = x
    self.y = y
    self.elevationM = elevationM
  }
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
  /// What kind of road it is: its cross-section and edges.
  public internal(set) var roadClass = RoadClass.boulevard
  /// Half the carriageway's width, metres, as its class has it.
  public internal(set) var halfWidth = WorldMap.roadHalfWidth
  /// What it's made of, end to end from `from`, in metres (sample index × `Route.spacing`).
  public internal(set) var surfaces: [SurfaceStretch] = []
  /// Where it crosses water on a bridge, metres from `from`: the ground under it stays where it is.
  public internal(set) var bridges: [ClosedRange<Double>] = []
  /// How far either side the ground is shaped to it, metres.
  var reachM = RoadBuilder.reachM
  public var lengthM: Double { Double(samples.count - 1) * Route.spacing }

  /// Whether `metres` from `from` is on a bridge.
  public func isBridge(at metres: Double) -> Bool { bridges.contains { $0.contains(metres) } }

  /// Whether a polder road's fietspad runs beside it at `metres`: on its own asphalt, not through a village's paving.
  public func hasPath(at metres: Double) -> Bool {
    guard roadClass == .polder else { return false }
    let surface = surface(at: metres)
    return surface == .asphalt || surface == .worn
  }

  /// How much further out the verge begins on `side` (positive right) at `metres`, for the fietspad there.
  public func pathVergeM(at metres: Double, side: Double) -> Double {
    side > 0 && hasPath(at: metres) ? RoadClass.polderPathVergeM : 0
  }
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

/// Builds Aeolia's junctions and roads from its design: each road's line from its drawn corners, then its heights.
nonisolated enum RoadBuilder {
  /// Steepest a road may be unless its design says otherwise: the island's passes stay rideable.
  static let maxGrade = 0.10
  /// Ground under a road is averaged over this many samples each way, so roads roll rather than follow every bump.
  static let smoothing = 20
  /// The ground is shaped to a road this far either side unless its design says otherwise, metres.
  static let reachM = 32.0
  /// Bridges clear rivers by this much and canals by a little less, metres.
  static let riverClearance = 3.0, canalClearance = 1.8

  static func junctions(_ design: AeoliaDesign = .aeolia, land: AeoliaLand = .shared) -> [Junction] {
    design.junctions.map { j in
      let x = j.x * 1000, y = j.y * 1000
      if let elevation = j.elevation { return Junction(id: j.id, name: j.name, x: x, y: y, elevationM: elevation) }
      // A junction sits on the average ground around it, so every road meeting there arrives at one height.
      var sum = 0.0, count = 0.0
      for dx in stride(from: -150.0, through: 150, by: 50) {
        for dy in stride(from: -150.0, through: 150, by: 50) {
          sum += land.height(x: x + dx, y: y + dy)
          count += 1
        }
      }
      return Junction(id: j.id, name: j.name, x: x, y: y, elevationM: max(3, sum / count))
    }
  }

  static func roads(junctions: [Junction], design: AeoliaDesign = .aeolia, land: AeoliaLand = .shared) -> [Road] {
    let byID = Dictionary(junctions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return design.roads.enumerated().compactMap { index, plan in
      guard let a = byID[plan.from], let b = byID[plan.to] else { return nil }
      var corners = [Corner(x: a.x, y: a.y, radius: 0, pin: nil)]
      if let follow = plan.follow {
        corners += followed(follow, from: a, to: b, land: land).map { Corner(x: $0.0, y: $0.1, radius: plan.radius, pin: nil) }
      } else {
        corners += plan.path.map { p in
          Corner(x: p[0] * 1000, y: p[1] * 1000, radius: p.count > 2 && p[2] > 0 ? p[2] : plan.radius,
                 pin: p.count > 3 && p[3] > 0 ? p[3] : nil)
        }
      }
      corners.append(Corner(x: b.x, y: b.y, radius: 0, pin: nil))
      let aligned = align(corners)
      let wiggled = plan.wiggle > 0 ? wiggle(aligned.line, amplitude: plan.wiggle, seed: index) : aligned.line
      let line = resample(wiggled, spacing: Route.spacing)
      var pins = [(0, a.elevationM)]
      for (k, corner) in corners.enumerated() where corner.pin != nil {
        let p = aligned.points[k]
        let nearest = line.indices.min { hypot(line[$0].0 - p.0, line[$0].1 - p.1) < hypot(line[$1].0 - p.0, line[$1].1 - p.1) } ?? 0
        pins.append((nearest, corner.pin!))
      }
      pins.append((line.count - 1, b.elevationM))
      let crossings = bridges(line, waters: land.waters)
      var heights = plan.grade == .steady ? steadyProfile(line, pins: pins)
        : profile(line, pins: pins, lift: plan.lift, maxGrade: plan.maxGrade, smoothing: plan.smoothing, land: land)
      heights = clear(heights, over: crossings)
      let samples = zip(line, heights).map { RoadSample(x: $0.0.0, y: $0.0.1, elevationM: $0.1) }
      var road = Road(id: index, name: plan.name, from: plan.from, to: plan.to, samples: samples)
      road.roadClass = plan.roadClass
      road.halfWidth = plan.roadClass.halfWidth
      road.reachM = plan.reach ?? (plan.roadClass == .boulevard ? reachM : reachM * 0.8)
      road.bridges = crossings.map(\.span)
      road.surfaces = SurfaceLayout.stretches(for: road, plan: plan)
      return road
    }
  }

  struct Corner {
    let x: Double, y: Double, radius: Double, pin: Double?
  }

  /// Every stretch of water the line crosses, and the height its bridge must clear.
  static func bridges(_ line: [(Double, Double)], waters: [AeoliaLand.Water]) -> [(span: ClosedRange<Double>, clear: Double)] {
    var out: [(span: ClosedRange<Double>, clear: Double)] = []
    for water in waters {
      let points = water.line.points
      for i in 0..<(line.count - 1) {
        let a = (x: line[i].0, y: line[i].1), b = (x: line[i + 1].0, y: line[i + 1].1)
        for k in 0..<(points.count - 1) {
          guard let (t, u) = Shapes.crossing(a, b, points[k], points[k + 1]) else { continue }
          let width = water.width(k, u)
          guard width > 0 else { continue }
          // A skewed crossing spans more road than the water is wide.
          let p = points[k], q = points[k + 1]
          let cross = abs((b.x - a.x) * (q.y - p.y) - (b.y - a.y) * (q.x - p.x))
            / max(1e-6, hypot(b.x - a.x, b.y - a.y) * hypot(q.x - p.x, q.y - p.y))
          let at = (Double(i) + t) * Route.spacing, half = width / 2 / max(0.35, cross) + 10
          let level = water.level(k, u) + (water.canal || width < 8 ? canalClearance : riverClearance)
          out.append((span: max(0, at - half)...(at + half), clear: level))
        }
      }
    }
    return out
  }

  /// Raises the road over each bridge to clear its water, easing it up and down over the approaches.
  static func clear(_ heights: [Double], over crossings: [(span: ClosedRange<Double>, clear: Double)]) -> [Double] {
    var h = heights
    for crossing in crossings {
      // The raise is smoothed into a hump with no kinks, then scaled up until the deck clears.
      let need = h.indices.map { i -> Double in
        let m = Double(i) * Route.spacing
        let d = m < crossing.span.lowerBound ? crossing.span.lowerBound - m : m > crossing.span.upperBound ? m - crossing.span.upperBound : 0
        return max(0, crossing.clear - d * 0.03 - h[i])
      }
      guard need.contains(where: { $0 > 0 }) else { continue }
      let hump = Route.smooth(need, radius: 6, wrapping: false)
      let scale = h.indices.map { hump[$0] > 1e-6 ? need[$0] / hump[$0] : 0 }.max() ?? 1
      for i in h.indices { h[i] += hump[i] * max(1, scale) }
    }
    return h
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
}
