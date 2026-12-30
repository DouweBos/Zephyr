import Foundation

/// The curve a road is drawn along: Catmull-Rom through its samples, held at its ends. The road mesh and the riders'
/// line both follow it, so nobody cuts the 10 m chords across a hairpin's grass.
nonisolated public enum RoadCurve {
  /// The point `t` (0...1) of the way from sample `i` to `i + 1`.
  public static func point(_ s: [RoadSample], _ i: Int, _ t: Double) -> RoadSample {
    func at(_ j: Int) -> RoadSample { s[min(s.count - 1, max(0, j))] }
    let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
    func cr(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
      0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
    }
    return RoadSample(x: cr(p0.x, p1.x, p2.x, p3.x), y: cr(p0.y, p1.y, p2.y, p3.y),
                      elevationM: p1.elevationM + (p2.elevationM - p1.elevationM) * t)
  }

  /// The curve as a polyline, `steps` points between each pair of samples, ending on the last sample.
  public static func dense(_ s: [RoadSample], steps: Int) -> [RoadSample] {
    guard s.count > 1 else { return s }
    var out: [RoadSample] = []
    out.reserveCapacity((s.count - 1) * steps + 1)
    for i in 0..<(s.count - 1) {
      for k in 0..<steps { out.append(point(s, i, Double(k) / Double(steps))) }
    }
    out.append(s[s.count - 1])
    return out
  }

  /// Sub-steps a route takes along each road's curve before resampling: fine enough that its 10 m points sit on it.
  public static let routeSteps = 10
}

/// The paved roads a route rides, as drawn: each road's curve three steps a sample with its half-width, binned so the
/// nearest stretch of tarmac is quick to find.
nonisolated struct PavedRoads {
  private struct Segment { let ax, ay, bx, by, halfWidth: Double }
  private var cells: [Int64: [Segment]] = [:]
  private static let cell = 20.0
  /// The road mesh's steps between samples (`TerrainTiles.ribbonSteps`).
  static let drawnSteps = 3

  init(_ roads: [Road]) {
    for road in roads {
      let line = RoadCurve.dense(road.samples, steps: Self.drawnSteps)
      for i in 0..<max(0, line.count - 1) {
        let a = line[i], b = line[i + 1]
        let s = Segment(ax: a.x, ay: a.y, bx: b.x, by: b.y,
                        halfWidth: road.halfWidth(at: Double(i) / Double(Self.drawnSteps) * Route.spacing))
        for key in Self.keys(min(a.x, b.x), max(a.x, b.x), min(a.y, b.y), max(a.y, b.y)) { cells[key, default: []].append(s) }
      }
    }
  }

  private static func keys(_ minX: Double, _ maxX: Double, _ minY: Double, _ maxY: Double) -> [Int64] {
    var out: [Int64] = []
    for i in Int(floor(minX / cell))...Int(floor(maxX / cell)) {
      for j in Int(floor(minY / cell))...Int(floor(maxY / cell)) { out.append(Int64(i) << 32 | Int64(UInt32(bitPattern: Int32(j)))) }
    }
    return out
  }

  /// How far past the paved edge a point lies; negative inside it.
  func beyond(_ x: Double, _ y: Double) -> Double {
    var best = Double.infinity
    for key in Self.keys(x - 6, x + 6, y - 6, y + 6) {
      for s in cells[key] ?? [] {
        let dx = s.bx - s.ax, dy = s.by - s.ay, l2 = max(1e-9, dx * dx + dy * dy)
        let t = min(1, max(0, ((x - s.ax) * dx + (y - s.ay) * dy) / l2))
        best = min(best, hypot(x - (s.ax + dx * t), y - (s.ay + dy * t)) - s.halfWidth)
      }
    }
    return best
  }
}
