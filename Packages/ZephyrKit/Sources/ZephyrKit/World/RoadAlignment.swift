import Foundation

/// A road's line and heights, laid out as roads are designed: straights between corners, each corner a circular arc
/// tangent to both, and a profile that follows the ground or climbs at an even grade between pinned heights.
nonisolated extension RoadBuilder {
  /// The line through the corners, densely sampled, and the corners' own positions.
  static func align(_ corners: [Corner]) -> (line: [(Double, Double)], points: [(Double, Double)]) {
    let points = corners.map { ($0.x, $0.y) }
    guard corners.count > 2 else { return (points, points) }
    var out = [points[0]]
    // Each arc takes no more than its share of the legs either side.
    for i in 1..<(corners.count - 1) {
      let p = points[i], a = points[i - 1], b = points[i + 1]
      let la = hypot(a.0 - p.0, a.1 - p.1), lb = hypot(b.0 - p.0, b.1 - p.1)
      guard la > 1, lb > 1 else { continue }
      let ua = ((a.0 - p.0) / la, (a.1 - p.1) / la), ub = ((b.0 - p.0) / lb, (b.1 - p.1) / lb)
      let interior = acos(max(-1, min(1, ua.0 * ub.0 + ua.1 * ub.1)))
      // Nearly straight on: no arc to draw.
      guard interior < .pi - 0.01 else { out.append(p); continue }
      let shareA = i == 1 ? 0.9 : 0.5, shareB = i == corners.count - 2 ? 0.9 : 0.5
      var tangent = corners[i].radius / tan(interior / 2)
      tangent = min(tangent, la * shareA, lb * shareB)
      let radius = tangent * tan(interior / 2)
      let start = (p.0 + ua.0 * tangent, p.1 + ua.1 * tangent), end = (p.0 + ub.0 * tangent, p.1 + ub.1 * tangent)
      // The arc's centre lies along the bisector, `radius / sin(interior / 2)` from the corner.
      let bx = ua.0 + ub.0, by = ua.1 + ub.1, bl = max(1e-9, hypot(bx, by))
      let toCentre = radius / sin(interior / 2)
      let centre = (p.0 + bx / bl * toCentre, p.1 + by / bl * toCentre)
      var a0 = atan2(start.1 - centre.1, start.0 - centre.0)
      let a1 = atan2(end.1 - centre.1, end.0 - centre.0)
      var sweep = remainder(a1 - a0, 2 * .pi)
      if abs(sweep) < 1e-6 { sweep = 0 }
      let steps = max(2, Int(abs(sweep) * radius / 2))
      out.append(start)
      for k in 1..<steps {
        let angle = a0 + sweep * Double(k) / Double(steps)
        out.append((centre.0 + cos(angle) * radius, centre.1 + sin(angle) * radius))
      }
      out.append(end)
      a0 = a1
    }
    out.append(points[points.count - 1])
    return (densify(out, step: 4), points)
  }

  static func densify(_ line: [(Double, Double)], step: Double) -> [(Double, Double)] {
    var out = [line[0]]
    for (a, b) in zip(line, line.dropFirst()) {
      let n = max(1, Int(hypot(b.0 - a.0, b.1 - a.1) / step))
      for k in 1...n { out.append((a.0 + (b.0 - a.0) * Double(k) / Double(n), a.1 + (b.1 - a.1) * Double(k) / Double(n))) }
    }
    return out
  }

  /// The line wandering `amplitude` metres either side, irregularly, as a lane follows field edges; easing to nothing
  /// within 250 m of either end so junctions stay clean.
  static func wiggle(_ line: [(Double, Double)], amplitude: Double, seed: Int) -> [(Double, Double)] {
    var along = [0.0]
    for (a, b) in zip(line, line.dropFirst()) { along.append(along[along.count - 1] + hypot(b.0 - a.0, b.1 - a.1)) }
    let total = along.last ?? 0
    let offsets = line.indices.map { i -> Double in
      let s = along[i]
      let ease = smoothstep(0, 250, s) * smoothstep(0, 250, total - s)
      return amplitude * ease * Noise.fbm(s / 230, Double(seed) * 7.3, octaves: 3, seed: 0x00B3_7D01)
    }
    return line.indices.map { i in
      let a = line[max(0, i - 1)], b = line[min(line.count - 1, i + 1)]
      let length = max(1e-6, hypot(b.0 - a.0, b.1 - a.1))
      let nx = -(b.1 - a.1) / length, ny = (b.0 - a.0) / length
      return (line[i].0 + nx * offsets[i], line[i].1 + ny * offsets[i])
    }
  }

  /// An even grade between each pinned height and the next, eased where the grade changes.
  static func steadyProfile(_ line: [(Double, Double)], pins: [(Int, Double)]) -> [Double] {
    let pins = pins.sorted { $0.0 < $1.0 }
    // The last 150 m into each end climbs at half the grade, so crests and feet at junctions round over.
    var eased = pins
    if pins.count > 1 {
      let (a, b) = (pins[0], pins[1]), (y, z) = (pins[pins.count - 2], pins[pins.count - 1])
      let k0 = min(15, (b.0 - a.0) / 4), k1 = min(15, (z.0 - y.0) / 4)
      if k0 > 0 { eased.append((a.0 + k0, a.1 + (b.1 - a.1) / Double(b.0 - a.0) * Double(k0) / 2)) }
      if k1 > 0 { eased.append((z.0 - k1, z.1 - (z.1 - y.1) / Double(z.0 - y.0) * Double(k1) / 2)) }
    }
    eased.sort { $0.0 < $1.0 }
    var h = [Double](repeating: 0, count: line.count)
    for (p, q) in zip(eased, eased.dropFirst()) where q.0 > p.0 {
      for i in p.0...q.0 { h[i] = p.1 + (q.1 - p.1) * Double(i - p.0) / Double(q.0 - p.0) }
    }
    // Smoothing rounds each change of grade; the pins are then held.
    return held(Route.smooth(h, radius: 12, wrapping: false), at: pins)
  }

  /// The road's height: the ground smoothed, plus any lift (a dyke's), pulled to its pinned heights near them, and
  /// held under `maxGrade`.
  static func profile(_ line: [(Double, Double)], pins: [(Int, Double)], lift: Double = 0,
                      maxGrade: Double = RoadBuilder.maxGrade, smoothing: Int = RoadBuilder.smoothing,
                      land: AeoliaLand = .shared) -> [Double] {
    let n = line.count
    let ground = line.map { max(2.5, land.height(x: $0.0, y: $0.1)) + lift }
    var h = Route.smooth(ground, radius: smoothing, wrapping: false)
    let total = Double(n - 1) * Route.spacing
    // Each pin pulls the road to its height, fading out over 400 m (or half the way to the next pin).
    let pins = pins.sorted { $0.0 < $1.0 }
    let corrections = pins.map { ($0.0, $0.1 - h[$0.0]) }
    for i in 0..<n {
      let m = Double(i) * Route.spacing
      var sum = 0.0, weights = 0.0
      for (k, pin) in corrections.enumerated() {
        let pm = Double(pin.0) * Route.spacing
        let neighbour = m < pm ? (k > 0 ? Double(corrections[k - 1].0) * Route.spacing : -total)
          : (k < corrections.count - 1 ? Double(corrections[k + 1].0) * Route.spacing : 2 * total)
        let fade = min(400, abs(pm - neighbour) / 2)
        let w = smoothstep(fade, 0, abs(m - pm))
        sum += w * pin.1
        weights += w
      }
      if weights > 0 { h[i] += sum / max(1, weights) }
    }
    let step = zip(line, line.dropFirst()).map { hypot($1.0 - $0.0, $1.1 - $0.1) }.max() ?? Route.spacing
    let rise = maxGrade * step * 0.97
    for pass in 0..<4 {
      if pass > 0 { h = Route.smooth(h, radius: 5, wrapping: false) }
      for pin in pins { h[pin.0] = pin.1 }
      for i in 1..<n { h[i] = min(h[i - 1] + rise, max(h[i - 1] - rise, h[i])) }
      for pin in pins { h[pin.0] = pin.1 }
      for i in stride(from: n - 2, through: 0, by: -1) { h[i] = min(h[i + 1] + rise, max(h[i + 1] - rise, h[i])) }
    }
    // A last pass rounds the corners where the grade cap starts and stops; averaging never steepens it.
    return held(Route.smooth(h, radius: 6, wrapping: false), at: pins).map { max(2.5, $0) }
  }

  /// Puts each pin back at its height, the difference fading smoothly over 25 samples either side.
  static func held(_ heights: [Double], at pins: [(Int, Double)]) -> [Double] {
    var out = heights
    for pin in pins {
      let miss = pin.1 - heights[pin.0]
      for i in max(0, pin.0 - 25)...min(heights.count - 1, pin.0 + 25) {
        out[i] += miss * 0.5 * (1 + cos(Double.pi * Double(abs(i - pin.0)) / 26))
      }
    }
    return out
  }
}
