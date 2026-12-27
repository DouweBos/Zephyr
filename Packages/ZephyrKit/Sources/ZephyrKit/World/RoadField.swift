import Foundation

/// Distance to a road on a 60 m grid, and the road's height over the ground at its nearest point, carried outwards:
/// seeded along the road, then spread by a two-pass chamfer.
nonisolated struct RoadField: Sendable {
  let distance: Grid<Float>
  let lift: Grid<Float>

  init(_ road: [RoadSample], ground: (Double, Double) -> Double?,
       bounds b: (minX: Double, minY: Double, maxX: Double, maxY: Double)) {
    let step = 60.0
    let nx = Int((b.maxX - b.minX) / step) + 2, ny = Int((b.maxY - b.minY) / step) + 2
    var d = [Float](repeating: .greatestFiniteMagnitude, count: nx * ny)
    var lift = [Float](repeating: 0, count: nx * ny)
    for s in road {
      let above = Float(s.elevationM - (ground(s.x, s.y) ?? s.elevationM))
      let ci = Int(((s.x - b.minX) / step).rounded()), cj = Int(((s.y - b.minY) / step).rounded())
      for j in max(0, cj - 1)...min(ny - 1, cj + 1) {
        for i in max(0, ci - 1)...min(nx - 1, ci + 1) {
          let dist = Float(hypot(b.minX + Double(i) * step - s.x, b.minY + Double(j) * step - s.y))
          if dist < d[j * nx + i] {
            d[j * nx + i] = dist
            lift[j * nx + i] = above
          }
        }
      }
    }
    let a = Float(step), diagonal = Float(step * 2.0.squareRoot())
    func relax(_ k: Int, from n: Int, cost: Float) {
      if d[n] + cost < d[k] {
        d[k] = d[n] + cost
        lift[k] = lift[n]
      }
    }
    for j in 0..<ny {
      for i in 0..<nx {
        let k = j * nx + i
        if i > 0 { relax(k, from: k - 1, cost: a) }
        if j > 0 {
          relax(k, from: k - nx, cost: a)
          if i > 0 { relax(k, from: k - nx - 1, cost: diagonal) }
          if i < nx - 1 { relax(k, from: k - nx + 1, cost: diagonal) }
        }
      }
    }
    for j in stride(from: ny - 1, through: 0, by: -1) {
      for i in stride(from: nx - 1, through: 0, by: -1) {
        let k = j * nx + i
        if i < nx - 1 { relax(k, from: k + 1, cost: a) }
        if j < ny - 1 {
          relax(k, from: k + nx, cost: a)
          if i < nx - 1 { relax(k, from: k + nx + 1, cost: diagonal) }
          if i > 0 { relax(k, from: k + nx - 1, cost: diagonal) }
        }
      }
    }
    distance = Grid(minX: b.minX, minY: b.minY, step: step, nx: nx, ny: ny, values: d)
    self.lift = Grid(minX: b.minX, minY: b.minY, step: step, nx: nx, ny: ny, values: lift)
  }
}
