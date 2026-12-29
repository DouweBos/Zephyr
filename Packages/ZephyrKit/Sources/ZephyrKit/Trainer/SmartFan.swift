import Foundation

/// What a smart fan follows in a ride (spec/engine/smart-fan.md).
nonisolated public enum FanMode: String, Codable, CaseIterable, Hashable, Sendable {
  case speed, heartRate, fixed, off

  public var title: String {
    switch self {
    case .speed: "Follow speed"
    case .heartRate: "Follow heart rate"
    case .fixed: "Fixed"
    case .off: "Off"
    }
  }

  public var symbol: String {
    switch self {
    case .speed: "speedometer"
    case .heartRate: "heart"
    case .fixed: "fan"
    case .off: "fan.slash"
    }
  }
}

/// A rider's fan: the mode and the curves that turn speed or heart rate into the fan's percent.
nonisolated public struct FanSettings: Codable, Hashable, Sendable {
  public var mode: FanMode = .speed
  public var fixedPercent = 60
  /// Follow speed: off below `startKph`, `lowestPercent` there, rising in a straight line to 100% at `fullKph`.
  public var startKph = 10.0
  public var fullKph = 45.0
  public var lowestPercent = 20
  /// Follow heart rate: the percent in each heart-rate zone, Z1 to Z5.
  public var zonePercents = [20, 40, 60, 80, 100]
  /// Paused, the fan keeps turning gently rather than stopping dead.
  public var pausePercent = 10

  public static let standard = FanSettings()
  /// Speed falls this far below the start before the fan turns off, so it doesn't flick on and off at the threshold.
  public static let offBandKph = 2.0

  public init() {}

  /// The percent for this speed; `wasOn` keeps a running fan on through the off band.
  public func percent(speedKph: Double, wasOn: Bool = false) -> Int {
    let start = max(0, startKph), full = max(start + 1, fullKph)
    guard speedKph >= start || (wasOn && speedKph >= start - Self.offBandKph) else { return 0 }
    let share = min(max((speedKph - start) / (full - start), 0), 1)
    return Self.clamp(Int((Double(lowestPercent) + (100 - Double(lowestPercent)) * share).rounded()))
  }

  /// The percent for this heart rate, by its zone of the rider's threshold heart rate.
  public func percent(heartRate: Double, thresholdHeartRate: Double) -> Int {
    guard heartRate > 0, thresholdHeartRate > 0 else { return 0 }
    let zone = HeartRateZones.all.last { heartRate / thresholdHeartRate >= $0.lower }?.index ?? 1
    return Self.clamp(zonePercents.indices.contains(zone - 1) ? zonePercents[zone - 1] : 100)
  }

  static func clamp(_ percent: Int) -> Int { min(max(percent, 0), 100) }
}

/// Turns a ride's speed and heart rate into fan writes, once a ride second: speed smoothed, small changes ignored, a
/// write at most every 2 s, the fan stepping up promptly and down only once the lower setting has held 10 s.
nonisolated public struct FanDirector: Hashable, Sendable {
  public static let speedSmoothingS = 3.0
  public static let deadbandPercent = 5
  public static let minWriteIntervalS = 2.0
  public static let stepDownHoldS = 10.0

  public private(set) var settings: FanSettings
  /// The percent last written, nil before the first.
  public private(set) var sent: Int?
  private var lastWriteAt: TimeInterval?
  private var lastSampleAt: TimeInterval?
  private var smoothedKph: Double?
  private var lowerSince: TimeInterval?

  public init(settings: FanSettings = .standard) {
    self.settings = settings
  }

  /// New settings: a new mode starts afresh and takes effect at the next second.
  public mutating func use(_ settings: FanSettings) {
    guard settings != self.settings else { return }
    self.settings = settings
    lastWriteAt = nil
    lowerSince = nil
  }

  /// What the fan should be at now, before smoothing the writes.
  public mutating func target(speedKph: Double, heartRate: Double?, thresholdHeartRate: Double, at time: TimeInterval) -> Int {
    let dt = lastSampleAt.map { max(0, time - $0) } ?? 1
    lastSampleAt = time
    let alpha = 1 - exp(-dt / Self.speedSmoothingS)
    let kph = smoothedKph.map { $0 + (speedKph - $0) * alpha } ?? speedKph
    smoothedKph = kph
    switch settings.mode {
    case .speed: return settings.percent(speedKph: kph, wasOn: (sent ?? 0) > 0)
    case .heartRate: return heartRate.map { settings.percent(heartRate: $0, thresholdHeartRate: thresholdHeartRate) } ?? (sent ?? 0)
    case .fixed: return FanSettings.clamp(settings.fixedPercent)
    case .off: return 0
    }
  }

  /// One ride second: the percent to write now, or nil to leave the fan as it is. Paused, the pause setting goes at once.
  public mutating func update(speedKph: Double, heartRate: Double?, thresholdHeartRate: Double, paused: Bool = false,
                              at time: TimeInterval) -> Int? {
    let target = paused ? FanSettings.clamp(min(settings.pausePercent, sent ?? 100))
      : self.target(speedKph: speedKph, heartRate: heartRate, thresholdHeartRate: thresholdHeartRate, at: time)
    guard let sent else { return write(target, at: time) }
    guard target != sent else {
      lowerSince = nil
      return nil
    }
    // A mode or pause change, or a fresh start after new settings, goes straight away.
    if paused || lastWriteAt == nil { return write(target, at: time) }
    let edge = target == 0 || target == 100
    guard abs(target - sent) >= Self.deadbandPercent || edge else {
      lowerSince = nil
      return nil
    }
    if target > sent { lowerSince = nil } else { lowerSince = lowerSince ?? time }
    guard time - (lastWriteAt ?? -.infinity) >= Self.minWriteIntervalS else { return nil }
    if let since = lowerSince, time - since < Self.stepDownHoldS { return nil }
    return write(target, at: time)
  }

  /// The ride is over: off, and the next ride starts afresh.
  public mutating func end() -> Int {
    self = FanDirector(settings: settings)
    return 0
  }

  private mutating func write(_ percent: Int, at time: TimeInterval) -> Int {
    sent = percent
    lastWriteAt = time
    lowerSince = nil
    return percent
  }
}
