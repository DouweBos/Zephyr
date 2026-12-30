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
