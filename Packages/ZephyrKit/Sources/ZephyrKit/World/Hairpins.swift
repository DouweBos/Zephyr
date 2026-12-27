import Foundation

/// A hairpin: the road turning back on itself, 150° or more within 120 m, at its apex sample.
nonisolated public struct Hairpin: Hashable, Sendable {
  public let index: Int
  /// 1 turning left, -1 turning right: the outside of the bend is that side of travel's right.
  public let turn: Double
}

nonisolated enum Hairpins {
  static func find(_ line: [(Double, Double)]) -> [Hairpin] {
    guard line.count > 30 else { return [] }
    let span = 6
    func heading(_ i: Int) -> Double {
      let a = line[max(0, i - 1)], b = line[min(line.count - 1, i + 1)]
      return atan2(b.1 - a.1, b.0 - a.0)
    }
    func bend(_ i: Int) -> Double { abs(remainder(heading(i + 1) - heading(i - 1), 2 * .pi)) }
    var out: [Hairpin] = []
    var i = span
    while i < line.count - span {
      let turn = (i - span..<i + span).reduce(0.0) { $0 + remainder(heading($1 + 1) - heading($1), 2 * .pi) }
      if abs(turn) > 150 * .pi / 180 {
        // The turn is first counted on the way in; the apex is where it bends hardest.
        let apex = (i..<min(i + 2 * span, line.count - 2)).max { bend($0) < bend($1) } ?? i
        out.append(Hairpin(index: apex, turn: turn > 0 ? 1 : -1))
        i = apex + span * 2
      } else {
        i += 1
      }
    }
    return out
  }

  /// The tightest a hairpin turns, metres: a surveyed corner sharper than this is a vertex the survey cut, not the road.
  static let minRadius = 8.0
  /// How far a widened turn keeps from the road's other legs: two carriageways and a verge between them.
  static let clearance = 2 * RoadClass.pass.halfWidth + 2

  /// The turn's radius through three samples.
  static func radius(_ line: [(Double, Double)], at i: Int) -> Double {
    let a = line[i - 1], b = line[i], c = line[i + 1]
    let ab = hypot(b.0 - a.0, b.1 - a.1), bc = hypot(c.0 - b.0, c.1 - b.1), ca = hypot(a.0 - c.0, a.1 - c.1)
    let area = abs((b.0 - a.0) * (c.1 - a.1) - (c.0 - a.0) * (b.1 - a.1)) / 2
    return ab * bc * ca / max(1e-9, 4 * area)
  }

  /// Each hairpin the survey cut to a point (its nodes 10 m apart) swung out round a turn of 10–14 m, as real
  /// hairpins bulge out onto their platform: from 30 m before the apex onto the circle, round it, and back out.
  static func rounded(_ samples: [RoadSample]) -> [RoadSample] {
    let line = samples.map { ($0.x, $0.y) }
    var out: [RoadSample] = [], next = 0, widened: [(Double, Double)] = []
    for bend in find(line) where bend.index > 6 && bend.index < line.count - 7 && radius(line, at: bend.index) < minRadius {
      let i = bend.index, entry = i - 3, exit = i + 3
      // As wide as 10–14 m, but clear of the legs stacked beside it.
      let others = line.indices.filter { abs($0 - i) > 6 && hypot(line[$0].0 - line[i].0, line[$0].1 - line[i].1) < 60 }
      let fits = stride(from: 10 + Double(i % 5), through: minRadius, by: -1).lazy.compactMap { r -> [(Double, Double)]? in
        guard let path = turnPath(from: line[entry], to: line[exit], apex: line[i], radius: r, turn: bend.turn) else { return nil }
        let clear = path.allSatisfy { p in
          others.allSatisfy { hypot(line[$0].0 - p.0, line[$0].1 - p.1) > clearance }
            && widened.allSatisfy { hypot($0.0 - p.0, $0.1 - p.1) > clearance }
        }
        return clear ? path : nil
      }
      guard entry >= next, let turn = fits.first(where: { _ in true }) else { continue }
      out.append(contentsOf: samples[next...entry])
      widened += turn
      let a = samples[entry].elevationM, b = samples[exit].elevationM
      for (k, p) in turn.enumerated() {
        out.append(RoadSample(x: p.0, y: p.1, elevationM: a + (b - a) * Double(k + 1) / Double(turn.count + 1)))
      }
      next = exit
    }
    out.append(contentsOf: samples[next...])
    return out
  }

  /// Points every metre from `start` onto a circle beyond `apex`, round it turning `turn`, and out to `end`.
  static func turnPath(from start: (Double, Double), to end: (Double, Double), apex: (Double, Double), radius r: Double,
                       turn: Double) -> [(Double, Double)]? {
    let legs = ((start.0 + end.0) / 2, (start.1 + end.1) / 2)
    let d = hypot(apex.0 - legs.0, apex.1 - legs.1)
    guard d > 1 else { return nil }
    let c = (apex.0 - (apex.0 - legs.0) / d * r * 0.5, apex.1 - (apex.1 - legs.1) / d * r * 0.5)
    // The tangent from a point onto the circle, travelling round it the way the road turns.
    func tangent(_ p: (Double, Double), arriving: Bool) -> Double? {
      let dist = hypot(p.0 - c.0, p.1 - c.1)
      guard dist > r + 1 else { return nil }
      let phi = atan2(p.1 - c.1, p.0 - c.0), theta = acos(r / dist)
      return [phi + theta, phi - theta].first { alpha in
        let t = (c.0 + r * cos(alpha), c.1 + r * sin(alpha)), dir = (-sin(alpha) * turn, cos(alpha) * turn)
        let along = arriving ? (t.0 - p.0, t.1 - p.1) : (p.0 - t.0, p.1 - t.1)
        return along.0 * dir.0 + along.1 * dir.1 > 0
      }
    }
    guard let a1 = tangent(start, arriving: true), let a2 = tangent(end, arriving: false) else { return nil }
    var sweep = (a2 - a1) * turn
    while sweep <= 0 { sweep += 2 * .pi }
    while sweep > 2 * .pi { sweep -= 2 * .pi }
    func run(_ p: (Double, Double), _ q: (Double, Double)) -> [(Double, Double)] {
      let n = max(1, Int(hypot(q.0 - p.0, q.1 - p.1)))
      return (1...n).map { k in (p.0 + (q.0 - p.0) * Double(k) / Double(n), p.1 + (q.1 - p.1) * Double(k) / Double(n)) }
    }
    let t1 = (c.0 + r * cos(a1), c.1 + r * sin(a1)), t2 = (c.0 + r * cos(a2), c.1 + r * sin(a2))
    let steps = max(2, Int(sweep * r))
    let arc = (1..<steps).map { k -> (Double, Double) in
      let alpha = a1 + sweep * turn * Double(k) / Double(steps)
      return (c.0 + r * cos(alpha), c.1 + r * sin(alpha))
    }
    return run(start, t1) + arc + run(t2, end).dropLast()
  }

  /// Each hairpin laid on a platform: the grade through its apex eased by `flattening`, the legs either side taking
  /// up the difference, so the heights midway between bends and at the ends stay put.
  static func platforms(_ line: [(Double, Double)], heights: [Double]) -> [Double] {
    let bends = find(line)
    guard !bends.isEmpty else { return heights }
    let anchors = [0] + zip(bends, bends.dropFirst()).map { ($0.index + $1.index) / 2 } + [heights.count - 1]
    var out = heights
    for (k, bend) in bends.enumerated() {
      let range = anchors[k]..<anchors[k + 1]
      let grades = range.map { heights[$0 + 1] - heights[$0] }
      let bumps = range.map { i -> Double in
        let d = abs(Double(i) + 0.5 - Double(bend.index))
        return d < reach ? 0.5 * (1 + cos(Double.pi * d / reach)) : 0
      }
      let total = grades.reduce(0, +), bent = zip(grades, bumps).reduce(0) { $0 + $1.0 * $1.1 }
      guard total * bent > 0 else { continue }
      let scale = total / (total - flattening * bent)
      for (j, i) in range.enumerated() { out[i + 1] = out[i] + grades[j] * (1 - flattening * bumps[j]) * scale }
    }
    return out
  }

  /// How much of the grade a hairpin's apex loses, and how far either side of it (samples) the easing reaches.
  static let flattening = 0.35, reach = 4.0

  /// A surveyed climb with its hairpins rounded out, respaced every `Route.spacing` metres and laid on platforms.
  static func levelled(_ samples: [RoadSample]) -> [RoadSample] {
    let even = ClimbIsland.even(rounded(samples))
    let heights = platforms(even.map { ($0.x, $0.y) }, heights: even.map(\.elevationM))
    return zip(even, heights).map { RoadSample(x: $0.0.x, y: $0.0.y, elevationM: $0.1) }
  }
}

nonisolated extension Road {
  /// Where the road turns back on itself.
  public var hairpins: [Hairpin] { Hairpins.find(samples.map { ($0.x, $0.y) }) }
}
