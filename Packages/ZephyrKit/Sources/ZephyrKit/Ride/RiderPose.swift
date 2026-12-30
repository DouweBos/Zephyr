import Foundation

/// Where a rider is drawn on the road and which way they face: island metres and a heading counter-clockwise from east.
nonisolated public struct RiderPose: Hashable, Sendable {
  public let x: Double
  public let y: Double
  public let elevationM: Double
  public let heading: Double
}

nonisolated extension Route {
  /// A rider's centre stays this far inside the paved edge: half a bike's bars and elbows, and a little air.
  public static let edgeMarginM = 0.45
  /// The most a rider turns from the road's line changing lanes.
  public static let maxSteer = 6.0 * .pi / 180

  /// The narrowest the paved road is within a bike length or so of `distanceM`, as drawn (not eased).
  public func pavedHalfWidth(at distanceM: Double) -> Double {
    [-6.0, -3, 0, 3, 6].map { stretch(at: distanceM + $0)?.halfWidth ?? WorldMap.roadHalfWidth }.min() ?? WorldMap.roadHalfWidth
  }

  /// The rider `lane` lane metres across (`GroupRider.lane`) at `distanceM`, as the worlds draw them: on the road's
  /// curve, offset square to it and kept on the tarmac, facing along it turned by their lane change's steer.
  public func riderPose(at distanceM: Double, lane: Double, laneSpeed: Double = 0, speed: Double = 0) -> RiderPose {
    let edge = max(0, pavedHalfWidth(at: distanceM) - Self.edgeMarginM)
    let d = wrap(distanceM)
    let across = across(at: distanceM, lane: lane)
    if let turn = turnaroundsM.first(where: { abs(wrappedGap(d, $0)) < Self.turnaroundReach(edge) }) {
      return turningPose(d, turn: turn, across: across, edge: edge)
    }
    let here = position(at: distanceM)
    let steer = speed > 0.5 ? min(Self.maxSteer, max(-Self.maxSteer, atan2(laneSpeed, speed))) : 0
    return RiderPose(x: here.x + sin(here.heading) * across, y: here.y - cos(here.heading) * across, elevationM: here.elevationM,
                     heading: here.heading - steer)
  }

  /// Metres right of the road's middle a rider in `lane` is drawn, kept on the tarmac and off a corner's tightest line.
  /// Round a turnaround each line is a half circle about the road's middle, so lines near it widen out over the last
  /// `turnaroundLeadM` metres to at least `turnaroundRadius` of the width: nobody pivots on the spot.
  public func across(at distanceM: Double, lane: Double) -> Double {
    let edge = max(0, pavedHalfWidth(at: distanceM) - Self.edgeMarginM)
    let room = room(at: distanceM) ?? (edge, edge)
    let across = min(room.right, max(-room.left, lane - laneShift(at: distanceM)))
    let d = wrap(distanceM), reach = Self.turnaroundReach(edge)
    guard let near = turnaroundsM.map({ abs(wrappedGap(d, $0)) }).min(), near < reach + Self.turnaroundLeadM else { return across }
    let w = min(1, max(0, (reach + Self.turnaroundLeadM - near) / Self.turnaroundLeadM))
    let wide = (across < 0 ? -1.0 : 1.0) * min(edge, max(abs(across), edge * Self.turnaroundRadius))
    return across + (wide - across) * w * w * (3 - 2 * w)
  }

  static let turnaroundLeadM = 12.0
  static let turnaroundRadius = 0.6

  /// Signed metres from `turn` to `d`, the short way round a loop.
  func wrappedGap(_ d: Double, _ turn: Double) -> Double {
    guard isLoop else { return d - turn }
    return remainder(d - turn, lengthM)
  }

  /// Route metres either side of a turnaround its half circle takes, for the widest line: its length at that radius.
  static func turnaroundReach(_ edge: Double) -> Double { max(1, edge) * .pi / 2 }

  /// Round a turnaround on a half circle about the road's middle short of its end, every line on its own radius, so
  /// the right of the road going up is the right coming back and nobody crosses anybody.
  private func turningPose(_ d: Double, turn: Double, across: Double, edge: Double) -> RiderPose {
    let reach = Self.turnaroundReach(edge)
    let end = position(at: turn), heading = position(at: turn - 2).heading
    let fx = cos(heading), fy = sin(heading), rx = sin(heading), ry = -cos(heading)
    let cx = end.x - fx * reach, cy = end.y - fy * reach
    let phi = (wrappedGap(d, turn) + reach) / (2 * reach) * .pi
    let radius = abs(across)
    // Right of the middle turns left round the centre, left of it right; both end up on their own side coming back.
    let x = cx + rx * across * cos(phi) + fx * radius * sin(phi), y = cy + ry * across * cos(phi) + fy * radius * sin(phi)
    let vx = -rx * across * sin(phi) + fx * radius * cos(phi), vy = -ry * across * sin(phi) + fy * radius * cos(phi)
    let facing = hypot(vx, vy) > 1e-6 ? atan2(vy, vx) : heading + .pi * min(1, phi / .pi)
    return RiderPose(x: x, y: y, elevationM: position(at: d).elevationM, heading: facing)
  }
}

nonisolated extension GroupRide {
  /// The lanes riders steer within at `distance`, in lane metres: the right half of the road, inside its paved edge.
  /// The lanes open all the way from `distance` to `ahead` metres on, for a line to steer onto early.
  public static func lanes(route: Route, at distance: Double, ahead: Double) -> ClosedRange<Double> {
    var lower = -Double.infinity, upper = Double.infinity
    for d in stride(from: distance, through: distance + ahead, by: 2) {
      let open = lanes(route: route, at: d)
      lower = max(lower, open.lowerBound)
      upper = min(upper, open.upperBound)
    }
    return min(lower, upper)...upper
  }

  public static func lanes(route: Route, at distance: Double) -> ClosedRange<Double> {
    let shift = route.laneShift(at: distance), edge = route.pavedHalfWidth(at: distance) - Route.edgeMarginM
    let room = route.room(at: distance) ?? (edge, edge)
    let upper = min(laneRange.upperBound, shift + room.right), lower = min(upper, max(laneRange.lowerBound, shift - room.left))
    return lower...upper
  }
}

nonisolated extension Route {
  public static let roomSpacing = 1.0
  /// The tightest circle a rider's line takes round a corner, metres.
  public static let tightestTurnM = 4.0


  /// Room right and left of the line at `distanceM`, the tighter of the samples either side; nil without measurements.
  public func room(at distanceM: Double) -> (left: Double, right: Double)? {
    guard !roomRight.isEmpty else { return nil }
    let n = roomRight.count, u = wrap(distanceM) / Self.roomSpacing
    let i = Int(u) % n, j = isLoop ? (i + 1) % n : min(n - 1, i + 1)
    let left = Double(min(roomLeft[i], roomLeft[j])), right = Double(min(roomRight[i], roomRight[j]))
    // Where the road's edge and the corner leave no line between them, the middle of what's left.
    return -left <= right ? (left, right) : ((left - right) / 2, (right - left) / 2)
  }

  /// Measures the room either side of the line against the roads as drawn.
  mutating func measureRoom(_ paved: PavedRoads) {
    let count = Int((lengthM / Self.roomSpacing).rounded(.down)) + 1
    var right = [Float](repeating: 0, count: count), left = right
    for k in 0..<count {
      let d = Double(k) * Self.roomSpacing, here = position(at: d)
      let nx = sin(here.heading), ny = -cos(here.heading)
      let widest = max(0, pavedHalfWidth(at: d) - Self.edgeMarginM)
      for side in [1.0, -1.0] {
        var s = widest
        while s > 0, paved.beyond(here.x + nx * s * side, here.y + ny * s * side) > -Self.edgeMarginM { s -= 0.1 }
        if side > 0 { right[k] = Float(max(0, s)) } else { left[k] = Float(max(0, s)) }
      }
      // Nobody rides a tighter circle than a bike turns: round a sharp corner the inside line moves out.
      // A turnaround's own half circle sees to itself.
      let turning = turnaroundsM.contains { abs(wrappedGap(d, $0)) < Self.turnaroundReach(widest) + 3 }
      let bend = [-2.0, 0, 2].map { curvature(at: d + $0, span: 1.5) }.max { abs($0) < abs($1) } ?? 0
      if !turning, abs(bend) > 1e-3 {
        let inside = Float(1 / abs(bend) - Self.tightestTurnM)
        // Never past the road's edge on the outside, though: the tarmac comes first.
        if bend > 0 { left[k] = min(left[k], max(inside, -right[k])) } else { right[k] = min(right[k], max(inside, -left[k])) }
      }
    }
    roomRight = Self.eased(right, isLoop: isLoop)
    roomLeft = Self.eased(left, isLoop: isLoop)
  }

  /// A rider's line moves across by at most this much a metre along, so tightening room is met by steering early.
  static let roomSlope: Float = 0.15

  /// Room that never opens or closes faster than `roomSlope` a metre: each sample no more than its neighbours allow.
  static func eased(_ room: [Float], isLoop: Bool) -> [Float] {
    var out = room
    guard out.count > 1 else { return out }
    let step = roomSlope * Float(roomSpacing)
    for _ in 0..<(isLoop ? 2 : 1) {
      for k in 1..<out.count { out[k] = min(out[k], out[k - 1] + step) }
      if isLoop { out[0] = min(out[0], out[out.count - 1] + step) }
      for k in stride(from: out.count - 2, through: 0, by: -1) { out[k] = min(out[k], out[k + 1] + step) }
      if isLoop { out[out.count - 1] = min(out[out.count - 1], out[0] + step) }
    }
    return out
  }
}
