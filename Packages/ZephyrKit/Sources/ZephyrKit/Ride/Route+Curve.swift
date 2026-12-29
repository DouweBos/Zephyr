import Foundation

nonisolated extension Route {
  /// Position, height and heading along the route's track, its line every metre along the curve the road is drawn on,
  /// so the rider glides round a bend on the road rather than across its chord, at an even pace.
  public func position(at distanceM: Double) -> RoutePosition {
    let d = wrap(distanceM)
    let u = d / Self.spacing
    let i = min(points.count - 1, Int(u)), f = u - Double(i)
    let a = points[i], b = points[node(i + 1, of: points.count)]
    let elevation = a.elevationM + (b.elevationM - a.elevationM) * f
    guard track.count > 2 else {
      let turn = remainder(b.heading - a.heading, 2 * .pi)
      return RoutePosition(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, elevationM: elevation, heading: a.heading + turn * f)
    }
    let v = d / Self.trackStep
    let j = min(track.count - 1, Int(v)), t = v - Double(j)
    let p = track[j], q = track[node(j + 1, of: track.count)]
    let here = heading(at: j), next = heading(at: j + 1)
    return RoutePosition(x: Double(p.x + (q.x - p.x) * Float(t)), y: Double(p.y + (q.y - p.y) * Float(t)), elevationM: elevation,
                         heading: here + remainder(next - here, 2 * .pi) * t)
  }

  private func node(_ i: Int, of count: Int) -> Int { isLoop ? (i % count + count) % count : min(count - 1, max(0, i)) }

  /// The track's direction at node `j`, across the nodes either side.
  private func heading(at j: Int) -> Double {
    let a = track[node(j - 1, of: track.count)], b = track[node(j + 1, of: track.count)]
    let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
    if abs(dx) + abs(dy) > 1e-4 { return atan2(dy, dx) }
    let c = track[node(j, of: track.count)]
    return atan2(Double(b.y - c.y), Double(b.x - c.x))
  }
}
