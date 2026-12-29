import Foundation

/// How the trainer feels the road in SIM: a layer between the world and the trainer only. It never touches the world's
/// physics, the speed, the elevation recorded, an ERG target or the training load (spec/engine/ride-simulation.md).
nonisolated public struct TrainerFeel: Codable, Hashable, Sendable {
  /// Share of the road's grade the trainer simulates, 0–100%.
  public var difficulty: Double
  /// Share of the difficulty-scaled grade a descent keeps, 0–100%, never steeper than `descentFloor`.
  public var descentShare: Double
  /// The road felt as its average over `steadyWindowM`, so a climb's short spikes don't jump the resistance.
  public var steadyClimb: Bool
  /// Virtual gears set the resistance for trainers without a real drivetrain change.
  public var virtualShifting: Bool
  /// Road feel on trainers that shake the bike, and its strength as a share of the standard peaks (`RoadFeel.strengths`).
  public var roadFeel: Bool
  public var roadFeelStrength: Double

  public init(difficulty: Double = TrainerFeel.defaultDifficulty, descentShare: Double = TrainerFeel.defaultDescentShare,
              steadyClimb: Bool = false, virtualShifting: Bool = false, roadFeel: Bool = true, roadFeelStrength: Double = 1) {
    self.difficulty = difficulty
    self.descentShare = descentShare
    self.steadyClimb = steadyClimb
    self.virtualShifting = virtualShifting
    self.roadFeel = roadFeel
    self.roadFeelStrength = roadFeelStrength
  }

  /// The vibration for a surface at a speed (m/s) as the rider set it: off when they turned road feel off.
  public func roadFeel(on surface: RoadSurface, speed: Double) -> RoadFeel {
    roadFeel ? RoadFeel.on(surface, speed: speed, strength: roadFeelStrength) : .off
  }

  public static let standard = TrainerFeel()
  /// Zwift's default: half the real grade.
  public static let defaultDifficulty = 0.5
  /// Zwift halves descents again before the difficulty.
  public static let defaultDescentShare = 0.5
  /// Indoors nothing coasts: a descent never asks less than this, so the legs keep something to push.
  public static let descentFloor = -0.02
  /// The steady climb's window: 75 m behind to 125 m ahead, about 50 s at climbing speed, centred 25 m ahead like the
  /// world's own 50 m grade so the trainer leads the road by as much.
  public static let steadyWindowM = 200.0
  public static let steadyBehindM = 75.0

  /// The grade the trainer starts from: the world's grade, or with steady climb on, the longer average.
  public func roadGrade(on route: Route, at distanceM: Double) -> Double {
    guard steadyClimb else { return route.smoothedGrade(at: distanceM) }
    let from = route.isLoop ? distanceM - Self.steadyBehindM : max(0, distanceM - Self.steadyBehindM)
    return route.smoothedGrade(at: from, ahead: Self.steadyWindowM)
  }

  /// A grade as felt: scaled by the difficulty, and a descent eased by its share down to the floor.
  public func feltGrade(_ grade: Double) -> Double {
    let scaled = grade * min(1, max(0, difficulty))
    guard scaled < 0 else { return scaled }
    return max(scaled * min(1, max(0, descentShare)), Self.descentFloor)
  }
}

/// Virtual gears, as Zwift's: 24 ratios from 0.75 to 5.49. The trainer's grade is set so pedalling at a cadence feels
/// as the virtual gear would on the road, with the bike left in one real gear on the trainer.
nonisolated public struct VirtualGears: Codable, Hashable, Sendable {
  public static let ratios: [Double] = [
    0.75, 0.87, 0.99, 1.11, 1.23, 1.38, 1.53, 1.68, 1.86, 2.04, 2.22, 2.40,
    2.61, 2.82, 3.03, 3.24, 3.49, 3.74, 3.99, 4.24, 4.54, 4.84, 5.14, 5.49
  ]
  /// The gear a ride starts in, and the real gear the trainer is assumed to spin at: here shifting changes nothing.
  public static let neutral = 12
  public static var count: Int { ratios.count }
  /// A 700×25c wheel.
  public static let wheelCircumferenceM = 2.105
  /// The steepest grade a gear asks of the trainer.
  public static let maxGrade = 0.25

  public private(set) var gear: Int

  public init(gear: Int = VirtualGears.neutral) {
    self.gear = min(Self.count, max(1, gear))
  }

  public var ratio: Double { Self.ratios[gear - 1] }

  /// One gear harder (positive) or easier; stops at either end.
  public mutating func shift(by steps: Int) {
    gear = min(Self.count, max(1, gear + steps))
  }

  /// The grade that makes the trainer ask, at this cadence, the power the virtual gear would on a road of `felt` grade.
  /// At the trainer's real gear the wheel turns at v; in the virtual gear at k·v (k the ratio over neutral's), which
  /// meets k·F(k·v) at the pedals. Solving m·g·(crr + g′) + Cw·v² = k·F(k·v) for g′ gives the formula below.
  public static func trainerGrade(felt: Double, gear: Int, cadence: Double?, crr: Double, draft: Double, massKg: Double) -> Double {
    let k = VirtualGears(gear: gear).ratio / ratios[neutral - 1]
    let air = RidePhysics(riderKg: 0)
    let cw = 0.5 * air.airDensity * air.cda * (1 - min(1, max(0, draft)))
    let wheel = max(0, cadence ?? 0) / 60 * ratios[neutral - 1] * wheelCircumferenceM
    let weight = massKg * RidePhysics.gravity
    let grade = k * (crr + felt) - crr + cw * wheel * wheel * (k * k * k - 1) / weight
    return min(maxGrade, max(TrainerFeel.descentFloor, grade))
  }
}

/// The cadence a virtual gear is reckoned at: the last few seconds' average, so a pedal stroke's few rpm of wobble don't
/// move a high gear's grade past the resend step every second and set the trainer hunting.
nonisolated public struct CadenceAverage: Hashable, Sendable {
  public static let windowS = 3
  private var samples: [Double] = []

  public init() {}

  /// One second's cadence; none (no sensor) forgets the window.
  public mutating func add(_ cadence: Double?) {
    guard let cadence else { return samples.removeAll() }
    samples = Array((samples + [cadence]).suffix(Self.windowS))
  }

  public var value: Double? { samples.isEmpty ? nil : samples.reduce(0, +) / Double(samples.count) }
}
