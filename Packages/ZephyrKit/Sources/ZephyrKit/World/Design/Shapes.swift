import Foundation

/// Plane geometry for the authored world, in metres.
nonisolated struct Polygon: Sendable {
  let points: [(x: Double, y: Double)]
  let minX: Double, minY: Double, maxX: Double, maxY: Double

  init(_ points: [(x: Double, y: Double)]) {
    self.points = points
    minX = points.map(\.x).min() ?? 0
    maxX = points.map(\.x).max() ?? 0
    minY = points.map(\.y).min() ?? 0
    maxY = points.map(\.y).max() ?? 0
  }

  /// From kilometre pairs.
  init(km: [[Double]]) { self.init(km.map { (x: $0[0] * 1000, y: $0[1] * 1000) }) }

  /// Signed distance to the edge, positive inside, and the edge index and share along it of the nearest point.
  func signedDistance(_ x: Double, _ y: Double) -> (distance: Double, edge: Int, t: Double) {
    // Read through a buffer: debug builds would otherwise retain the array on every access, from every thread.
    points.withUnsafeBufferPointer { p in
      var best2 = Double.infinity, edge = 0, along = 0.0, inside = false
      var j = p.count - 1
      for i in 0..<p.count {
        let ax = p[j].x, ay = p[j].y, bx = p[i].x, by = p[i].y
        if (by > y) != (ay > y), x < (ax - bx) * (y - by) / (ay - by) + bx { inside.toggle() }
        let ex = bx - ax, ey = by - ay, l2 = ex * ex + ey * ey
        let t = l2 > 0 ? min(1, max(0, ((x - ax) * ex + (y - ay) * ey) / l2)) : 0
        let dx = x - ax - ex * t, dy = y - ay - ey * t, d2 = dx * dx + dy * dy
        if d2 < best2 { best2 = d2; edge = j; along = t }
        j = i
      }
      let best = best2.squareRoot()
      return (inside ? best : -best, edge, along)
    }
  }

  /// Signed distance only, skipping polygons far from the point.
  func distance(_ x: Double, _ y: Double, beyond margin: Double) -> Double {
    if x < minX - margin || x > maxX + margin || y < minY - margin || y > maxY + margin { return -margin }
    return signedDistance(x, y).distance
  }
}

/// A line through points with a value carried at each, read at the nearest point.
nonisolated struct Polyline: Sendable {
  let points: [(x: Double, y: Double)]
  let minX: Double, minY: Double, maxX: Double, maxY: Double

  init(_ points: [(x: Double, y: Double)]) {
    self.points = points
    minX = points.map(\.x).min() ?? 0
    maxX = points.map(\.x).max() ?? 0
    minY = points.map(\.y).min() ?? 0
    maxY = points.map(\.y).max() ?? 0
  }

  /// Distance to the line, and which segment and how far along it the nearest point lies.
  func nearest(_ x: Double, _ y: Double) -> (distance: Double, segment: Int, t: Double) {
    points.withUnsafeBufferPointer { p in
      var best2 = Double.infinity, segment = 0, along = 0.0
      for i in 0..<max(1, p.count - 1) {
        let ax = p[i].x, ay = p[i].y, bx = p[min(p.count - 1, i + 1)].x, by = p[min(p.count - 1, i + 1)].y
        let ex = bx - ax, ey = by - ay, l2 = ex * ex + ey * ey
        let t = l2 > 0 ? min(1, max(0, ((x - ax) * ex + (y - ay) * ey) / l2)) : 0
        let dx = x - ax - ex * t, dy = y - ay - ey * t, d2 = dx * dx + dy * dy
        if d2 < best2 { best2 = d2; segment = i; along = t }
      }
      return (best2.squareRoot(), segment, along)
    }
  }

  func isFar(_ x: Double, _ y: Double, margin: Double) -> Bool {
    x < minX - margin || x > maxX + margin || y < minY - margin || y > maxY + margin
  }
}

nonisolated enum Shapes {
  /// Distance from a point to a segment, and how far along it the nearest point is (0 at `a`).
  static func segment(_ x: Double, _ y: Double, _ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> (Double, Double) {
    let ex = b.x - a.x, ey = b.y - a.y
    let length2 = ex * ex + ey * ey
    let t = length2 > 0 ? min(1, max(0, ((x - a.x) * ex + (y - a.y) * ey) / length2)) : 0
    return (hypot(x - a.x - ex * t, y - a.y - ey * t), t)
  }

  /// The larger of two heights, blended over `k` metres so crests meet the land without a crease.
  static func smoothMax(_ a: Double, _ b: Double, k: Double) -> Double {
    let h = max(0, min(1, 0.5 + 0.5 * (b - a) / k))
    return a + (b - a) * h + k * h * (1 - h) * 0.5
  }

  /// Where two segments cross, as shares along each.
  static func crossing(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), _ c: (x: Double, y: Double),
                       _ d: (x: Double, y: Double)) -> (Double, Double)? {
    let r = (x: b.x - a.x, y: b.y - a.y), s = (x: d.x - c.x, y: d.y - c.y)
    let denominator = r.x * s.y - r.y * s.x
    guard abs(denominator) > 1e-9 else { return nil }
    let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / denominator
    let u = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / denominator
    return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? (t, u) : nil
  }
}

/// A grid of values over the island, read between its points; filled once, in parallel.
nonisolated struct Field: Sendable {
  let minX: Double, minY: Double, step: Double
  let nx: Int, ny: Int
  /// `channels` values per point.
  let channels: Int
  let values: [Float]

  init(minX: Double, minY: Double, maxX: Double, maxY: Double, step: Double, channels: Int,
       fill: @Sendable (Double, Double, UnsafeMutablePointer<Float>) -> Void) {
    self.minX = minX
    self.minY = minY
    self.step = step
    self.channels = channels
    let nx = Int(((maxX - minX) / step).rounded(.up)) + 1, ny = Int(((maxY - minY) / step).rounded(.up)) + 1
    self.nx = nx
    self.ny = ny
    let rows = UnsafeMutableBufferPointer<Float>.allocate(capacity: nx * ny * channels)
    rows.initialize(repeating: 0)
    defer { rows.deallocate() }
    let base = SendablePointer(rows.baseAddress!)
    DispatchQueue.concurrentPerform(iterations: ny) { j in
      let y = minY + Double(j) * step
      for i in 0..<nx { fill(minX + Double(i) * step, y, base.pointer + (j * nx + i) * channels) }
    }
    values = Array(rows)
  }

  init(minX: Double, minY: Double, step: Double, nx: Int, ny: Int, channels: Int, values: [Float]) {
    self.minX = minX
    self.minY = minY
    self.step = step
    self.nx = nx
    self.ny = ny
    self.channels = channels
    self.values = values
  }

  func contains(_ x: Double, _ y: Double) -> Bool {
    let fx = (x - minX) / step, fy = (y - minY) / step
    return fx >= 0 && fy >= 0 && fx <= Double(nx - 1) && fy <= Double(ny - 1)
  }

  /// Bilinear, clamped to the edge.
  func value(_ x: Double, _ y: Double, channel: Int = 0) -> Double {
    let fx = min(Double(nx - 1), max(0, (x - minX) / step)), fy = min(Double(ny - 1), max(0, (y - minY) / step))
    let i = min(nx - 2, Int(fx)), j = min(ny - 2, Int(fy))
    let tx = Float(fx - Double(i)), ty = Float(fy - Double(j))
    let a = values[(j * nx + i) * channels + channel], b = values[(j * nx + i + 1) * channels + channel]
    let c = values[((j + 1) * nx + i) * channels + channel], d = values[((j + 1) * nx + i + 1) * channels + channel]
    return Double((a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty)
  }

  /// Catmull-Rom across 4 x 4 points, so slopes stay smooth between them; clamped to the edge.
  func smooth(_ x: Double, _ y: Double, channel: Int = 0) -> Double {
    let fx = (x - minX) / step, fy = (y - minY) / step
    let i = Int(floor(fx)), j = Int(floor(fy))
    let tx = fx - Double(i), ty = fy - Double(j)
    func at(_ a: Int, _ b: Int) -> Double {
      Double(values[(min(ny - 1, max(0, b)) * nx + min(nx - 1, max(0, a))) * channels + channel])
    }
    func cr(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double, _ t: Double) -> Double {
      p1 + 0.5 * t * (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)))
    }
    let rows = (-1...2).map { dj in cr(at(i - 1, j + dj), at(i, j + dj), at(i + 1, j + dj), at(i + 2, j + dj), tx) }
    return cr(rows[0], rows[1], rows[2], rows[3], ty)
  }
}

/// Lets the parallel fill write disjoint rows of one buffer.
nonisolated struct SendablePointer: @unchecked Sendable {
  let pointer: UnsafeMutablePointer<Float>
  init(_ pointer: UnsafeMutablePointer<Float>) { self.pointer = pointer }
}
