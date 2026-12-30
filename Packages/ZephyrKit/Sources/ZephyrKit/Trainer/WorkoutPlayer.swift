import Foundation

/// One interval of a session with absolute targets for the rider's FTP.
public struct ResolvedInterval: Codable, Hashable, Sendable, Identifiable {
  public let index: Int
  public let startSec: Int
  public let durationSec: Int
  public let kind: StepKind
  public let lowWatts: Double
  public let highWatts: Double
  public let cadence: Int?
  /// Ridden all out: the trainer is released and the watts are only the expected effort.
  public let allOut: Bool
  /// A free ride: the trainer is released, nothing is asked and the watts are only the expected effort.
  public let freeRide: Bool
  /// A rep at maximal sustainable effort: the trainer is released and the watts are only a guide.
  public let maxSustainable: Bool
  public let cues: [WorkoutCue]

  public init(
    index: Int, startSec: Int, durationSec: Int, kind: StepKind, lowWatts: Double, highWatts: Double, cadence: Int?,
    allOut: Bool, freeRide: Bool = false, maxSustainable: Bool = false, cues: [WorkoutCue] = []
  ) {
    self.index = index
    self.startSec = startSec
    self.durationSec = durationSec
    self.kind = kind
    self.lowWatts = lowWatts
    self.highWatts = highWatts
    self.cadence = cadence
    self.allOut = allOut
    self.freeRide = freeRide
    self.maxSustainable = maxSustainable
    self.cues = cues
  }

  public var id: Int { index }
  public var endSec: Int { startSec + durationSec }

  /// ERG target at `offset` seconds into the interval: ramps climb, everything else holds the middle.
  public func target(at offset: Int) -> Double {
    guard kind == .warmup || kind == .cooldown || kind == .ramp, durationSec > 0 else { return (lowWatts + highWatts) / 2 }
    let progress = Double(min(max(offset, 0), durationSec)) / Double(durationSec)
    return lowWatts + (highWatts - lowWatts) * progress
  }

  public var label: String {
    switch kind {
    case .warmup: "Warm-up"
    case .cooldown: "Cool-down"
    case .ramp: "Ramp"
    case .recovery: "Recover"
    case .interval: maxSustainable ? "Max sustainable" : "Interval"
    case .steady: freeRide ? "Free ride" : "Steady"
    }
  }
}

/// A workout under way as the ride engine reports it: where in the workout the ride is, ERG paused or eased, intensity
/// scaling. The engine moves it on; the app reads it.
public struct WorkoutPlayer: Codable, Sendable {
  public private(set) var intervals: [ResolvedInterval]
  public private(set) var elapsed = 0
  /// Seconds of workout time; skipping jumps it ahead without adding ride time.
  public private(set) var position = 0
  public private(set) var isErgPaused = false
  public private(set) var isPaused = false
  /// 1.0 = as planned; ±0.05 per tap.
  public private(set) var intensity = 1.0

  public init(template: WorkoutTemplate, ftp: Double, variant: RideVariant = .indoor) {
    var start = 0
    intervals = template.steps(for: variant).enumerated().map { index, step in
      defer { start += step.durationSec }
      return ResolvedInterval(index: index, startSec: start, durationSec: step.durationSec, kind: step.kind,
                              lowWatts: step.powerLow * ftp, highWatts: step.powerHigh * ftp, cadence: step.cadence,
                              allOut: step.allOut, freeRide: step.freeRide, maxSustainable: step.maxSustainable,
                              cues: step.cues)
    }
    endsOnFailure = template.test?.endsOnFailure ?? false
  }

  /// A ramp test ends when the rider can't hold the step: under 85% of target for 15 s, or under 50 rpm for 10 s.
  public let endsOnFailure: Bool
  public private(set) var endedOnFailure = false
  private var lowPowerSec = 0
  private var lowCadenceSec = 0

  /// ERG eased off because cadence collapsed under a held target (the "ERG spiral"); back once the legs spin again.
  public private(set) var isErgEased = false
  private var spiralSec = 0
  private var spinSec = 0
  /// Under `spiralCadence` for `spiralSec` seconds eases ERG; `resumeCadence` for `recoverSec` seconds brings it back.
  public static let spiralCadence = 45.0
  public static let spiralSeconds = 3
  public static let recoverCadence = 65.0
  public static let recoverSeconds = 2
  /// How far under a prescribed cadence the legs may spin and still bring ERG back.
  public static let recoverMargin = 5.0

  /// The cadence that brings ERG back: `recoverCadence`, or just under the step's own when it asks for less (60 rpm
  /// torque work), so a rider spinning as prescribed isn't left off ERG.
  public var resumeCadence: Double {
    guard let prescribed = current?.cadence else { return Self.recoverCadence }
    return min(Self.recoverCadence, Double(prescribed) - Self.recoverMargin)
  }

  public var totalSec: Int { intervals.last?.endSec ?? 0 }
  public var isFinished: Bool { position >= totalSec }
  public var currentIndex: Int? { intervals.firstIndex { position < $0.endSec } }
  public var current: ResolvedInterval? { currentIndex.map { intervals[$0] } }
  public var next: ResolvedInterval? { currentIndex.flatMap { $0 + 1 < intervals.count ? intervals[$0 + 1] : nil } }
  public var timeLeftInInterval: Int { current.map { $0.endSec - position } ?? 0 }
  public var timeLeft: Int { max(0, totalSec - position) }

  /// The workout's target now, scaled by the intensity; nil on an all-out step. Shown whether or not ERG holds it.
  public var targetWatts: Int? {
    guard let current, !current.allOut, !current.freeRide, !current.maxSustainable else { return nil }
    return Int((current.target(at: position - current.startSec) * intensity).rounded())
  }

  /// On a maximal sustainable rep, the watts the plan expects, shown only as a guide.
  public var guideWatts: Int? {
    guard let current, current.maxSustainable else { return nil }
    return Int((current.target(at: position - current.startSec) * intensity).rounded())
  }

  /// How long a cue stays up after it's reached.
  public static let cueSeconds = 10

  /// The cue to show now: the latest one the current interval has reached, for `cueSeconds` after it.
  public var cue: String? {
    guard let current else { return nil }
    let offset = position - current.startSec
    return current.cues.last { $0.offsetSec <= offset && offset < $0.offsetSec + Self.cueSeconds }?.text
  }

  /// What ERG holds: the target, or nil while paused, ERG is off, the step is all out or cadence has collapsed.
  public var ergWatts: Int? {
    guard !isPaused, !isErgPaused, !isErgEased else { return nil }
    return targetWatts
  }

  /// Why ERG is or isn't holding the target, for the ride's views.
  public enum ErgStatus: Hashable, Sendable { case holding, paused, off, allOut, freeRide, maxSustainable, eased }

  public var ergStatus: ErgStatus {
    if isPaused { return .paused }
    if current?.allOut == true { return .allOut }
    if current?.freeRide == true { return .freeRide }
    if current?.maxSustainable == true { return .maxSustainable }
    if isErgPaused { return .off }
    return isErgEased ? .eased : .holding
  }

  public var nextTargetWatts: Int? {
    next.map { Int(($0.target(at: 0) * intensity).rounded()) }
  }

  /// Seconds an interval grows by each time it's extended.
  public static let extendSeconds = 60
}

extension WorkoutPlayer {
  /// The workout `seconds` into interval `interval`, ERG off when `ergPaused`: a moment for previews and tests.
  public func previewing(interval: Int, seconds: Int = 0, ergPaused: Bool = false) -> WorkoutPlayer {
    let start = intervals.indices.contains(interval) ? intervals[interval].startSec : 0
    return previewing(at: start + seconds, ergPaused: ergPaused)
  }

  /// The workout at `position` seconds in.
  public func previewing(at position: Int, ergPaused: Bool? = nil) -> WorkoutPlayer {
    var player = self
    player.position = min(max(0, position), totalSec)
    player.elapsed = player.position
    if let ergPaused { player.isErgPaused = ergPaused }
    return player
  }
}
