import Foundation

/// Watts to speed on a road: the steady-state cycling power model (rolling resistance, gravity, drag, drivetrain loss)
/// with the rider's mass as inertia, so speed builds and fades rather than jumping.
nonisolated public struct RidePhysics: Hashable, Sendable {
  public var riderKg: Double
  public var bikeKg = 8.0
  public var cda = 0.32
  public var crr = 0.004
  /// Vibration loss on a rough surface as a Crr at `vibrationReferenceSpeed`: its force grows with speed, so the power it
  /// takes grows with speed squared.
  public var vibration = 0.0
  public static let vibrationReferenceSpeed = 27.5 / 3.6
  public var drivetrainEfficiency = 0.975
  public var airDensity = 1.225
  public static let gravity = 9.80665

  public init(riderKg: Double) {
    self.riderKg = riderKg
  }

  public var massKg: Double { riderKg + bikeKg }

  /// Rolling on `surface`: the tyre's Crr, and the vibration the roughness adds on top of it.
  public mutating func roll(on surface: RoadSurface) {
    crr = surface.crr - surface.vibrationCrr
    vibration = surface.vibrationCrr
  }

  /// Resisting force in newtons at a speed (m/s) on a grade (rise over run); `draft` is the share of air drag another
  /// rider's slipstream takes away (see `Drafting`).
  public func resistance(speed: Double, grade: Double, draft: Double = 0) -> Double {
    let angle = atan(grade)
    let rolling = massKg * Self.gravity * crr * cos(angle)
    let climbing = massKg * Self.gravity * sin(angle)
    let drag = 0.5 * airDensity * cda * (1 - draft) * speed * abs(speed)
    let shaking = massKg * Self.gravity * vibration * speed / Self.vibrationReferenceSpeed
    return rolling + climbing + drag + shaking
  }

  /// The speed (m/s) a steady power holds on a grade. Bisection: resistance × speed rises with speed above zero.
  public func steadySpeed(power: Double, grade: Double, draft: Double = 0) -> Double {
    let wheel = max(0, power) * drivetrainEfficiency
    var low = 0.0, high = 40.0
    // Downhill with no power still rolls: find where gravity balances drag and rolling.
    if resistance(speed: 0.01, grade: grade, draft: draft) < 0 { low = 0.01 }
    for _ in 0..<60 {
      let mid = (low + high) / 2
      if resistance(speed: mid, grade: grade, draft: draft) * mid < wheel { low = mid } else { high = mid }
    }
    return (low + high) / 2
  }

  /// The power (W at the pedals) that holds a steady speed on a grade; zero where the road alone carries it.
  public func steadyPower(speed: Double, grade: Double, draft: Double = 0) -> Double {
    max(0, resistance(speed: speed, grade: grade, draft: draft) * speed / drivetrainEfficiency)
  }

  /// Watts at the pedals a draft saves at this speed: only air drag shrinks, by the share `draft` takes off it
  /// (½ρCdA·s·v³ through the drivetrain), so it's large on the flat and fast and little up a climb. For the HUD.
  public func draftSaving(speed: Double, draft: Double) -> Double {
    let share = min(1, max(0, draft)), v = max(0, speed)
    return 0.5 * airDensity * cda * share * v * v * v / drivetrainEfficiency
  }

  /// One step of `dt` seconds: net force accelerates the bike and rider; speed never goes below zero.
  public func advance(speed: Double, power: Double, grade: Double, draft: Double = 0, dt: Double) -> Double {
    // Below walking pace propulsion is force-limited; 1 m/s keeps power / speed finite from a standstill.
    let propulsion = max(0, power) * drivetrainEfficiency / max(speed, 1)
    // Wheels add rotational inertia worth about 1 kg of extra mass (convention: Zephyr).
    let acceleration = (propulsion - resistance(speed: speed, grade: grade, draft: draft)) / (massKg + 1)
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

  /// The first `metres` of a lap at a steady `power`.
  public func estimatedSeconds(for route: Route, power: Double, to metres: Double) -> Double {
    stride(from: 0.0, to: metres, by: 100).reduce(0) { total, distance in
      total + min(100, metres - distance) / max(1, steadySpeed(power: power, grade: route.smoothedGrade(at: distance, ahead: 100)))
    }
  }
}
