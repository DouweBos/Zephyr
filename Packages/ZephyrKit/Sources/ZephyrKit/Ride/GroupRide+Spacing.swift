import Foundation

nonisolated extension GroupRide {
  /// A bike's footprint as drawn: wheel to wheel, and bar end to bar end with the rider's elbows.
  public static let footprintLengthM = Drafting.bikeLengthM
  public static let footprintWidthM = 0.5
  /// The least air between two footprints.
  public static let footprintClearM = 0.1

  /// The group as first posed on `route`, before it has ridden a step (a still): every line on the tarmac, no two
  /// bikes touching.
  public mutating func settle(on route: Route) {
    for k in riders.indices where riders[k].isOnRoad {
      let open = Self.lanes(route: route, at: riders[k].distance)
      riders[k].lane = min(open.upperBound, max(open.lowerBound, riders[k].lane))
    }
    keepWheelsApart(route: route)
  }

  /// No two bikes overlap as they're drawn: behind you each rider drops back off whoever they'd touch, and since you
  /// can't be held, those ahead of you move up off whoever's behind them. Measured on the poses themselves, so the
  /// inside of a bend, a corner's squeeze and the turn of each bike all count.
  mutating func keepWheelsApart(route: Route) {
    // Riders over a race's line are out of it: nobody is held behind them.
    let order = riders.indices.filter { riders[$0].isOnRoad && !hasFinished(riders[$0].id) }
      .sorted { riders[$0].distance < riders[$1].distance }
    let at = order.firstIndex(of: 0) ?? order.count
    let reach = Self.footprintLengthM * 4
    // Centres further apart than the footprints' diagonals and the air can't touch.
    let near = hypot(Self.footprintLengthM, Self.footprintWidthM) + Self.footprintClearM
    var poses: [Int: RiderPose] = [:]
    func pose(_ k: Int) -> RiderPose {
      if let known = poses[k] { return known }
      let r = riders[k], placed = route.riderPose(at: r.distance, lane: r.lane, laneSpeed: r.laneSpeed, speed: r.speed)
      poses[k] = placed
      return placed
    }
    func touching(_ a: Int, _ b: Int) -> Bool {
      let p = pose(a), q = pose(b)
      return hypot(p.x - q.x, p.y - q.y) < near && Self.footprintGap(p, q) < Self.footprintClearM
    }
    for p in stride(from: at - 1, through: 0, by: -1) {
      let k = order[p]
      // Sitting in down a descent they brake to the wheel's speed rather than pedal back up to it.
      let brakes = route.smoothedGrade(at: riders[k].distance, ahead: 30) < Self.coastGrade
      for q in (p + 1)..<order.count {
        guard riders[order[q]].distance - riders[k].distance < reach else { break }
        for _ in 0..<16 where touching(k, order[q]) {
          riders[k].distance -= 0.2
          if brakes { riders[k].speed = min(riders[k].speed, riders[order[q]].speed) }
          poses[k] = nil
        }
      }
    }
    for q in (at + 1)..<max(at + 1, order.count) {
      let k = order[q]
      for p in stride(from: q - 1, through: 0, by: -1) {
        guard riders[k].distance - riders[order[p]].distance < reach else { break }
        for _ in 0..<16 where touching(order[p], k) {
          riders[k].distance += 0.2
          poses[k] = nil
        }
      }
    }
  }

  /// The air between two footprints along the axis that separates them best; negative where they overlap.
  public static func footprintGap(_ a: RiderPose, _ b: RiderPose) -> Double {
    let l = footprintLengthM / 2, w = footprintWidthM / 2
    let fa = (cos(a.heading), sin(a.heading)), fb = (cos(b.heading), sin(b.heading))
    var best = -Double.infinity
    for axis in [fa, (-fa.1, fa.0), fb, (-fb.1, fb.0)] {
      // Each box's centre and half-extent along the axis.
      func span(_ p: RiderPose, _ f: (Double, Double)) -> (Double, Double) {
        let centre = p.x * axis.0 + p.y * axis.1
        let along = abs(f.0 * axis.0 + f.1 * axis.1), across = abs(-f.1 * axis.0 + f.0 * axis.1)
        return (centre, l * along + w * across)
      }
      let sa = span(a, fa), sb = span(b, fb)
      best = max(best, abs(sa.0 - sb.0) - sa.1 - sb.1)
    }
    return best
  }
}
