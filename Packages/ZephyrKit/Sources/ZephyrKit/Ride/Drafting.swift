import Foundation

/// Where a rider is in a group: metres along the route and metres right of the road's centre line.
nonisolated public struct PackSpot: Hashable, Sendable {
  public var distance: Double
  public var lane: Double

  public init(distance: Double, lane: Double) {
    self.distance = distance
    self.lane = lane
  }
}

/// How much air drag a rider's slipstream takes off the riders behind it (and a little off the rider in front), from the
/// gap between wheels and how far off the wheel they ride. Shares of air drag, 0 to `maxSaving`.
nonisolated public enum Drafting {
  /// Wheel to wheel: a road bike is about 1.7 m long, so a centre-to-centre distance of 1.7 m is touching wheels.
  public static let bikeLengthM = 1.7
  /// Saving right on the wheel, and the gap over which it falls by e (38% at 0.3 m, 28% at 1.4 m).
  public static let wheelSaving = 0.41
  public static let decayM = 3.6
  /// Past this centre-to-centre distance the slipstream counts for nothing.
  public static let reachM = 12.0
  /// The wake's half-width: the saving falls off as a Gaussian of the lateral offset with this sigma.
  public static let wakeWidthM = 0.3
  /// Deep in a large bunch a rider sees as little as 5–10% of their solo drag.
  public static let maxSaving = 0.9
  /// A rider on your wheel pushes a little air off your back: up to 3%, gone within a couple of metres.
  public static let leaderSaving = 0.03
  public static let leaderDecayM = 0.8

  /// The share of the wake that reaches a rider `offset` metres to one side.
  public static func lateralShare(_ offset: Double) -> Double {
    exp(-0.5 * pow(offset / wakeWidthM, 2))
  }

  /// The saving behind one rider, `ahead` metres centre to centre in front, `offset` metres to the side.
  public static func behind(ahead: Double, offset: Double) -> Double {
    guard ahead > 0.3, ahead < reachM else { return 0 }
    let gap = max(0, ahead - bikeLengthM)
    return wheelSaving * exp(-gap / decayM) * lateralShare(offset)
  }

  /// A rider's saving among others: each wake ahead takes its share of what the others leave (1 − Π(1 − sᵢ)), plus the
  /// small push from a rider close behind.
  public static func saving(at spot: PackSpot, among others: [PackSpot]) -> Double {
    var exposed = 1.0, push = 0.0
    for other in others {
      let ahead = other.distance - spot.distance, offset = other.lane - spot.lane
      exposed *= 1 - behind(ahead: ahead, offset: offset)
      if ahead < -0.3, ahead > -reachM {
        let gap = max(0, -ahead - bikeLengthM)
        push = max(push, leaderSaving * exp(-gap / leaderDecayM) * lateralShare(offset))
      }
    }
    return min(maxSaving, 1 - exposed * (1 - push))
  }
}
