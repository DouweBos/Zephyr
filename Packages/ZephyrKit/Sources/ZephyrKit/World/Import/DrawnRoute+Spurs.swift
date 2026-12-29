import Foundation

/// A point clicked beside the route snaps onto the nearest road, often up a side road or a dead end: the legs either
/// side of it ride up there and straight back. An island's road can't run over itself, so the line turns where the
/// two legs part instead, as if the point had been clicked at that junction.
nonisolated extension DrawnRoute {
  /// Legs coming back along the way the last went within this are a spur.
  static let spurToleranceM = 4.0, spurStepM = 5.0
  /// A leg that comes all the way back (bar this much) is meant: riding there and back is the route.
  static let spurKeepM = 20.0

  /// The legs joined into one line, each spur at a joint cut back to where its legs part (a loop's joint at its
  /// start too), and the metres cut.
  static func joined(_ legs: [[RoadRouter.Point]], loop: Bool) -> (line: [RoadRouter.Point], cutM: Double) {
    guard let origin = legs.first?.first else { return ([], 0) }
    let frame = GeoFrame(lat: origin.lat, lon: origin.lon)
    var runs = legs.map { Polyline($0, frame: frame) }, cut = 0.0
    let joints = loop && runs.count > 1 ? Array(runs.indices) : Array(runs.indices.dropLast())
    for a in joints {
      let b = (a + 1) % runs.count
      let spur = retraced(runs[a], runs[b])
      guard spur > 0 else { continue }
      runs[a] = runs[a].prefix(runs[a].length - spur)
      // The two ways only run within a few metres of each other: the next starts exactly where this one ends.
      runs[b] = runs[b].suffix(from: spur, startingAt: runs[a].points[runs[a].points.count - 1])
      cut += 2 * spur
    }
    var out: [RoadRouter.Point] = []
    for run in runs { out.append(contentsOf: run.points.drop { $0 == out.last }) }
    return (out, cut)
  }

  /// How far `b` comes back along the end of `a` from their joint; 0 when it doesn't, or when it comes all the way.
  static func retraced(_ a: Polyline, _ b: Polyline) -> Double {
    var s = 0.0
    while s + spurStepM <= min(a.length, b.length),
          hypot(a.at(a.length - s - spurStepM).x - b.at(s + spurStepM).x,
                a.at(a.length - s - spurStepM).y - b.at(s + spurStepM).y) <= spurToleranceM {
      s += spurStepM
    }
    return s < spurStepM || s > min(a.length, b.length) - spurKeepM ? 0 : s
  }

  /// A line of points, measured along in local metres.
  struct Polyline {
    let points: [RoadRouter.Point]
    let frame: GeoFrame
    let xy: [(x: Double, y: Double)]
    let walked: [Double]

    init(_ points: [RoadRouter.Point], frame: GeoFrame) {
      self.points = points
      self.frame = frame
      xy = points.map { frame.xy(lat: $0.lat, lon: $0.lon) }
      var walked = [0.0]
      for (p, q) in zip(xy, xy.dropFirst()) { walked.append(walked[walked.count - 1] + hypot(q.x - p.x, q.y - p.y)) }
      self.walked = walked
    }

    var length: Double { walked.last ?? 0 }

    func at(_ d: Double) -> (x: Double, y: Double) {
      guard xy.count > 1 else { return xy.first ?? (0, 0) }
      let d = min(length, max(0, d))
      var k = 0
      while k < walked.count - 2, walked[k + 1] < d { k += 1 }
      let t = (d - walked[k]) / max(1e-9, walked[k + 1] - walked[k])
      return (xy[k].x + (xy[k + 1].x - xy[k].x) * t, xy[k].y + (xy[k + 1].y - xy[k].y) * t)
    }

    private func point(at d: Double) -> RoadRouter.Point {
      let p = at(d), ll = frame.latLon(x: p.x, y: p.y)
      return RoadRouter.Point(lat: ll.lat, lon: ll.lon)
    }

    /// The line up to `d` along.
    func prefix(_ d: Double) -> Polyline {
      Polyline(points.indices.filter { walked[$0] < d }.map { points[$0] } + [point(at: d)], frame: frame)
    }

    /// The line from `d` along, starting at `start`.
    func suffix(from d: Double, startingAt start: RoadRouter.Point) -> Polyline {
      Polyline([start] + points.indices.filter { walked[$0] > d }.map { points[$0] }, frame: frame)
    }
  }
}
