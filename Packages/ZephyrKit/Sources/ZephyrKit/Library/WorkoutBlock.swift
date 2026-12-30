import Foundation

/// One block of the workout builder, as Zwift's editor offers them. The backend writes blocks as notation and reads
/// notation back into blocks (`POST /api/workouts/preview`), so a custom workout is stored exactly like a catalog one.
public struct WorkoutBlock: Codable, Hashable, Sendable, Identifiable {
  public enum Kind: String, CaseIterable, Codable, Sendable {
    case warmup, steady, intervals, set, ramp, freeRide, cooldown

    public var title: String {
      switch self {
      case .warmup: "Warm-up"
      case .steady: "Steady"
      case .intervals: "Intervals"
      case .set: "Set"
      case .ramp: "Ramp"
      case .freeRide: "Free ride"
      case .cooldown: "Cool-down"
      }
    }

    public var symbol: String {
      switch self {
      case .warmup: "arrow.up.right"
      case .steady: "minus"
      case .intervals: "repeat"
      case .set: "square.stack.3d.up"
      case .ramp: "chart.line.uptrend.xyaxis"
      case .freeRide: "bicycle"
      case .cooldown: "arrow.down.right"
      }
    }
  }

  /// One step of a multi-step set, such as an over-under's under, over and recovery.
  public struct Step: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var durationSec: Int
    public var power: Double
    public var cadence: Int?
    public var allOut = false
    public var cue = ""

    public init(durationSec: Int, power: Double, cadence: Int? = nil, allOut: Bool = false, cue: String = "") {
      self.durationSec = durationSec
      self.power = power
      self.cadence = cadence
      self.allOut = allOut
      self.cue = cue
    }

    private enum CodingKeys: String, CodingKey { case durationSec, power, cadence, allOut, cue }
  }

  public var id = UUID()
  public var kind: Kind
  /// The block's length; for intervals, one on-rep.
  public var durationSec: Int
  /// Share of FTP: the steady target, where a ramp starts, a free ride's expected effort, or an on-rep's target.
  public var power: Double
  /// Where a ramp ends.
  public var powerEnd: Double
  public var cadence: Int?
  /// Ridden all out with the trainer released (steady blocks and on-reps).
  public var allOut = false
  public var repeats = 1
  public var offDurationSec = 0
  public var offPower = 0.5
  public var offCadence: Int?
  /// Shown at the block's start (each on-rep's for intervals).
  public var cue = ""
  /// A set's steps, ridden in order `repeats` times.
  public var steps: [Step] = []

  public init(
    kind: Kind, durationSec: Int, power: Double, powerEnd: Double? = nil, cadence: Int? = nil, allOut: Bool = false,
    repeats: Int = 1, offDurationSec: Int = 0, offPower: Double = 0.5, offCadence: Int? = nil, cue: String = "",
    steps: [Step] = []
  ) {
    self.kind = kind
    self.durationSec = durationSec
    self.power = power
    self.powerEnd = powerEnd ?? power
    self.cadence = cadence
    self.allOut = allOut
    self.repeats = repeats
    self.offDurationSec = offDurationSec
    self.offPower = offPower
    self.offCadence = offCadence
    self.cue = cue
    self.steps = steps
  }

  private enum CodingKeys: String, CodingKey {
    case kind, durationSec, power, powerEnd, cadence, allOut, repeats, offDurationSec, offPower, offCadence, cue, steps
  }

  /// A new block with sensible defaults, as the builder adds it.
  public static func new(_ kind: Kind) -> WorkoutBlock {
    switch kind {
    case .warmup: WorkoutBlock(kind: .warmup, durationSec: 600, power: 0.45, powerEnd: 0.70)
    case .steady: WorkoutBlock(kind: .steady, durationSec: 600, power: 0.65)
    case .intervals: WorkoutBlock(kind: .intervals, durationSec: 240, power: 1.05, repeats: 4, offDurationSec: 180, offPower: 0.50)
    case .freeRide: WorkoutBlock(kind: .freeRide, durationSec: 600, power: 0.60)
    case .cooldown: WorkoutBlock(kind: .cooldown, durationSec: 480, power: 0.65, powerEnd: 0.40)
    case .ramp: WorkoutBlock(kind: .ramp, durationSec: 300, power: 0.70, powerEnd: 1.00)
    // Over-unders, as the catalog rides them: two minutes under threshold, one over, twice, then recover.
    case .set:
      WorkoutBlock(kind: .set, durationSec: 0, power: 1.05, repeats: 3, steps: [
        Step(durationSec: 120, power: 0.95), Step(durationSec: 60, power: 1.05), Step(durationSec: 120, power: 0.95),
        Step(durationSec: 60, power: 1.05), Step(durationSec: 240, power: 0.50),
      ])
    }
  }

  public var totalSec: Int {
    switch kind {
    case .intervals: repeats * (durationSec + offDurationSec)
    case .set: repeats * steps.reduce(0) { $0 + $1.durationSec }
    default: durationSec
    }
  }

  /// The hardest target in the block, for its colour.
  public var peakPower: Double {
    kind == .set ? steps.map(\.power).max() ?? power : max(power, powerEnd)
  }
}
