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

/// The state of an indoor ride: where in the workout we are, ERG paused or not, intensity scaling, skips.
/// Time advances only through `advance(by:)`, so it's deterministic in tests. Codable, so a ride's checkpoint resumes it
/// at the same step.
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

  /// Feeds the last second's power and cadence: guards against the ERG spiral, and on a test that ends on failure,
  /// jumps to the cool-down once the rider cracks.
  public mutating func observe(power: Double?, cadence: Double?) {
    guardSpiral(cadence: cadence)
    guard endsOnFailure, !endedOnFailure, !isPaused, let current, current.kind == .interval, let target = targetWatts else { return }
    lowPowerSec = (power ?? 0) < Double(target) * 0.85 ? lowPowerSec + 1 : 0
    lowCadenceSec = (cadence ?? 0) < 50 ? lowCadenceSec + 1 : 0
    guard lowPowerSec >= 15 || lowCadenceSec >= 10 else { return }
    endedOnFailure = true
    if let cooldown = intervals.last(where: { $0.kind == .cooldown }) { position = max(position, cooldown.startSec) }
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

  /// ERG holds an interval of `PowerMatch.shortIntervalS` or shorter: power match pauses through it.
  public var pausesPowerMatch: Bool {
    guard ergWatts != nil, let current else { return false }
    return current.durationSec <= PowerMatch.shortIntervalS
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

  /// A ramp test is ridden into failure on purpose, so it's never eased. Stopping counts: restarting into a held target
  /// is the spiral's worst case.
  private mutating func guardSpiral(cadence: Double?) {
    guard !endsOnFailure, !isPaused, let cadence else { return }
    if isErgEased {
      spinSec = cadence >= resumeCadence ? spinSec + 1 : 0
      if spinSec >= Self.recoverSeconds { isErgEased = false; spinSec = 0 }
    } else if !isErgPaused, targetWatts != nil {
      spiralSec = cadence < Self.spiralCadence ? spiralSec + 1 : 0
      if spiralSec >= Self.spiralSeconds { isErgEased = true; spiralSec = 0 }
    } else {
      spiralSec = 0
    }
  }

  public var nextTargetWatts: Int? {
    next.map { Int(($0.target(at: 0) * intensity).rounded()) }
  }

  public mutating func advance(by seconds: Int = 1) {
    guard !isPaused, !isFinished else { return }
    elapsed += seconds
    position = min(position + seconds, totalSec)
  }

  public mutating func skipInterval() {
    guard let current else { return }
    position = current.endSec
  }

  /// Seconds an interval grows by each time it's extended.
  public static let extendSeconds = 60

  /// Holds the current interval `seconds` longer, the rest of the workout moving back with it; recorded ride time is
  /// unchanged, so the extra is ridden, not skipped.
  public mutating func extendInterval(by seconds: Int = WorkoutPlayer.extendSeconds) {
    guard let index = currentIndex, seconds > 0 else { return }
    intervals = intervals.map { interval in
      guard interval.index >= index else { return interval }
      return ResolvedInterval(index: interval.index, startSec: interval.startSec + (interval.index > index ? seconds : 0),
                              durationSec: interval.durationSec + (interval.index == index ? seconds : 0), kind: interval.kind,
                              lowWatts: interval.lowWatts, highWatts: interval.highWatts, cadence: interval.cadence,
                              allOut: interval.allOut, freeRide: interval.freeRide, maxSustainable: interval.maxSustainable,
                              cues: interval.cues)
    }
  }

  public mutating func togglePause() { isPaused.toggle() }
  public mutating func toggleErg() {
    isErgPaused.toggle()
    isErgEased = false
  }

  public mutating func adjustIntensity(by delta: Double) {
    intensity = min(1.3, max(0.7, ((intensity + delta) * 100).rounded() / 100))
  }
}

/// Collects per-second samples during a ride and turns them into an `Activity`. A ride resumed after the app closed
/// carries on in the same recorder, its clock jumping the gap, so it saves as one ride with a pause.
public struct RideRecorder: Codable, Sendable {
  /// Seconds since `startDate` of each sample: 0, 1, 2… until a resume skips the time the app was closed.
  public private(set) var time: [Int] = []
  public private(set) var power: [Double] = []
  public private(set) var heartRate: [Double] = []
  public private(set) var cadence: [Double] = []
  public private(set) var distance: [Double] = []
  public private(set) var altitude: [Double] = []
  /// Seconds of power each source supplied; the ride is credited to the one that supplied most.
  public private(set) var powerSeconds: [PowerSource: Int] = [:]
  /// Every trainer and sensor that supplied a reading, in the order they first did.
  public private(set) var devices: [RideDevice] = []
  public let startDate: Date

  public init(startDate: Date = .now) {
    self.startDate = startDate
  }

  public mutating func record(power: Double?, heartRate: Double?, cadence: Double?, source: PowerSource? = nil,
                              devices: [RideDevice] = []) {
    for device in devices where !self.devices.contains(device) { self.devices.append(device) }
    time.append((time.last ?? -1) + 1 + pendingGap)
    pendingGap = 0
    self.power.append(power ?? 0)
    self.heartRate.append(heartRate ?? 0)
    self.cadence.append(cadence ?? 0)
    if let source, power != nil { powerSeconds[source, default: 0] += 1 }
  }

  /// The source that supplied most of the ride's power (the trainer on a tie, as the one a meter fell back to).
  public var powerSource: PowerSource? {
    powerSeconds.max { a, b in
      a.value != b.value ? a.value < b.value : (a.key.kind == .trainer ? 1 : 0, a.key.name) < (b.key.kind == .trainer ? 1 : 0, b.key.name)
    }?.key
  }

  /// Where on the road the rider is this second, for rides in a world; recorded alongside `record(power:…)`.
  public mutating func record(distanceM: Double, altitudeM: Double) {
    distance.append(distanceM)
    altitude.append(altitudeM)
  }

  public var seconds: Int { power.count }
  /// Seconds from the start to the last sample, the pauses of a resumed ride included.
  public var elapsedSec: Int { (time.last ?? -1) + 1 }
  private var pendingGap = 0

  /// Picks the ride up again at `date` after the app closed mid-ride: the next sample is stamped then, leaving a pause.
  public mutating func resume(at date: Date) {
    pendingGap = max(0, Int(date.timeIntervalSince(startDate)) - elapsedSec)
  }

  public func activity(name: String, sessionID: String?, ftp: Double, profile: AthleteProfile) -> Activity {
    let hasHR = heartRate.contains { $0 > 0 }
    let hasCadence = cadence.contains { $0 > 0 }
    let streams = ActivityStreams(
      time: time.count == power.count ? time : Array(0..<power.count), power: power, heartRate: hasHR ? heartRate : nil, cadence: hasCadence ? cadence : nil,
      distance: distance.count == power.count && !distance.isEmpty ? distance : nil,
      altitude: altitude.count == power.count && !altitude.isEmpty ? altitude : nil)
    let base = Activity(
      id: "zephyr-\(UUID().uuidString)", source: .zephyr, name: name, sport: .virtualRide, startDate: startDate,
      durationSec: max(power.count, elapsedSec), movingSec: elapsedSec > power.count ? power.count : nil,
      avgHeartRate: hasHR ? average(heartRate.filter { $0 > 0 }) : nil,
      maxHeartRate: hasHR ? heartRate.max() : nil,
      avgCadence: hasCadence ? average(cadence.filter { $0 > 0 }) : nil,
      kilojoules: power.reduce(0, +) / 1000, streams: streams, plannedSessionID: sessionID)
    var scored = TrainingLoad.score(base, ftp: ftp, profile: profile).0
    scored.powerSource = powerSource
    scored.devices = devices.isEmpty ? nil : devices
    return scored
  }

  /// A lap from each mark (seconds into the ride) to the next, the first from the start, with its average power and
  /// heart rate; marks past the end or repeated are dropped.
  public func laps(at marks: [Int]) -> [Lap] {
    let starts = Array(Set([0] + marks.filter { $0 > 0 && $0 < seconds })).sorted()
    return starts.enumerated().map { k, start in
      let end = k + 1 < starts.count ? starts[k + 1] : seconds
      let heart = heartRate[start..<end].filter { $0 > 0 }
      return Lap(startSec: start, durationSec: end - start, avgPower: average(Array(power[start..<end])),
                 avgHeartRate: average(Array(heart)))
    }
  }

  /// The training load of the seconds in `range` alone: a workout ridden inside a longer ride.
  public func load(over range: Range<Int>, ftp: Double, profile: AthleteProfile) -> Double? {
    let range = range.clamped(to: 0..<seconds)
    guard !range.isEmpty else { return nil }
    var part = RideRecorder(startDate: startDate.addingTimeInterval(TimeInterval(range.lowerBound)))
    part.power = Array(power[range])
    part.heartRate = Array(heartRate[range])
    part.cadence = Array(cadence[range])
    return part.activity(name: "", sessionID: nil, ftp: ftp, profile: profile).tss
  }

  private func average(_ values: [Double]) -> Double? {
    values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
  }
}
