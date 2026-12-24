import Foundation

/// Watts to speed on a road: the steady-state cycling power model (rolling resistance, gravity, drag, drivetrain loss)
/// with the rider's mass as inertia, so speed builds and fades rather than jumping.
nonisolated public struct RidePhysics: Hashable, Sendable {
  public var riderKg: Double
  public var bikeKg = 8.0
  public var cda = 0.32
  public var crr = 0.004
  public var drivetrainEfficiency = 0.975
  public var airDensity = 1.225
  public static let gravity = 9.80665

  public init(riderKg: Double) {
    self.riderKg = riderKg
  }

  public var massKg: Double { riderKg + bikeKg }

  /// Resisting force in newtons at a speed (m/s) on a grade (rise over run).
  public func resistance(speed: Double, grade: Double) -> Double {
    let angle = atan(grade)
    let rolling = massKg * Self.gravity * crr * cos(angle)
    let climbing = massKg * Self.gravity * sin(angle)
    let drag = 0.5 * airDensity * cda * speed * abs(speed)
    return rolling + climbing + drag
  }

  /// The speed (m/s) a steady power holds on a grade. Bisection: resistance × speed rises with speed above zero.
  public func steadySpeed(power: Double, grade: Double) -> Double {
    let wheel = max(0, power) * drivetrainEfficiency
    var low = 0.0, high = 40.0
    // Downhill with no power still rolls: find where gravity balances drag and rolling.
    if resistance(speed: 0.01, grade: grade) < 0 { low = 0.01 }
    for _ in 0..<60 {
      let mid = (low + high) / 2
      if resistance(speed: mid, grade: grade) * mid < wheel { low = mid } else { high = mid }
    }
    return (low + high) / 2
  }

  /// One step of `dt` seconds: net force accelerates the bike and rider; speed never goes below zero.
  public func advance(speed: Double, power: Double, grade: Double, dt: Double) -> Double {
    // Below walking pace propulsion is force-limited; 1 m/s keeps power / speed finite from a standstill.
    let propulsion = max(0, power) * drivetrainEfficiency / max(speed, 1)
    // Wheels add rotational inertia worth about 1 kg of extra mass (convention: Zephyr).
    let acceleration = (propulsion - resistance(speed: speed, grade: grade)) / (massKg + 1)
    return max(0, speed + acceleration * dt)
  }
}

extension RidePhysics {
  /// How long a route takes at a steady power, from the steady speed on each 100 m.
  public func estimatedSeconds(for route: Route, power: Double) -> Double {
    stride(from: 0.0, to: route.lengthM, by: 100).reduce(0) { total, distance in
      total + 100 / max(1, steadySpeed(power: power, grade: route.smoothedGrade(at: distance, ahead: 100)))
    }
  }
}
