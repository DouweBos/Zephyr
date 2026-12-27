import Foundation

/// Roads laid by the land rather than drawn point by point: along the coast a set distance inland, or beside a river.
nonisolated extension RoadBuilder {
  /// Corners every few hundred metres along the coast or river between two junctions, metres.
  static func followed(_ follow: AeoliaDesign.RoadPlan.Follow, from a: Junction, to b: Junction,
                       land: AeoliaLand) -> [(Double, Double)] {
    var line: [(Double, Double)]
    if let inland = follow.coast {
      line = offset(land.coast.shape.points.map { ($0.x, $0.y) }, by: inland, closed: true, inward: land.coast.shape)
    } else if let name = follow.river, let water = land.waters.first(where: { $0.name == name }) {
      line = offset(densify(water.line.points.map { ($0.x, $0.y) }, step: 100), by: follow.offset ?? 100, closed: false,
                    inward: nil)
    } else { return [] }
    let closed = follow.coast != nil
    func nearest(_ j: Junction) -> Int {
      line.indices.min { hypot(line[$0].0 - j.x, line[$0].1 - j.y) < hypot(line[$1].0 - j.x, line[$1].1 - j.y) } ?? 0
    }
    let i = nearest(a), k = nearest(b), n = line.count
    var run: [(Double, Double)]
    if closed {
      // The shorter way round the island.
      let ahead = (k - i + n) % n
      run = ahead <= n / 2 ? (0...ahead).map { line[(i + $0) % n] } : (0...(n - ahead)).map { line[(i - $0 + n) % n] }
    } else {
      run = i <= k ? Array(line[i...k]) : Array(line[k...i].reversed())
    }
    // Every ~250 m, leaving room to turn out of each junction.
    let thinned = resample(run, spacing: 250)
    guard thinned.count > 3 else { return [] }
    return Array(thinned.dropFirst().dropLast())
  }

  /// The line moved `distance` metres to its right (inland for the coast, whichever way the polygon winds).
  static func offset(_ points: [(Double, Double)], by distance: Double, closed: Bool, inward: Polygon?) -> [(Double, Double)] {
    let n = points.count
    var sign = 1.0
    if let inward {
      // Which side is inland: step off the first edge's middle both ways.
      let a = points[0], b = points[1 % n]
      let mx = (a.0 + b.0) / 2, my = (a.1 + b.1) / 2, l = max(1e-9, hypot(b.0 - a.0, b.1 - a.1))
      let rx = (b.1 - a.1) / l, ry = -(b.0 - a.0) / l
      sign = inward.signedDistance(mx + rx * 50, my + ry * 50).distance > inward.signedDistance(mx - rx * 50, my - ry * 50).distance ? 1 : -1
    }
    return points.indices.map { i in
      let p = points[closed ? (i - 1 + n) % n : max(0, i - 1)], q = points[closed ? (i + 1) % n : min(n - 1, i + 1)]
      let l = max(1e-9, hypot(q.0 - p.0, q.1 - p.1))
      return (points[i].0 + (q.1 - p.1) / l * distance * sign, points[i].1 - (q.0 - p.0) / l * distance * sign)
    }
  }
}
