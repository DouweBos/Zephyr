import Foundation

public enum WorkoutCategory: String, Codable, CaseIterable, Sendable, Identifiable {
  case recovery, endurance, tempo, sweetSpot, threshold, vo2max, anaerobic, sprint, torque, test

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .recovery: "Recovery"
    case .endurance: "Endurance"
    case .tempo: "Tempo"
    case .sweetSpot: "Sweet Spot"
    case .threshold: "Threshold"
    case .vo2max: "VO2max"
    case .anaerobic: "Anaerobic"
    case .sprint: "Sprints"
    case .torque: "Torque"
    case .test: "Tests"
    }
  }

  /// Sessions that count as a hard day: the planner never puts two of them back to back.
  public var isKey: Bool {
    switch self {
    case .recovery, .endurance: false
    default: true
    }
  }

  public var symbol: String {
    switch self {
    case .recovery: "leaf"
    case .endurance: "road.lanes"
    case .tempo: "metronome"
    case .sweetSpot: "scope"
    case .threshold: "gauge.with.dots.needle.67percent"
    case .vo2max: "lungs"
    case .anaerobic: "flame"
    case .sprint: "bolt"
    case .torque: "gearshape.2"
    case .test: "stopwatch"
    }
  }

  /// What to look for outdoors, where nothing holds the watts for you.
  public var outdoorCue: String {
    switch self {
    case .recovery: "Flat roads, small gear, chat pace."
    case .endurance: "Rolling roads; keep climbs in the range rather than surging."
    case .tempo: "A long flat stretch or a steady drag; settle in."
    case .sweetSpot: "A steady climb or quiet flat road without junctions."
    case .threshold: "A climb that takes the full interval, or a long open road."
    case .vo2max: "A 3–6 minute climb is ideal; recover rolling back down."
    case .anaerobic: "Short climbs or a safe flat road; go hard from the start."
    case .sprint: "A quiet road with a clear run-out; seated and standing starts."
    case .torque: "A steady climb or a headwind in a big gear; stay seated, upper body still."
    case .test: "A quiet, steady drag or flat road you can ride the same way next time."
    }
  }
}

/// Indoor sessions run in ERG at exact watts; outdoor sessions give a range and a cue.
public enum RideVariant: String, Codable, CaseIterable, Sendable {
  case outdoor, indoor

  public var title: String { self == .outdoor ? "Outdoor" : "Indoor" }
  public var symbol: String { self == .outdoor ? "sun.max" : "bicycle" }
}

public enum StepKind: String, Codable, Sendable {
  case warmup, steady, interval, recovery, cooldown
  /// A ramp in the body of the workout, between two percentages; it counts as work, unlike a warm-up or cool-down.
  case ramp

  /// The Worker's and Garmin's names for the same thing.
  public var deliveryKind: String {
    switch self {
    case .warmup: "warmup"
    case .steady, .interval, .ramp: "active"
    case .recovery: "recovery"
    case .cooldown: "cooldown"
    }
  }
}

/// A line of text shown to the rider `offsetSec` into a step, like Zwift's text events.
public struct WorkoutCue: Codable, Hashable, Sendable {
  public var offsetSec: Int
  public var text: String

  public init(offsetSec: Int = 0, text: String) {
    self.offsetSec = offsetSec
    self.text = text
  }
}

/// One block of a workout. Power is a fraction of FTP; warm-ups, cool-downs and ramps run from `powerLow` to `powerHigh`.
public struct WorkoutStep: Codable, Hashable, Sendable {
  public var kind: StepKind
  public var durationSec: Int
  public var powerLow: Double
  public var powerHigh: Double
  public var cadence: Int?
  /// Ridden all out with the trainer released; the power is only the expected effort, for load and the profile.
  public var allOut: Bool
  /// Ridden as the rider likes with the trainer released; the power is only the expected effort, for load and the profile.
  public var freeRide: Bool
  /// Ridden at the rider's maximal sustainable effort with the trainer released; the power is only a guide.
  public var maxSustainable: Bool
  public var cues: [WorkoutCue]

  public init(
    kind: StepKind, durationSec: Int, powerLow: Double, powerHigh: Double? = nil, cadence: Int? = nil, allOut: Bool = false,
    freeRide: Bool = false, maxSustainable: Bool = false, cues: [WorkoutCue] = []
  ) {
    self.kind = kind
    self.durationSec = durationSec
    self.powerLow = powerLow
    self.powerHigh = powerHigh ?? powerLow
    self.cadence = cadence
    self.allOut = allOut
    self.freeRide = freeRide
    self.maxSustainable = maxSustainable
    self.cues = cues
  }

  private enum CodingKeys: String, CodingKey { case kind, durationSec, powerLow, powerHigh, cadence, allOut, freeRide, maxSustainable, cues }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    kind = try container.decode(StepKind.self, forKey: .kind)
    durationSec = try container.decode(Int.self, forKey: .durationSec)
    powerLow = try container.decode(Double.self, forKey: .powerLow)
    powerHigh = try container.decode(Double.self, forKey: .powerHigh)
    cadence = try container.decodeIfPresent(Int.self, forKey: .cadence)
    allOut = try container.decodeIfPresent(Bool.self, forKey: .allOut) ?? false
    freeRide = try container.decodeIfPresent(Bool.self, forKey: .freeRide) ?? false
    maxSustainable = try container.decodeIfPresent(Bool.self, forKey: .maxSustainable) ?? false
    cues = try container.decodeIfPresent([WorkoutCue].self, forKey: .cues) ?? []
  }

  /// No ERG target: the trainer is released for an all-out effort, a free ride or a maximal sustainable rep.
  public var releasesTrainer: Bool { allOut || freeRide || maxSustainable }
  /// Runs from `powerLow` to `powerHigh` across the step: warm-ups, cool-downs and general ramps.
  public var isRamp: Bool { kind == .warmup || kind == .cooldown || kind == .ramp }
  public var isWarmupOrCooldown: Bool { kind == .warmup || kind == .cooldown }
  /// The ERG target: the middle of the range (ramps are handled per second by the player).
  public var target: Double { (powerLow + powerHigh) / 2 }
}

/// A structured ride from the library. The same template yields the indoor and the outdoor variant.
public struct WorkoutTemplate: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var name: String
  public var category: WorkoutCategory
  public var summary: String
  public var steps: [WorkoutStep]
  /// The workout every length of it shares; the library shows one card per family.
  public var family: String
  /// Set for fitness tests: how the ride turns into a result.
  public var test: FitnessTest?
  /// A long ride with its efforts placed for fatigue resistance; the planner may use it as the week's long ride.
  public var isLongRide: Bool

  public init(
    id: String, name: String, category: WorkoutCategory, summary: String, steps: [WorkoutStep],
    family: String? = nil, test: FitnessTest? = nil, isLongRide: Bool = false
  ) {
    self.id = id
    self.name = name
    self.category = category
    self.summary = summary
    self.steps = steps
    self.family = family ?? id
    self.test = test
    self.isLongRide = isLongRide
  }

  /// The rider's own workout from the builder, not the catalog's.
  public var isCustom: Bool { CustomWorkout.isCustom(id) }

  /// Indoor endurance is denser than outdoor (no coasting), so long steady blocks are trimmed by a quarter; a custom
  /// workout is ridden as the rider wrote it.
  public func steps(for variant: RideVariant) -> [WorkoutStep] {
    switch variant {
    case .indoor:
      guard category == .endurance || category == .recovery, !isCustom else { return steps }
      return steps.map { step in
        guard step.kind == .steady, step.durationSec >= 20 * 60 else { return step }
        var trimmed = step
        trimmed.durationSec = max(15 * 60, Int((Double(step.durationSec) * 0.75 / 60).rounded(.down)) * 60)
        return trimmed
      }
    case .outdoor:
      // Outdoors nobody holds a single number: give every steady block a ±3% band.
      return steps.map { step in
        guard !step.isRamp, step.powerLow == step.powerHigh else { return step }
        var banded = step
        banded.powerLow = step.powerLow - 0.03
        banded.powerHigh = step.powerHigh + 0.03
        return banded
      }
    }
  }

  public func durationSec(for variant: RideVariant = .outdoor) -> Int {
    steps(for: variant).reduce(0) { $0 + $1.durationSec }
  }

  public func durationMinutes(for variant: RideVariant = .outdoor) -> Int { durationSec(for: variant) / 60 }

  /// Normalized-power intensity factor: fourth-power mean of the targets, as NP would see a perfect execution. Sprints
  /// are smoothed over 30 s first, as NP smooths them, so a few seconds at 180% don't score as minutes of it.
  public func intensityFactor(for variant: RideVariant = .outdoor) -> Double {
    let steps = steps(for: variant)
    let total = Double(steps.reduce(0) { $0 + $1.durationSec })
    guard total > 0 else { return 0 }
    if Self.isSprintHeavy(steps) { return Self.smoothedIntensity(steps) }
    let fourth = steps.reduce(0.0) { $0 + pow($1.target, 4) * Double($1.durationSec) }
    return pow(fourth / total, 0.25)
  }

  /// Sprint efforts are under the 30 s NP window and far above threshold.
  static let sprintSeconds = 30
  static let sprintTarget = 1.5

  static func isSprintHeavy(_ steps: [WorkoutStep]) -> Bool {
    steps.contains { $0.durationSec < sprintSeconds && $0.target >= sprintTarget }
  }

  /// NP's way: targets second by second (ramps interpolated), a 30 s rolling mean, then the fourth-power mean.
  static func smoothedIntensity(_ steps: [WorkoutStep]) -> Double {
    var series: [Double] = []
    for step in steps {
      let n = step.durationSec
      for i in 0..<n {
        series.append(step.isRamp && n > 1 ? step.powerLow + (step.powerHigh - step.powerLow) * Double(i) / Double(n - 1)
                                           : step.target)
      }
    }
    let window = sprintSeconds
    guard series.count >= window else { return pow(series.map { pow($0, 4) }.reduce(0, +) / Double(max(series.count, 1)), 0.25) }
    var sum = series[0..<window].reduce(0, +)
    var fourth = pow(sum / Double(window), 4)
    for i in window..<series.count {
      sum += series[i] - series[i - window]
      fourth += pow(sum / Double(window), 4)
    }
    return pow(fourth / Double(series.count - window + 1), 0.25)
  }

  public func tss(for variant: RideVariant = .outdoor) -> Double {
    let intensity = intensityFactor(for: variant)
    return Double(durationSec(for: variant)) / 3600 * intensity * intensity * 100
  }

  /// Peak target as a fraction of FTP, for the session card's intensity bar.
  public var peakTarget: Double { steps.map(\.powerHigh).max() ?? 0 }
}
