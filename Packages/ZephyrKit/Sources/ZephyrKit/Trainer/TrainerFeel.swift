import Foundation

/// How the trainer feels the road in SIM: a layer between the world and the trainer only. It never touches the world's
/// physics, the speed, the elevation recorded, an ERG target or the training load (spec/engine/ride-simulation.md).
/// The ride engine applies it; this is the rider's setting.
nonisolated public struct TrainerFeel: Codable, Hashable, Sendable {
  /// Share of the road's grade the trainer simulates, 0–100%.
  public var difficulty: Double
  /// Share of the difficulty-scaled grade a descent keeps, 0–100%, never steeper than `descentFloor`.
  public var descentShare: Double
  /// The road felt as its average over `steadyWindowM`, so a climb's short spikes don't jump the resistance.
  public var steadyClimb: Bool
  /// Virtual gears set the resistance for trainers without a real drivetrain change.
  public var virtualShifting: Bool
  /// Road feel on trainers that shake the bike, and its strength as a share of the standard peaks (`roadFeelStrengths`).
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

  /// The road feel strength setting: a share of the peaks, 25–150% in 25% steps.
  public static let roadFeelStrengths: [Double] = [0.25, 0.5, 0.75, 1, 1.25, 1.5]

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

}

/// Virtual gears, as Zwift's: 24 ratios from 0.75 to 5.49; the ride engine sets the trainer's grade from them.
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

}
