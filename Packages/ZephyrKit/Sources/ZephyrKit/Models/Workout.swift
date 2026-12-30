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
  /// Power zone, 1–7, as the backend reads the step.
  public var zone: Int?
  /// A VO2max rep the rider may choose to ride at maximal sustainable effort, as the backend flags it.
  public var byFeel: Bool

  public init(
    kind: StepKind, durationSec: Int, powerLow: Double, powerHigh: Double? = nil, cadence: Int? = nil, allOut: Bool = false,
    freeRide: Bool = false, maxSustainable: Bool = false, cues: [WorkoutCue] = [], zone: Int? = nil, byFeel: Bool = false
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
    self.zone = zone
    self.byFeel = byFeel
  }

  private enum CodingKeys: String, CodingKey {
    case kind, durationSec, powerLow, powerHigh, cadence, allOut, freeRide, maxSustainable, cues, zone, byFeel
  }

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
    zone = try container.decodeIfPresent(Int.self, forKey: .zone)
    byFeel = try container.decodeIfPresent(Bool.self, forKey: .byFeel) ?? false
  }

  /// No ERG target: the trainer is released for an all-out effort, a free ride or a maximal sustainable rep.
  public var releasesTrainer: Bool { allOut || freeRide || maxSustainable }
  /// Runs from `powerLow` to `powerHigh` across the step: warm-ups, cool-downs and general ramps.
  public var isRamp: Bool { kind == .warmup || kind == .cooldown || kind == .ramp }
  public var isWarmupOrCooldown: Bool { kind == .warmup || kind == .cooldown }
  /// The ERG target: the middle of the range (ramps are handled per second by the player).
  public var target: Double { (powerLow + powerHigh) / 2 }
}

/// A structured ride from the library or the rider's own, as the backend serves it: both variants already expanded, with
/// their length, load and zones. Nothing on the device parses notation or scores a workout.
public struct WorkoutTemplate: Codable, Hashable, Sendable, Identifiable {
  /// One variant as ridden.
  public struct Expansion: Codable, Hashable, Sendable {
    public var steps: [WorkoutStep]
    public var durationSec: Int
    public var intensityFactor: Double
    public var tss: Double
    /// Seconds in each power zone, Z1 to Z7.
    public var zoneSeconds: [Int]
    /// The steps in order with back-to-back repeats folded: `[repeats, steps in the pattern]`.
    public var blocks: [[Int]]
    /// The work the session is about, at most four: `[repeats, index of its step]`.
    public var efforts: [[Int]]

    public init(steps: [WorkoutStep], durationSec: Int, intensityFactor: Double, tss: Double, zoneSeconds: [Int],
                blocks: [[Int]] = [], efforts: [[Int]] = []) {
      self.steps = steps
      self.durationSec = durationSec
      self.intensityFactor = intensityFactor
      self.tss = tss
      self.zoneSeconds = zoneSeconds
      self.blocks = blocks
      self.efforts = efforts
    }
  }

  public var id: String
  public var name: String
  public var category: WorkoutCategory
  /// The category, with a short-rep set's work-to-rest pattern.
  public var kindTitle: String
  public var summary: String
  /// The workout every length of it shares; the library shows one card per family.
  public var family: String
  /// Set for fitness tests: how the ride turns into a result.
  public var test: FitnessTest?
  /// A long ride with its efforts placed for fatigue resistance; the planner may use it as the week's long ride.
  public var isLongRide: Bool
  /// The notation the builder copies or edits.
  public var notation: String
  /// Peak target as a fraction of FTP, for the session card's intensity bar.
  public var peakTarget: Double
  /// A VO2max session whose reps the rider may ride at maximal sustainable effort.
  public var offersMaxSustainableEffort: Bool
  public var indoor: Expansion
  public var outdoor: Expansion

  public init(
    id: String, name: String, category: WorkoutCategory, kindTitle: String? = nil, summary: String, family: String? = nil,
    test: FitnessTest? = nil, isLongRide: Bool = false, notation: String = "", peakTarget: Double = 0,
    offersMaxSustainableEffort: Bool = false, indoor: Expansion, outdoor: Expansion
  ) {
    self.id = id
    self.name = name
    self.category = category
    self.kindTitle = kindTitle ?? category.title
    self.summary = summary
    self.family = family ?? id
    self.test = test
    self.isLongRide = isLongRide
    self.notation = notation
    self.peakTarget = peakTarget
    self.offersMaxSustainableEffort = offersMaxSustainableEffort
    self.indoor = indoor
    self.outdoor = outdoor
  }

  /// The rider's own workout from the builder, not the catalog's.
  public var isCustom: Bool { CustomWorkout.isCustom(id) }

  public func expansion(for variant: RideVariant) -> Expansion { variant == .indoor ? indoor : outdoor }

  public func steps(for variant: RideVariant) -> [WorkoutStep] { expansion(for: variant).steps }
  /// The indoor steps, as profile thumbnails draw a workout.
  public var steps: [WorkoutStep] { indoor.steps }
  public func durationSec(for variant: RideVariant = .outdoor) -> Int { expansion(for: variant).durationSec }
  public func durationMinutes(for variant: RideVariant = .outdoor) -> Int { durationSec(for: variant) / 60 }
  public func intensityFactor(for variant: RideVariant = .outdoor) -> Double { expansion(for: variant).intensityFactor }
  public func tss(for variant: RideVariant = .outdoor) -> Double { expansion(for: variant).tss }
  public func zoneSeconds(for variant: RideVariant = .indoor) -> [Int] { expansion(for: variant).zoneSeconds }
}
