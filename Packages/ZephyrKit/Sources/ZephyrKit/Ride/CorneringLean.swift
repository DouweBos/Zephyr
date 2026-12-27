import Foundation

/// How far a rider and bike lean into a bend: the angle that balances the turn, atan(v²/(g·r)), capped where tyres
/// would let go, and eased in so the bike rolls into a bend rather than snapping over.
nonisolated public struct CorneringLean: Hashable, Sendable {
  /// Radians, positive leaning left (into a left-hand bend).
  public private(set) var angle = 0.0

  public static let gravity = 9.81
  /// A dry road's grip (μ ≈ 0.8) runs out near 38°; riders keep a margin.
  public static let maxAngle = 35.0 * .pi / 180
  /// The time constant of the roll into and out of a bend.
  public static let settleS = 0.35

  public init() {}

  /// The balancing lean for `speed` (m/s) on a bend of `curvature` (1/m, positive turning left).
  public static func balance(speed: Double, curvature: Double) -> Double {
    let angle = atan(speed * speed * curvature / gravity)
    return min(max(angle, -maxAngle), maxAngle)
  }

  public mutating func update(speed: Double, curvature: Double, dt: Double) {
    let target = Self.balance(speed: speed, curvature: curvature)
    angle += (target - angle) * (1 - exp(-dt / Self.settleS))
  }
}

extension Route {
  /// How sharply the road turns at `distanceM`, in 1/m (positive turning left), from its heading `span` metres either side.
  public func curvature(at distanceM: Double, span: Double = 6) -> Double {
    let turn = remainder(position(at: distanceM + span).heading - position(at: distanceM - span).heading, 2 * .pi)
    return turn / (2 * span)
  }
}
