// Ride/Route+Room.swift
// ZephyrKit
//
// How much road either side of a route's line there is, measured once when the route is built from the island's roads.

import Foundation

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

nonisolated extension Route {
  /// A rider's centre stays this far inside the paved edge: half a bike's bars and elbows, and a little air.
  public static let edgeMarginM = 0.45

  /// The narrowest the paved road is within a bike length or so of `distanceM`, as drawn (not eased).
  public func pavedHalfWidth(at distanceM: Double) -> Double {
    [-6.0, -3, 0, 3, 6].map { stretch(at: distanceM + $0)?.halfWidth ?? WorldMap.roadHalfWidth }.min() ?? WorldMap.roadHalfWidth
  }

  /// Route metres either side of a turnaround its half circle takes, for the widest line: its length at that radius.
  static func turnaroundReach(_ edge: Double) -> Double { max(1, edge) * .pi / 2 }

  /// Signed metres from `turn` to `d`, the short way round a loop.
  func wrappedGap(_ d: Double, _ turn: Double) -> Double {
    guard isLoop else { return d - turn }
    return remainder(d - turn, lengthM)
  }

  /// How sharply the road turns at `distanceM`, in 1/m (positive turning left), from its heading `span` metres either side.
  public func curvature(at distanceM: Double, span: Double = 6) -> Double {
    let turn = remainder(position(at: distanceM + span).heading - position(at: distanceM - span).heading, 2 * .pi)
    return turn / (2 * span)
  }
}
