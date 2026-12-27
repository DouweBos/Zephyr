import Foundation

/// Aeolia's ground fitted to its roads: every road sample spreads its height over the ground round it, falling off
/// with its road's reach, so cuttings and embankments ease into the hillside and the slope between a pass road's
/// hairpins runs smoothly from one leg to the next. Stored as weighted sums on a 20 m grid.
nonisolated struct RoadFit: Sendable {
  let sums: Field
  /// Weight the untouched ground keeps against the roads' pull.
  static let groundWeight = 2.0
  static let step = 20.0

  init(roads: [Road]) {
    let e = AeoliaLand.extent, step = Self.step
    let nx = Int(((e.maxX - e.minX) / step).rounded(.up)) + 1, ny = Int(((e.maxY - e.minY) / step).rounded(.up)) + 1
    var values = [Float](repeating: 0, count: nx * ny * 2)
    for road in roads {
      let sigma = road.reachM, reach = sigma * 2.5
      let cells = Int((reach / step).rounded(.up))
      for (k, s) in road.samples.enumerated() where !road.isBridge(at: Double(k) * Route.spacing) {
        let ci = Int(((s.x - e.minX) / step).rounded()), cj = Int(((s.y - e.minY) / step).rounded())
        for j in max(0, cj - cells)...min(ny - 1, cj + cells) {
          for i in max(0, ci - cells)...min(nx - 1, ci + cells) {
            let dx = e.minX + Double(i) * step - s.x, dy = e.minY + Double(j) * step - s.y
            let d2 = dx * dx + dy * dy
            guard d2 < reach * reach else { continue }
            let w = Float(exp(-d2 / (2 * sigma * sigma)))
            values[(j * nx + i) * 2] += w * Float(s.elevationM)
            values[(j * nx + i) * 2 + 1] += w
          }
        }
      }
    }
    sums = Field(minX: e.minX, minY: e.minY, step: step, nx: nx, ny: ny, channels: 2, values: values)
  }

  /// The ground at a point given its height before the roads.
  func fit(_ x: Double, _ y: Double, ground: Double) -> Double {
    guard sums.contains(x, y) else { return ground }
    let weight = sums.value(x, y, channel: 1)
    guard weight > 0.01 else { return ground }
    return (sums.value(x, y, channel: 0) + Self.groundWeight * ground) / (weight + Self.groundWeight)
  }
}
